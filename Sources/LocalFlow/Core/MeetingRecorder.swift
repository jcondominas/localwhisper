import Foundation
import AVFoundation
import ScreenCaptureKit
import CoreMedia

/// Captures system audio via ScreenCaptureKit into native CAF chunk files (no virtual audio driver needed).
/// Supports seamless zero-gap file rotation so long (3h+) meetings never accumulate multi-GB files.
final class SystemAudioCapture: NSObject, SCStreamOutput, SCStreamDelegate {
    private var stream: SCStream?
    private var audioFile: AVAudioFile?
    private var outputURL: URL
    private let writeQueue = DispatchQueue(label: "com.localflow.systemaudio.write")
    private var isStopped = false

    init(outputURL: URL) {
        self.outputURL = outputURL
        super.init()
    }

    func start() async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let display = content.displays.first else {
            throw NSError(domain: "LocalFlow.SystemAudio", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "No se encontró ninguna pantalla para capturar audio del sistema."
            ])
        }

        let currentPID = ProcessInfo.processInfo.processIdentifier
        let excludedApps = content.applications.filter { $0.processID == currentPID }

        let filter = SCContentFilter(display: display, excludingApplications: excludedApps, exceptingWindows: [])
        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.sampleRate = 48000
        config.channelCount = 2
        // Minimal dummy video configuration so ScreenCaptureKit audio stream uses negligible CPU/GPU
        config.width = 2
        config.height = 2
        config.minimumFrameInterval = CMTime(value: 1, timescale: 2)

        let scStream = SCStream(filter: filter, configuration: config, delegate: self)
        try scStream.addStreamOutput(self, type: .audio, sampleHandlerQueue: writeQueue)
        try await scStream.startCapture()
        self.stream = scStream
    }

    /// Atomically closes the current CAF chunk file and points subsequent audio buffers to `newURL`
    /// without restarting the ScreenCaptureKit stream (zero dropped audio).
    func rotateOutputFile(to newURL: URL) -> URL {
        writeQueue.sync {
            let finishedURL = self.outputURL
            self.audioFile = nil
            self.outputURL = newURL
            return finishedURL
        }
    }

    func stop() async -> URL {
        isStopped = true
        if let scStream = stream {
            try? await scStream.stopCapture()
        }
        stream = nil
        return writeQueue.sync {
            let finishedURL = self.outputURL
            self.audioFile = nil
            return finishedURL
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard !isStopped, type == .audio else { return }
        guard CMSampleBufferIsValid(sampleBuffer), CMSampleBufferDataIsReady(sampleBuffer) else { return }
        guard let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer) else { return }

        let frameCount = CMSampleBufferGetNumSamples(sampleBuffer)
        guard frameCount > 0 else { return }

        let avFormat = AVAudioFormat(cmAudioFormatDescription: formatDesc)

        if audioFile == nil {
            do {
                audioFile = try AVAudioFile(
                    forWriting: outputURL,
                    settings: avFormat.settings,
                    commonFormat: avFormat.commonFormat,
                    interleaved: avFormat.isInterleaved
                )
            } catch {
                NSLog("[LocalFlow] Failed creating system audio file: %@", error.localizedDescription)
                return
            }
        }

        guard let pcmBuffer = AVAudioPCMBuffer(pcmFormat: avFormat, frameCapacity: AVAudioFrameCount(frameCount)) else {
            return
        }
        pcmBuffer.frameLength = AVAudioFrameCount(frameCount)

        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(
            sampleBuffer,
            at: 0,
            frameCount: Int32(frameCount),
            into: pcmBuffer.mutableAudioBufferList
        )
        guard status == noErr else { return }

        try? audioFile?.write(from: pcmBuffer)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        NSLog("[LocalFlow] ScreenCaptureKit stream stopped with error: %@", error.localizedDescription)
    }
}

private struct RecordedChunk {
    let index: Int
    let offsetSeconds: TimeInterval
    let micURL: URL?
    let systemCAFURL: URL?
}

/// Records meetings in dual-track chunked mode (5-minute blocks):
/// - Track A: Microphone (16kHz mono WAV) -> labeled "Tú"
/// - Track B: System audio via ScreenCaptureKit -> converted per-chunk to 16kHz mono WAV -> labeled "Participantes"
/// Every 5 minutes, rotates both audio files seamlessly, transcribes the finished chunk in the background,
/// appends segments to the Markdown note on disk immediately (crash-safe for 3h+ meetings),
/// deletes transcribed chunk audio to keep disk usage tiny, and preserves any failed chunk in FailedAudio/.
@MainActor
final class MeetingRecorder: ObservableObject {
    @Published var isRecording = false
    @Published var isTranscribing = false
    @Published var currentAppName: String = ""
    @Published var elapsedSeconds: TimeInterval = 0
    @Published var systemAudioCaptured: Bool = false
    @Published var statusWarning: String?
    @Published var transcribedChunksCount: Int = 0

    /// Rotate & transcribe every 5 minutes (9.6 MB per WAV chunk -> fast, crash-safe, tiny disk footprint)
    private let chunkDurationSeconds: TimeInterval = 300.0

    private var micRecorder: AVAudioRecorder?
    private var systemCapture: SystemAudioCapture?
    private var sessionDir: URL?
    private var sessionID: String = ""
    private var currentMicWAVURL: URL?
    private var currentSystemCAFURL: URL?
    private var currentChunkIndex: Int = 0
    private var currentChunkStartDate: Date?
    private var startDate: Date?
    private var elapsedTimer: Timer?
    private var chunkTimer: Timer?

    // Incremental transcription state for the active meeting
    private var activeNoteID: UUID?
    private var activeAppName: String = "Reunión"
    private var activeStartDate: Date = Date()
    private var accumulatedSegments: [TranscriptSegment] = []
    private var pendingChunks: [RecordedChunk] = []
    private var chunkWorkerTask: Task<Void, Never>?
    private var isCancelledSession = false

    private static let micSettings: [String: Any] = [
        AVFormatIDKey: Int(kAudioFormatLinearPCM),
        AVSampleRateKey: 16000.0,
        AVNumberOfChannelsKey: 1,
        AVLinearPCMBitDepthKey: 16,
        AVLinearPCMIsFloatKey: false,
        AVLinearPCMIsBigEndianKey: false
    ]

    private static var activeRecordingsRoot: URL {
        AppSettings.appSupportDir.appendingPathComponent("ActiveRecordings", isDirectory: true)
    }

    private static var failedAudioRoot: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("LocalFlow/FailedAudio", isDirectory: true)
    }

    func startMeeting(appName: String) async throws {
        guard !isRecording else { return }

        let now = Date()
        let stampFormatter = DateFormatter()
        stampFormatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let safeApp = appName
            .replacingOccurrences(of: " ", with: "-")
            .replacingOccurrences(of: "/", with: "-")
        let sid = "\(stampFormatter.string(from: now))_\(safeApp)"

        let dir = Self.activeRecordingsRoot.appendingPathComponent(sid, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let micURL = dir.appendingPathComponent("mic_chunk_000.wav")
        let sysCAFURL = dir.appendingPathComponent("system_chunk_000.caf")

        let rec = try AVAudioRecorder(url: micURL, settings: Self.micSettings)
        guard rec.prepareToRecord(), rec.record() else {
            throw NSError(domain: "LocalFlow.MeetingRecorder", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "No se pudo abrir el micrófono para grabar la reunión."
            ])
        }

        self.sessionDir = dir
        self.sessionID = sid
        self.currentMicWAVURL = micURL
        self.currentSystemCAFURL = sysCAFURL
        self.currentChunkIndex = 0
        self.currentChunkStartDate = now
        self.micRecorder = rec
        self.currentAppName = appName
        self.activeAppName = appName.isEmpty ? "Reunión" : appName
        self.startDate = now
        self.activeStartDate = now
        self.elapsedSeconds = 0
        self.isRecording = true
        self.statusWarning = nil
        self.systemAudioCaptured = false
        self.transcribedChunksCount = 0
        self.activeNoteID = nil
        self.accumulatedSegments = []
        self.pendingChunks = []
        self.chunkWorkerTask = nil
        self.isCancelledSession = false

        // Attempt native ScreenCaptureKit system audio capture (gracefully falls back to mic-only if permission denied)
        let capture = SystemAudioCapture(outputURL: sysCAFURL)
        do {
            try await capture.start()
            self.systemCapture = capture
            self.systemAudioCaptured = true
        } catch {
            self.systemCapture = nil
            self.systemAudioCaptured = false
            self.statusWarning = "Solo micrófono (activa permiso de Grabación de Pantalla en Ajustes para grabar también a los demás participantes)."
            NSLog("[LocalFlow] System audio unavailable, continuing with mic only: %@", error.localizedDescription)
        }

        elapsedTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let start = self.startDate else { return }
                self.elapsedSeconds = Date().timeIntervalSince(start)
            }
        }

        chunkTimer = Timer.scheduledTimer(withTimeInterval: chunkDurationSeconds, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.rotateChunkAndEnqueue()
            }
        }
    }

    /// Rotates both microphone and system audio files into chunk N+1 and enqueues chunk N for background transcription.
    private func rotateChunkAndEnqueue() {
        guard isRecording, let dir = sessionDir, let meetingStart = startDate else { return }

        let finishedIndex = currentChunkIndex
        let finishedOffset = max(0, (currentChunkStartDate ?? meetingStart).timeIntervalSince(meetingStart))
        let finishedMicURL = currentMicWAVURL

        let nextIndex = finishedIndex + 1
        let nextMicURL = dir.appendingPathComponent(String(format: "mic_chunk_%03d.wav", nextIndex))
        let nextSysCAFURL = dir.appendingPathComponent(String(format: "system_chunk_%03d.caf", nextIndex))

        // Prepare next mic recorder BEFORE stopping old one for minimal gap (<10ms)
        var nextRecorder: AVAudioRecorder?
        if let candidate = try? AVAudioRecorder(url: nextMicURL, settings: Self.micSettings),
           candidate.prepareToRecord() {
            nextRecorder = candidate
        }

        micRecorder?.stop()
        if let nextRecorder, nextRecorder.record() {
            self.micRecorder = nextRecorder
            self.currentMicWAVURL = nextMicURL
        } else {
            NSLog("[LocalFlow] Warning: could not rotate mic recorder for chunk %d", nextIndex)
            self.micRecorder = nil
            self.currentMicWAVURL = nil
        }

        let finishedSysCAFURL: URL?
        if let capture = systemCapture {
            finishedSysCAFURL = capture.rotateOutputFile(to: nextSysCAFURL)
            self.currentSystemCAFURL = nextSysCAFURL
        } else {
            finishedSysCAFURL = nil
        }

        self.currentChunkIndex = nextIndex
        self.currentChunkStartDate = Date()

        let chunk = RecordedChunk(
            index: finishedIndex,
            offsetSeconds: finishedOffset,
            micURL: finishedMicURL,
            systemCAFURL: finishedSysCAFURL
        )
        enqueueChunkForTranscription(chunk)
    }

    private func enqueueChunkForTranscription(_ chunk: RecordedChunk) {
        pendingChunks.append(chunk)
        if chunkWorkerTask == nil {
            chunkWorkerTask = Task { @MainActor [weak self] in
                await self?.processPendingChunksLoop()
            }
        }
    }

    private func processPendingChunksLoop() async {
        while !pendingChunks.isEmpty {
            if isCancelledSession {
                pendingChunks.removeAll()
                break
            }
            let chunk = pendingChunks.removeFirst()
            await transcribeAndPersistChunk(chunk)
        }
        chunkWorkerTask = nil
    }

    private func transcribeAndPersistChunk(_ chunk: RecordedChunk) async {
        var chunkSegments: [TranscriptSegment] = []

        // 1. Transcribe Microphone chunk ("Tú")
        if let micURL = chunk.micURL, FileManager.default.fileExists(atPath: micURL.path) {
            do {
                let micResult = try await TranscriptionManager.shared.transcribeDetailed(wavURL: micURL)
                for seg in micResult.segments {
                    chunkSegments.append(TranscriptSegment(
                        start: seg.start + chunk.offsetSeconds,
                        end: seg.end + chunk.offsetSeconds,
                        speaker: "Tú",
                        text: seg.text
                    ))
                }
                // Safe to remove mic WAV only after successful transcription
                try? FileManager.default.removeItem(at: micURL)
            } catch {
                NSLog("[LocalFlow] Error transcribiendo micro bloque %d: %@", chunk.index, error.localizedDescription)
                preserveFailedAudio(micURL, sessionID: sessionID)
            }
        }

        // 2. Convert & Transcribe System Audio chunk ("Participantes")
        if let sysCAF = chunk.systemCAFURL, FileManager.default.fileExists(atPath: sysCAF.path) {
            let sysWAV = sysCAF.deletingPathExtension().appendingPathExtension("wav")
            if await Self.convertTo16kMonoWAV(input: sysCAF, output: sysWAV) {
                // Converted cleanly to WAV -> we can free the large 48kHz CAF immediately
                try? FileManager.default.removeItem(at: sysCAF)
                do {
                    let sysResult = try await TranscriptionManager.shared.transcribeDetailed(wavURL: sysWAV)
                    for seg in sysResult.segments {
                        chunkSegments.append(TranscriptSegment(
                            start: seg.start + chunk.offsetSeconds,
                            end: seg.end + chunk.offsetSeconds,
                            speaker: "Participantes",
                            text: seg.text
                        ))
                    }
                    try? FileManager.default.removeItem(at: sysWAV)
                } catch {
                    NSLog("[LocalFlow] Error transcribiendo sistema bloque %d: %@", chunk.index, error.localizedDescription)
                    preserveFailedAudio(sysWAV, sessionID: sessionID)
                }
            } else {
                // Only preserve non-trivial CAF files if ffmpeg failed
                let size = (try? FileManager.default.attributesOfItem(atPath: sysCAF.path)[.size] as? Int64) ?? 0
                if size > 4096 {
                    NSLog("[LocalFlow] Error convirtiendo audio de sistema bloque %d; guardando respaldo.", chunk.index)
                    preserveFailedAudio(sysCAF, sessionID: sessionID)
                } else {
                    try? FileManager.default.removeItem(at: sysCAF)
                }
            }
        }

        guard !isCancelledSession else { return }

        transcribedChunksCount += 1

        if !chunkSegments.isEmpty {
            accumulatedSegments.append(contentsOf: chunkSegments)
            let merged = Self.mergeChronologically(accumulatedSegments)
            accumulatedSegments = merged

            let currentDuration = Date().timeIntervalSince(activeStartDate)
            if let noteID = activeNoteID {
                NoteStore.shared.updateNoteTranscript(
                    noteID: noteID,
                    duration: currentDuration,
                    segments: merged
                )
            } else {
                let created = NoteStore.shared.addNote(
                    appName: activeAppName,
                    date: activeStartDate,
                    duration: currentDuration,
                    segments: merged
                )
                activeNoteID = created.id
            }
        }
    }

    private func preserveFailedAudio(_ fileURL: URL, sessionID: String) {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        let destDir = Self.failedAudioRoot.appendingPathComponent(sessionID.isEmpty ? "unknown" : sessionID, isDirectory: true)
        try? FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)
        let destURL = destDir.appendingPathComponent(fileURL.lastPathComponent)
        try? FileManager.default.removeItem(at: destURL)
        do {
            try FileManager.default.moveItem(at: fileURL, to: destURL)
            statusWarning = "Un bloque falló al transcribir; audio guardado en Documents/LocalFlow/FailedAudio."
        } catch {
            NSLog("[LocalFlow] Could not move failed audio to %@: %@", destURL.path, error.localizedDescription)
        }
    }

    func stopAndTranscribe(discardIfEmpty: Bool = false) async throws -> MeetingNote? {
        guard isRecording else { return nil }

        elapsedTimer?.invalidate()
        elapsedTimer = nil
        chunkTimer?.invalidate()
        chunkTimer = nil

        let appName = activeAppName
        let startedAt = activeStartDate
        let duration = Date().timeIntervalSince(startedAt)
        let finalOffset = max(0, (currentChunkStartDate ?? startedAt).timeIntervalSince(startedAt))
        let finalIndex = currentChunkIndex
        let finalMicURL = currentMicWAVURL
        let dir = sessionDir

        micRecorder?.stop()
        micRecorder = nil

        let finalSysCAFURL: URL?
        if let capture = systemCapture {
            finalSysCAFURL = await capture.stop()
            systemCapture = nil
        } else {
            finalSysCAFURL = nil
        }

        isRecording = false
        currentMicWAVURL = nil
        currentSystemCAFURL = nil
        currentChunkStartDate = nil
        startDate = nil

        // Ignore accidental super-short recordings (< 3 seconds) if nothing was transcribed yet
        if duration < 3.0 && activeNoteID == nil {
            isCancelledSession = true
            chunkWorkerTask?.cancel()
            chunkWorkerTask = nil
            pendingChunks.removeAll()
            if let dir { try? FileManager.default.removeItem(at: dir) }
            sessionDir = nil
            return nil
        }

        isTranscribing = true
        defer {
            isTranscribing = false
            // Remove session dir only if empty (any unmoved failed audio remains safe)
            if let dir {
                let remaining = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
                if remaining.isEmpty {
                    try? FileManager.default.removeItem(at: dir)
                }
            }
            sessionDir = nil
        }

        // Enqueue final partial chunk (e.g. last 0–5 minutes) and wait for background worker to drain
        let finalChunk = RecordedChunk(
            index: finalIndex,
            offsetSeconds: finalOffset,
            micURL: finalMicURL,
            systemCAFURL: finalSysCAFURL
        )
        enqueueChunkForTranscription(finalChunk)

        while let worker = chunkWorkerTask {
            await worker.value
        }

        let merged = Self.mergeChronologically(accumulatedSegments)
        if discardIfEmpty && merged.isEmpty {
            if let noteID = activeNoteID {
                NoteStore.shared.delete(noteID: noteID)
                activeNoteID = nil
            }
            return nil
        }

        let finalNote: MeetingNote
        if let noteID = activeNoteID,
           let updated = NoteStore.shared.updateNoteTranscript(noteID: noteID, duration: duration, segments: merged) {
            finalNote = updated
        } else {
            finalNote = NoteStore.shared.addNote(
                appName: appName,
                date: startedAt,
                duration: duration,
                segments: merged
            )
        }

        activeNoteID = nil
        accumulatedSegments = []
        return finalNote
    }

    func cancelMeeting() async {
        isCancelledSession = true
        elapsedTimer?.invalidate()
        elapsedTimer = nil
        chunkTimer?.invalidate()
        chunkTimer = nil

        micRecorder?.stop()
        micRecorder = nil
        if let capture = systemCapture {
            _ = await capture.stop()
            systemCapture = nil
        }

        isRecording = false
        pendingChunks.removeAll()
        chunkWorkerTask?.cancel()
        chunkWorkerTask = nil

        if let noteID = activeNoteID {
            NoteStore.shared.delete(noteID: noteID)
            activeNoteID = nil
        }
        accumulatedSegments = []

        if let dir = sessionDir {
            try? FileManager.default.removeItem(at: dir)
        }
        sessionDir = nil
        currentMicWAVURL = nil
        currentSystemCAFURL = nil
        currentChunkStartDate = nil
        startDate = nil
    }

    var formattedElapsed: String {
        let total = max(0, Int(elapsedSeconds))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    private static func mergeChronologically(_ segments: [TranscriptSegment]) -> [TranscriptSegment] {
        let sorted = segments.sorted { $0.start < $1.start }
        var merged: [TranscriptSegment] = []

        for seg in sorted {
            if let last = merged.last,
               last.speaker == seg.speaker,
               seg.start - last.end <= 2.5 {
                let combined = TranscriptSegment(
                    id: last.id,
                    start: last.start,
                    end: max(last.end, seg.end),
                    speaker: last.speaker,
                    text: "\(last.text) \(seg.text)"
                )
                merged[merged.count - 1] = combined
            } else {
                merged.append(seg)
            }
        }
        return merged
    }

    private static func convertTo16kMonoWAV(input: URL, output: URL) async -> Bool {
        // Prefer macOS built-in /usr/bin/afconvert so LocalFlow requires zero external binaries (no ffmpeg needed).
        if await runAudioConverter(
            executable: "/usr/bin/afconvert",
            arguments: ["-f", "WAVE", "-d", "LEI16@16000", "-c", "1", input.path, output.path],
            output: output
        ) {
            return true
        }

        // Optional fallback to ffmpeg if installed
        if let ffmpeg = WhisperServerManager.findBinary("ffmpeg") {
            return await runAudioConverter(
                executable: ffmpeg,
                arguments: ["-y", "-i", input.path, "-ar", "16000", "-ac", "1", "-c:a", "pcm_s16le", output.path],
                output: output
            )
        }

        NSLog("[LocalFlow] Failed to convert system audio with afconvert and ffmpeg is not installed")
        return false
    }

    private static func runAudioConverter(executable: String, arguments: [String], output: URL) async -> Bool {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                try? FileManager.default.removeItem(at: output)
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: executable)
                proc.arguments = arguments
                proc.standardOutput = FileHandle.nullDevice
                proc.standardError = FileHandle.nullDevice
                do {
                    try proc.run()
                    proc.waitUntilExit()
                    continuation.resume(returning: proc.terminationStatus == 0 && FileManager.default.fileExists(atPath: output.path))
                } catch {
                    continuation.resume(returning: false)
                }
            }
        }
    }
}
