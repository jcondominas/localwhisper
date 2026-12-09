import Foundation
import Combine

/// Unified transcription facade routing between Whisper (whisper.cpp Metal)
/// and Cohere Transcribe 2.0 / 2.0 Nano (Apple Silicon MLX).
@MainActor
final class TranscriptionManager: ObservableObject {
    static let shared = TranscriptionManager()

    @Published var isRunning = false
    @Published var statusMessage = "Detenido"

    private var cancellables = Set<AnyCancellable>()

    private init() {
        let whisper = WhisperServerManager.shared
        let cohere = CohereServerManager.shared
        let settings = AppSettings.shared

        Publishers.CombineLatest3(
            settings.$transcriptionEngine,
            whisper.$isRunning.combineLatest(whisper.$statusMessage),
            cohere.$isRunning.combineLatest(cohere.$statusMessage)
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] engine, whisperState, cohereState in
            guard let self else { return }
            if engine.isCohere {
                self.isRunning = cohereState.0
                self.statusMessage = cohereState.1
            } else {
                self.isRunning = whisperState.0
                self.statusMessage = whisperState.1
            }
        }
        .store(in: &cancellables)
    }

    func startActiveEngine() async {
        let engine = AppSettings.shared.transcriptionEngine
        if let modelID = engine.cohereModelID {
            WhisperServerManager.shared.stop()
            await CohereServerManager.shared.startIfNeeded(modelID: modelID)
        } else {
            CohereServerManager.shared.stop()
            await WhisperServerManager.shared.startIfNeeded()
        }
    }

    func restartActiveEngine() async {
        stopAll()
        await startActiveEngine()
    }

    func stopAll() {
        WhisperServerManager.shared.stop()
        CohereServerManager.shared.stop()
    }

    /// Fast dictation transcription (single cleaned text string)
    func transcribeDictation(wavURL: URL) async throws -> String {
        if WhisperServerManager.computeWAVOverallRMS(url: wavURL) < 0.0025 {
            return ""
        }

        let settings = AppSettings.shared
        if let modelID = settings.transcriptionEngine.cohereModelID {
            if !settings.isLanguageSupportedByActiveEngine {
                if settings.isWhisperModelInstalled {
                    NSLog("[LocalFlow] Idioma '%@' no soportado por Cohere 2.0; usando Whisper temporalmente.", settings.language)
                    return try await WhisperServerManager.shared.transcribeDictation(wavURL: wavURL)
                }
                throw CohereError.unsupportedLanguage(settings.language)
            }
            return try await CohereServerManager.shared.transcribeDictation(wavURL: wavURL, modelID: modelID)
        }

        return try await WhisperServerManager.shared.transcribeDictation(wavURL: wavURL)
    }

    /// Detailed transcription with timestamps (used for meeting notes)
    func transcribeDetailed(wavURL: URL) async throws -> (text: String, segments: [WhisperSegment]) {
        if WhisperServerManager.computeWAVOverallRMS(url: wavURL) < 0.0025 {
            return ("", [])
        }

        let settings = AppSettings.shared
        if let modelID = settings.transcriptionEngine.cohereModelID {
            if !settings.isLanguageSupportedByActiveEngine {
                if settings.isWhisperModelInstalled {
                    NSLog("[LocalFlow] Idioma '%@' no soportado por Cohere 2.0; usando Whisper temporalmente.", settings.language)
                    return try await WhisperServerManager.shared.transcribeDetailed(wavURL: wavURL)
                }
                throw CohereError.unsupportedLanguage(settings.language)
            }
            return try await CohereServerManager.shared.transcribeDetailed(
                wavURL: wavURL,
                modelID: modelID,
                wordTimestamps: true
            )
        }

        return try await WhisperServerManager.shared.transcribeDetailed(wavURL: wavURL)
    }
}
