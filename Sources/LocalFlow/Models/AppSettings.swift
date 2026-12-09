import Foundation
import Combine

enum HotkeyOption: String, CaseIterable, Identifiable {
    case fnKey = "fn"
    case rightOption = "rightOption"
    case rightCommand = "rightCommand"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .fnKey: return "Fn (Globo)"
        case .rightOption: return "Option derecha (⌥)"
        case .rightCommand: return "Command derecha (⌘)"
        }
    }

    var keyCode: UInt16 {
        switch self {
        case .fnKey: return 63        // kVK_Function
        case .rightOption: return 61  // kVK_RightOption
        case .rightCommand: return 54 // kVK_RightCommand
        }
    }
}

enum TranscriptionEngine: String, CaseIterable, Identifiable {
    case whisper = "whisper"
    case cohereNano = "cohere_nano"
    case cohereFull = "cohere_full"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .whisper: return "Whisper large-v3-turbo (Metal)"
        case .cohereNano: return "Cohere Transcribe 2.0 Nano (MLX)"
        case .cohereFull: return "Cohere Transcribe 2.0 (MLX)"
        }
    }

    var shortName: String {
        switch self {
        case .whisper: return "Whisper"
        case .cohereNano: return "Cohere Nano"
        case .cohereFull: return "Cohere 2.0"
        }
    }

    var subtitle: String {
        switch self {
        case .whisper:
            return "~574 MB · 100+ idiomas (incl. Catalán) · Diccionario por prompt"
        case .cohereNano:
            return "~560 MB · Ultra rápido (450M) · Mejor precisión que Whisper · 14 idiomas"
        case .cohereFull:
            return "~2.57 GB · Máxima precisión #1 open-weight (2B) · 14 idiomas"
        }
    }

    var isCohere: Bool {
        self != .whisper
    }

    var cohereModelID: String? {
        switch self {
        case .whisper: return nil
        case .cohereNano: return "mlx-community/cohere-transcribe-2.0-nano-8bit"
        case .cohereFull: return "mlx-community/cohere-transcribe-2.0-8bit"
        }
    }
}

enum CohereTranscriptMode: String, CaseIterable, Identifiable {
    case clean = "clean"
    case verbatim = "verbatim"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .clean: return "Limpio (sin muletillas ni repeticiones)"
        case .verbatim: return "Literal (verbatim)"
        }
    }
}

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    @Published var hotkey: HotkeyOption {
        didSet { UserDefaults.standard.set(hotkey.rawValue, forKey: "hotkey") }
    }

    /// Active local transcription backend (Whisper Metal vs Cohere Transcribe 2.0 MLX)
    @Published var transcriptionEngine: TranscriptionEngine {
        didSet { UserDefaults.standard.set(transcriptionEngine.rawValue, forKey: "transcriptionEngine") }
    }

    /// Output style for Cohere Transcribe 2.0 ("clean" removes fillers/stutters, "verbatim" keeps exact speech)
    @Published var cohereTranscriptMode: CohereTranscriptMode {
        didSet { UserDefaults.standard.set(cohereTranscriptMode.rawValue, forKey: "cohereTranscriptMode") }
    }

    /// Language code: "auto", "es", "en", "ca", "fr", etc.
    @Published var language: String {
        didSet { UserDefaults.standard.set(language, forKey: "language") }
    }

    /// Path to ggml whisper model (.bin)
    @Published var whisperModelPath: String {
        didSet { UserDefaults.standard.set(whisperModelPath, forKey: "whisperModelPath") }
    }

    /// Automatically detect and record Slack, Google Meet, Zoom, etc.
    @Published var autoRecordMeetings: Bool {
        didSet { UserDefaults.standard.set(autoRecordMeetings, forKey: "autoRecordMeetings") }
    }

    /// Automatically summarize each meeting with Antigravity CLI right after transcription finishes
    @Published var autoSummarizeMeetings: Bool {
        didSet { UserDefaults.standard.set(autoSummarizeMeetings, forKey: "autoSummarizeMeetings") }
    }

    /// Antigravity CLI path
    @Published var agyPath: String {
        didSet { UserDefaults.standard.set(agyPath, forKey: "agyPath") }
    }

    /// Optional Antigravity model ID (empty string uses agy's configured default model)
    @Published var agyModel: String {
        didSet { UserDefaults.standard.set(agyModel, forKey: "agyModel") }
    }

    /// Keep dictated text in clipboard after pasting into focused input
    @Published var keepInClipboard: Bool {
        didSet { UserDefaults.standard.set(keepInClipboard, forKey: "keepInClipboard") }
    }

    /// Custom prompt template for meeting summaries
    @Published var summaryPrompt: String {
        didSet { UserDefaults.standard.set(summaryPrompt, forKey: "summaryPrompt") }
    }

    /// Directory where meeting Markdown notes are saved
    @Published var notesDirectory: String {
        didSet { UserDefaults.standard.set(notesDirectory, forKey: "notesDirectory") }
    }

    static var appSupportDir: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("LocalFlow", isDirectory: true)
    }

    static var defaultModelsDir: URL {
        appSupportDir.appendingPathComponent("models", isDirectory: true)
    }

    static var mlxVenvDir: URL {
        appSupportDir.appendingPathComponent("mlx-venv", isDirectory: true)
    }

    static var mlxPythonPath: String {
        mlxVenvDir.appendingPathComponent("bin/python").path
    }

    static let cohereSupportedLanguages: Set<String> = [
        "auto", "ar", "de", "el", "en", "es", "fr", "it",
        "ja", "ko", "nl", "pl", "pt", "vi", "zh"
    ]

    static var defaultModelPath: String {
        defaultModelsDir.appendingPathComponent("ggml-large-v3-turbo-q5_0.bin").path
    }

    static var defaultNotesDir: String {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("LocalFlow/Meetings", isDirectory: true).path
    }

    static let defaultSummaryPrompt = """
    Eres un asistente experto en actas y resúmenes de reuniones.
    A partir de la siguiente transcripción de una reunión, genera un resumen claro y estructurado en español usando Markdown con estas secciones:

    ## Resumen ejecutivo
    (2-4 frases directas con el objetivo y resultado principal de la reunión)

    ## Puntos clave discutidos
    - Bullets concisos agrupados por tema

    ## Decisiones tomadas
    - Qué se ha acordado (si aplica)

    ## Action items / Próximos pasos
    - [ ] Tarea concreta — Responsable (si se menciona) y plazo (si se menciona)

    Sé fiel a la transcripción, corrige posibles errores menores de reconocimiento de voz por contexto y no inventes información que no aparezca.
    """

    private init() {
        let defaults = UserDefaults.standard
        let savedHotkey = defaults.string(forKey: "hotkey").flatMap(HotkeyOption.init(rawValue:))
        self.hotkey = savedHotkey ?? .fnKey
        let savedEngine = defaults.string(forKey: "transcriptionEngine").flatMap(TranscriptionEngine.init(rawValue:))
        #if arch(arm64)
        let defaultEngine: TranscriptionEngine = .cohereNano
        #else
        let defaultEngine: TranscriptionEngine = .whisper
        #endif
        self.transcriptionEngine = savedEngine ?? defaultEngine
        let savedMode = defaults.string(forKey: "cohereTranscriptMode").flatMap(CohereTranscriptMode.init(rawValue:))
        self.cohereTranscriptMode = savedMode ?? .clean
        self.language = defaults.string(forKey: "language") ?? "auto"
        self.whisperModelPath = defaults.string(forKey: "whisperModelPath") ?? Self.defaultModelPath
        self.autoRecordMeetings = defaults.object(forKey: "autoRecordMeetings") as? Bool ?? true
        self.autoSummarizeMeetings = defaults.object(forKey: "autoSummarizeMeetings") as? Bool ?? true
        self.agyPath = defaults.string(forKey: "agyPath") ?? (NSHomeDirectory() + "/.local/bin/agy")
        self.agyModel = defaults.string(forKey: "agyModel") ?? ""
        self.keepInClipboard = defaults.object(forKey: "keepInClipboard") as? Bool ?? true
        self.summaryPrompt = defaults.string(forKey: "summaryPrompt") ?? Self.defaultSummaryPrompt
        self.notesDirectory = defaults.string(forKey: "notesDirectory") ?? Self.defaultNotesDir

        try? FileManager.default.createDirectory(at: Self.defaultModelsDir, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(atPath: self.notesDirectory, withIntermediateDirectories: true)
    }

    var isWhisperModelInstalled: Bool {
        FileManager.default.fileExists(atPath: whisperModelPath)
    }

    var isCohereRuntimeInstalled: Bool {
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: Self.mlxPythonPath) else { return false }
        let libDir = Self.mlxVenvDir.appendingPathComponent("lib", isDirectory: true)
        guard let pyDirs = try? fm.contentsOfDirectory(at: libDir, includingPropertiesForKeys: nil) else {
            return false
        }
        return pyDirs.contains { dir in
            fm.fileExists(atPath: dir.appendingPathComponent("site-packages/mlx_audio").path)
        }
    }

    var isModelInstalled: Bool {
        if transcriptionEngine.isCohere {
            return isCohereRuntimeInstalled
        }
        return isWhisperModelInstalled
    }

    var isLanguageSupportedByActiveEngine: Bool {
        if transcriptionEngine.isCohere {
            return Self.cohereSupportedLanguages.contains(language)
        }
        return true
    }

    func availableModels() -> [URL] {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: Self.defaultModelsDir, includingPropertiesForKeys: nil) else {
            return []
        }
        return items.filter { $0.pathExtension == "bin" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}
