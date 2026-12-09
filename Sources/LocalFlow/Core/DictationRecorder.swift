import Foundation
import AVFoundation

@MainActor
final class DictationRecorder: ObservableObject {
    @Published var isRecording = false
    @Published var audioLevel: Float = 0.0

    private var recorder: AVAudioRecorder?
    private var meterTimer: Timer?
    private var currentFileURL: URL?
    private var startTime: Date?

    func startRecording() throws -> URL {
        stopInternal(deleteFile: true)

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("localflow_dictation_\(UUID().uuidString).wav")

        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: 16000.0,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false
        ]

        let rec = try AVAudioRecorder(url: url, settings: settings)
        rec.isMeteringEnabled = true
        guard rec.prepareToRecord(), rec.record() else {
            throw NSError(domain: "LocalFlow.DictationRecorder", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "No se pudo iniciar la grabación del micrófono."
            ])
        }

        self.recorder = rec
        self.currentFileURL = url
        self.startTime = Date()
        self.isRecording = true
        self.audioLevel = 0.0

        meterTimer = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.updateMeters()
            }
        }

        return url
    }

    func stopRecording() -> (url: URL, duration: TimeInterval)? {
        guard isRecording, let url = currentFileURL else { return nil }
        let duration = startTime.map { Date().timeIntervalSince($0) } ?? 0
        stopInternal(deleteFile: false)
        return (url, duration)
    }

    func cancelRecording() {
        stopInternal(deleteFile: true)
    }

    private func stopInternal(deleteFile: Bool) {
        meterTimer?.invalidate()
        meterTimer = nil
        recorder?.stop()
        recorder = nil
        isRecording = false
        audioLevel = 0.0
        startTime = nil

        if deleteFile, let url = currentFileURL {
            try? FileManager.default.removeItem(at: url)
        }
        currentFileURL = nil
    }

    private func updateMeters() {
        guard let rec = recorder, rec.isRecording else { return }
        rec.updateMeters()
        let db = rec.averagePower(forChannel: 0) // -160 ... 0
        // Map -55dB..0dB to 0..1
        let clamped = max(-55.0, min(0.0, db))
        let normalized = (clamped + 55.0) / 55.0
        self.audioLevel = normalized
    }
}
