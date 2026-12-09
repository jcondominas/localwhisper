import Foundation

struct WhisperSegment: Codable {
    let start: Double
    let end: Double
    let text: String
    let no_speech_prob: Double?
}

struct WhisperVerboseResponse: Codable {
    let text: String?
    let segments: [WhisperSegment]?
    let language: String?
}

enum WhisperError: LocalizedError {
    case binaryNotFound
    case modelNotFound(String)
    case serverStartFailed(String)
    case transcriptionFailed(String)

    var errorDescription: String? {
        switch self {
        case .binaryNotFound:
            return "No se encontró whisper-server ni whisper-cli. Instala whisper-cpp con: brew install whisper-cpp"
        case .modelNotFound(let path):
            return "No se encontró el modelo Whisper en \(path). Descárgalo desde Ajustes o ejecutando scripts/download_model.sh"
        case .serverStartFailed(let msg):
            return "No se pudo arrancar whisper-server: \(msg)"
        case .transcriptionFailed(let msg):
            return "Error transcribiendo audio: \(msg)"
        }
    }
}

@MainActor
final class WhisperServerManager: ObservableObject {
    static let shared = WhisperServerManager()

    @Published var isRunning = false
    @Published var statusMessage = "Detenido"

    private var serverProcess: Process?
    private var serverErrPipe: Pipe?
    private let port = 8178
    private var loadedModelPath: String?
    private var loadedLanguage: String?
    private var lastStderrLine: String = ""

    private nonisolated static let hallucinationBlocklist: [String] = [
        "gracias por ver",
        "gracias por ver el video",
        "gracias por ver el vídeo",
        "suscríbete",
        "subtítulos realizados por",
        "subtítulos por",
        "amara.org",
        "thank you for watching",
        "thanks for watching",
        "please subscribe",
        "[música]",
        "[music]",
        "(música)",
        "(silencio)",
        "[silencio]",
        "[silence]",
        "..."
    ]

    private init() {}

    static func findBinary(_ name: String) -> String? {
        let candidates = [
            "/opt/homebrew/bin/\(name)",
            "/usr/local/bin/\(name)",
            "/usr/bin/\(name)"
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    func startIfNeeded() async {
        let settings = AppSettings.shared
        let modelPath = settings.whisperModelPath
        let language = settings.language

        guard FileManager.default.fileExists(atPath: modelPath) else {
            statusMessage = "Falta modelo Whisper"
            isRunning = false
            return
        }

        if isRunning, loadedModelPath == modelPath, loadedLanguage == language, let proc = serverProcess, proc.isRunning {
            if await healthCheck() {
                return
            }
        }

        stop()
        await CohereServerManager.cleanupOrphanedServers(onPort: port, commandMatch: "whisper-server")

        guard let serverBin = Self.findBinary("whisper-server") else {
            statusMessage = "whisper-server no instalado"
            return
        }

        statusMessage = "Cargando modelo en Metal..."

        let process = Process()
        process.executableURL = URL(fileURLWithPath: serverBin)
        let threads = max(4, min(8, ProcessInfo.processInfo.activeProcessorCount))
        var args = [
            "--model", modelPath,
            "--host", "127.0.0.1",
            "--port", "\(port)",
            "--threads", "\(threads)",
            "--convert"
        ]
        if language != "auto" && !language.isEmpty {
            args.append(contentsOf: ["--language", language])
        } else {
            args.append(contentsOf: ["--language", "auto"])
        }
        process.arguments = args

        let errPipe = Pipe()
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errPipe
        lastStderrLine = ""

        errPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            guard let chunk = String(data: data, encoding: .utf8) else { return }
            let lines = chunk
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if let last = lines.last {
                Task { @MainActor [weak self] in
                    self?.lastStderrLine = last
                }
            }
        }

        do {
            try process.run()
            self.serverProcess = process
            self.serverErrPipe = errPipe
            self.loadedModelPath = modelPath
            self.loadedLanguage = language

            // Wait up to 15s for server readiness
            for _ in 0..<30 {
                if !process.isRunning {
                    errPipe.fileHandleForReading.readabilityHandler = nil
                    let errText = lastStderrLine.isEmpty ? "código \(process.terminationStatus)" : lastStderrLine
                    statusMessage = "Error arrancando server"
                    isRunning = false
                    NSLog("[LocalFlow] whisper-server exited early: %@", errText)
                    return
                }
                if await healthCheck() {
                    isRunning = true
                    statusMessage = "Whisper (Metal)"
                    return
                }
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
            statusMessage = "Timeout cargando modelo"
            isRunning = false
        } catch {
            errPipe.fileHandleForReading.readabilityHandler = nil
            statusMessage = "Error: \(error.localizedDescription)"
            isRunning = false
        }
    }

    func stop() {
        serverErrPipe?.fileHandleForReading.readabilityHandler = nil
        serverErrPipe = nil
        if let proc = serverProcess, proc.isRunning {
            proc.terminate()
        }
        serverProcess = nil
        isRunning = false
        statusMessage = "Detenido"
    }

    private func healthCheck() async -> Bool {
        guard let url = URL(string: "http://127.0.0.1:\(port)/") else { return false }
        var req = URLRequest(url: url)
        req.timeoutInterval = 1.0
        req.setValue("close", forHTTPHeaderField: "Connection")
        do {
            let (_, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse {
                return http.statusCode < 500
            }
        } catch {
            return false
        }
        return false
    }

    /// Fast dictation transcription (returns cleaned text)
    func transcribeDictation(wavURL: URL) async throws -> String {
        let result = try await transcribeDetailed(wavURL: wavURL)
        let cleaned = result.segments.map(\.text).joined(separator: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned
    }

    /// Detailed transcription with timestamps & hallucination filtering (for meetings)
    func transcribeDetailed(wavURL: URL) async throws -> (text: String, segments: [WhisperSegment]) {
        let modelPath = AppSettings.shared.whisperModelPath
        guard FileManager.default.fileExists(atPath: modelPath) else {
            throw WhisperError.modelNotFound(modelPath)
        }

        // Skip near-silent WAV files immediately to avoid Whisper hallucinations
        if Self.computeWAVOverallRMS(url: wavURL) < 0.0025 {
            return ("", [])
        }

        await startIfNeeded()

        if isRunning {
            do {
                let raw = try await sendToServer(wavURL: wavURL)
                let filtered = Self.filterSegments(raw.segments ?? [], fallbackText: raw.text, wavURL: wavURL)
                let joined = filtered.map(\.text).joined(separator: " ")
                return (joined, filtered)
            } catch {
                NSLog("[LocalFlow] whisper-server inference failed, trying whisper-cli fallback: %@", error.localizedDescription)
            }
        }

        // Fallback to whisper-cli
        return try await runWhisperCLIFallback(wavURL: wavURL, modelPath: modelPath)
    }

    private func sendToServer(wavURL: URL) async throws -> WhisperVerboseResponse {
        let url = URL(string: "http://127.0.0.1:\(port)/inference")!
        let boundary = "Boundary-\(UUID().uuidString)"
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 600 // long meetings can take a bit
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue("close", forHTTPHeaderField: "Connection")

        let audioData = try Data(contentsOf: wavURL)
        let language = AppSettings.shared.language

        var body = Data()
        func appendField(name: String, value: String) {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(value)\r\n".data(using: .utf8)!)
        }

        appendField(name: "response_format", value: "verbose_json")
        appendField(name: "temperature", value: "0.0")
        appendField(name: "no_speech_thold", value: "0.6")
        if !language.isEmpty {
            appendField(name: "language", value: language)
        }
        let vocabPrompt = VocabularyStore.shared.whisperPromptHint
        if !vocabPrompt.isEmpty {
            appendField(name: "prompt", value: vocabPrompt)
        }

        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"audio.wav\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: audio/wav\r\n\r\n".data(using: .utf8)!)
        body.append(audioData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

        request.httpBody = body

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let errText = String(data: data, encoding: .utf8) ?? "HTTP error"
            throw WhisperError.transcriptionFailed(errText)
        }

        return try JSONDecoder().decode(WhisperVerboseResponse.self, from: data)
    }

    private func runWhisperCLIFallback(wavURL: URL, modelPath: String) async throws -> (text: String, segments: [WhisperSegment]) {
        guard let cliBin = Self.findBinary("whisper-cli") else {
            throw WhisperError.binaryNotFound
        }
        let language = AppSettings.shared.language
        let outputBase = FileManager.default.temporaryDirectory
            .appendingPathComponent("localflow_cli_\(UUID().uuidString)")
        let jsonOut = outputBase.appendingPathExtension("json")

        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: cliBin)
                var args = [
                    "-m", modelPath,
                    "-f", wavURL.path,
                    "-oj",
                    "-of", outputBase.path,
                    "-nt"
                ]
                // Remove -nt so we keep timestamps in JSON
                args.removeLast()
                if language != "auto" && !language.isEmpty {
                    args.append(contentsOf: ["-l", language])
                } else {
                    args.append(contentsOf: ["-l", "auto"])
                }
                proc.arguments = args
                proc.standardOutput = FileHandle.nullDevice
                let errPipe = Pipe()
                proc.standardError = errPipe

                do {
                    try proc.run()
                    proc.waitUntilExit()
                    defer { try? FileManager.default.removeItem(at: jsonOut) }

                    guard proc.terminationStatus == 0,
                          let data = try? Data(contentsOf: jsonOut),
                          let rawJSON = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                          let items = rawJSON["transcription"] as? [[String: Any]] else {
                        let err = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "Error CLI"
                        continuation.resume(throwing: WhisperError.transcriptionFailed(err))
                        return
                    }

                    var parsed: [WhisperSegment] = []
                    for item in items {
                        let text = (item["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        let offsets = item["offsets"] as? [String: Any]
                        let startMs = (offsets?["from"] as? Double) ?? 0
                        let endMs = (offsets?["to"] as? Double) ?? startMs
                        if !text.isEmpty {
                            parsed.append(WhisperSegment(start: startMs / 1000.0, end: endMs / 1000.0, text: text, no_speech_prob: nil))
                        }
                    }

                    let filtered = Self.filterSegments(parsed, fallbackText: nil, wavURL: wavURL)
                    let joined = filtered.map(\.text).joined(separator: " ")
                    continuation.resume(returning: (joined, filtered))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    // MARK: - Hallucination & Silence Filtering

    private nonisolated static func filterSegments(_ segments: [WhisperSegment], fallbackText: String?, wavURL: URL) -> [WhisperSegment] {
        var source = segments
        if source.isEmpty, let text = fallbackText?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            source = [WhisperSegment(start: 0, end: 0, text: text, no_speech_prob: nil)]
        }

        var result: [WhisperSegment] = []
        var lastText = ""
        var repeatCount = 0

        for seg in source {
            let trimmed = seg.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }

            if let prob = seg.no_speech_prob, prob > 0.65 { continue }

            // Drop Whisper non-speech sound tags like *Loud noise*, [BLANK_AUDIO], (music), (laughter)
            if (trimmed.hasPrefix("*") && trimmed.hasSuffix("*")) ||
               (trimmed.hasPrefix("[") && trimmed.hasSuffix("]")) ||
               (trimmed.hasPrefix("(") && trimmed.hasSuffix(")")) {
                continue
            }

            let lower = trimmed.lowercased().trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespaces))
            if lower.isEmpty { continue }
            if hallucinationBlocklist.contains(where: { lower == $0 || (lower.count < 40 && lower.contains($0)) }) {
                continue
            }

            // Drop segments whose exact audio slice in the WAV is quiet/silence,
            // plus classic 1-2 word Whisper silence hallucinations ("Thank you.", "Thanks.", "You") on low-energy audio
            if seg.end > seg.start + 0.25 {
                let sliceRMS = computeWAVSliceRMS(url: wavURL, startSec: seg.start, endSec: seg.end)
                if sliceRMS < 0.0035 { continue }
                let phantomShort: Set<String> = ["thank you", "thanks", "you", "bye", "okay", "ok"]
                if phantomShort.contains(lower) && (sliceRMS < 0.012 || (seg.no_speech_prob ?? 0) > 0.35) {
                    continue
                }
            }

            // Deduplicate Whisper looping hallucinations
            if lower == lastText {
                repeatCount += 1
                if repeatCount >= 2 { continue }
            } else {
                lastText = lower
                repeatCount = 0
            }

            result.append(WhisperSegment(start: seg.start, end: seg.end, text: trimmed, no_speech_prob: seg.no_speech_prob))
        }

        return result
    }

    /// Computes overall RMS energy of a 16-bit PCM WAV file (16kHz mono).
    nonisolated static func computeWAVOverallRMS(url: URL) -> Float {
        guard let data = try? Data(contentsOf: url), data.count > 44 else { return 0 }
        return computePCM16RMS(data: data, byteStart: 44, byteEnd: data.count)
    }

    /// Computes RMS energy for a specific time range of a 16kHz 16-bit mono WAV.
    nonisolated static func computeWAVSliceRMS(url: URL, startSec: Double, endSec: Double) -> Float {
        guard let data = try? Data(contentsOf: url), data.count > 44 else { return 1.0 }
        let bytesPerSecond = 16000 * 2
        let startByte = 44 + max(0, Int(startSec * Double(bytesPerSecond)))
        let endByte = min(data.count, 44 + max(0, Int(endSec * Double(bytesPerSecond))))
        guard endByte > startByte + 2 else { return 1.0 }
        return computePCM16RMS(data: data, byteStart: startByte, byteEnd: endByte)
    }

    private nonisolated static func computePCM16RMS(data: Data, byteStart: Int, byteEnd: Int) -> Float {
        let sampleCount = (byteEnd - byteStart) / 2
        guard sampleCount > 0 else { return 0 }
        var sumSquares: Double = 0
        let strideStep = max(1, sampleCount / 4000) // sample up to 4000 points for speed
        var counted = 0

        data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            let int16Ptr = base.advanced(by: byteStart).assumingMemoryBound(to: Int16.self)
            var i = 0
            while i < sampleCount {
                let sample = Double(int16Ptr[i]) / 32768.0
                sumSquares += sample * sample
                counted += 1
                i += strideStep
            }
        }
        guard counted > 0 else { return 0 }
        return Float(sqrt(sumSquares / Double(counted)))
    }
}
