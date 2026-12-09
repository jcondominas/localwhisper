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

    var shortBadge: String {
        switch self {
        case .fnKey: return "Fn"
        case .rightOption: return "⌥ Der."
        case .rightCommand: return "⌘ Der."
        }
    }
}

enum EmailHotkeyOption: String, CaseIterable, Identifiable {
    case disabled = "disabled"
    case rightOption = "rightOption"
    case rightCommand = "rightCommand"
    case fnKey = "fn"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .disabled: return "Desactivado (solo botón ✨ en historial)"
        case .rightOption: return "Option derecha (⌥)"
        case .rightCommand: return "Command derecha (⌘)"
        case .fnKey: return "Fn (Globo)"
        }
    }

    var shortBadge: String {
        switch self {
        case .disabled: return ""
        case .rightOption: return "⌥ Der."
        case .rightCommand: return "⌘ Der."
        case .fnKey: return "Fn"
        }
    }

    var hotkeyOption: HotkeyOption? {
        switch self {
        case .disabled: return nil
        case .rightOption: return .rightOption
        case .rightCommand: return .rightCommand
        case .fnKey: return .fnKey
        }
    }
}

enum EmailTone: String, CaseIterable, Identifiable, Codable {
    case formal = "formal"
    case friendly = "friendly"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .formal: return "Formal (trabajo)"
        case .friendly: return "Profesional cercano"
        }
    }

    var shortName: String {
        switch self {
        case .formal: return "Formal"
        case .friendly: return "Cercano"
        }
    }

    var promptGuidance: String {
        switch self {
        case .formal:
            return "Tono formal y profesional de trabajo: cortés, preciso, bien estructurado, con conectores claros y registro cuidado (evita expresiones coloquiales)."
        case .friendly:
            return "Tono profesional cercano: amable, claro, natural y directo, apropiado para compañeros de equipo o clientes habituales, manteniendo buena redacción y estructura."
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
        didSet {
            UserDefaults.standard.set(hotkey.rawValue, forKey: "hotkey")
            // Prevent hotkey collision with dedicated email hotkey
            if emailHotkey.hotkeyOption == hotkey {
                emailHotkey = Self.fallbackEmailHotkey(avoiding: hotkey)
            }
        }
    }

    /// Dedicated hotkey for dictating directly into Antigravity email formatting mode
    @Published var emailHotkey: EmailHotkeyOption {
        didSet { UserDefaults.standard.set(emailHotkey.rawValue, forKey: "emailHotkey") }
    }

    /// Default tone for AI email formatting (Formal vs Profesional cercano)
    @Published var emailTone: EmailTone {
        didSet { UserDefaults.standard.set(emailTone.rawValue, forKey: "emailTone") }
    }

    /// Optional Antigravity model ID specifically for email formatting (empty falls back to agyModel / agy default)
    @Published var emailAgyModel: String {
        didSet { UserDefaults.standard.set(emailAgyModel, forKey: "emailAgyModel") }
    }

    /// Custom prompt template for formatting voice dictations into emails
    @Published var emailPrompt: String {
        didSet { UserDefaults.standard.set(emailPrompt, forKey: "emailPrompt") }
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

    static let defaultEmailPrompt = """
    Eres un asistente experto en redacción de correos electrónicos profesionales a partir de dictados por voz.
    Transforma la siguiente transcripción hablada en un correo electrónico claro, natural y bien redactado, listo para enviar.

    Reglas obligatorias:
    1. Mantén exactamente el mismo idioma en el que está dictado el texto original (español, inglés, catalán, etc.).
    2. Elimina muletillas, dudas, pausas y repeticiones del habla ("eh", "bueno", "o sea", "vale", arranques falsos). Si el hablante se corrige a mitad de frase, quédate solo con la intención final.
    3. Estructura el correo con párrafos bien separados (puntos y aparte), buena puntuación, paréntesis para aclaraciones cuando convenga, conectores fluidos y listas con guiones si enumera varios puntos.
    4. Conserva fielmente todos los datos, nombres, fechas, cifras, enlaces y peticiones del dictado sin inventar información.
    5. Incluye un saludo y una despedida acordes al tono indicado si el mensaje tiene estructura de correo (salvo que sea claramente solo un párrafo suelto para pegar en medio de un borrador).
    6. NO incluyas línea de "Asunto:"/"Subject:" a menos que el hablante la mencione explícitamente.
    7. Devuelve ÚNICAMENTE el texto final del correo, sin explicaciones, sin comentarios previos ni bloques de código Markdown.
    """

    static func fallbackEmailHotkey(avoiding primary: HotkeyOption) -> EmailHotkeyOption {
        switch primary {
        case .fnKey: return .rightOption
        case .rightOption: return .rightCommand
        case .rightCommand: return .rightOption
        }
    }

    private init() {
        let defaults = UserDefaults.standard
        let savedHotkey = defaults.string(forKey: "hotkey").flatMap(HotkeyOption.init(rawValue:))
        let resolvedHotkey = savedHotkey ?? .fnKey
        self.hotkey = resolvedHotkey
        let savedEmailHotkey = defaults.string(forKey: "emailHotkey").flatMap(EmailHotkeyOption.init(rawValue:))
        let defaultEmailKey = Self.fallbackEmailHotkey(avoiding: resolvedHotkey)
        if let savedEmailHotkey, savedEmailHotkey.hotkeyOption != resolvedHotkey {
            self.emailHotkey = savedEmailHotkey
        } else if savedEmailHotkey == .disabled {
            self.emailHotkey = .disabled
        } else {
            self.emailHotkey = defaultEmailKey
        }
        let savedEmailTone = defaults.string(forKey: "emailTone").flatMap(EmailTone.init(rawValue:))
        self.emailTone = savedEmailTone ?? .formal
        self.emailAgyModel = defaults.string(forKey: "emailAgyModel") ?? ""
        self.emailPrompt = defaults.string(forKey: "emailPrompt") ?? Self.defaultEmailPrompt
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
