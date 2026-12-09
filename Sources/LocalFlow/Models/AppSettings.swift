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

enum AIProvider: String, CaseIterable, Identifiable {
    // Subscription CLIs (use your existing Pro/Plus/Google/Antigravity plan)
    case antigravityCLI = "antigravity_cli"
    case claudeCLI = "claude_cli"
    case codexCLI = "codex_cli"
    case geminiCLI = "gemini_cli"
    // Direct APIs / Local OpenAI-compatible servers (BYOK or Ollama/LM Studio)
    case anthropicAPI = "anthropic_api"
    case openAIAPI = "openai_api"
    case geminiAPI = "gemini_api"

    var id: String { rawValue }

    var isCLI: Bool {
        switch self {
        case .antigravityCLI, .claudeCLI, .codexCLI, .geminiCLI:
            return true
        case .anthropicAPI, .openAIAPI, .geminiAPI:
            return false
        }
    }

    var displayName: String {
        switch self {
        case .antigravityCLI: return "Antigravity CLI (agy)"
        case .claudeCLI: return "Claude Code CLI (suscripción Claude)"
        case .codexCLI: return "Codex CLI (suscripción ChatGPT)"
        case .geminiCLI: return "Gemini CLI (cuenta Google)"
        case .anthropicAPI: return "Anthropic API (Claude · API Key)"
        case .openAIAPI: return "OpenAI / Compatible (ChatGPT, Ollama, OpenRouter)"
        case .geminiAPI: return "Google Gemini API (API Key)"
        }
    }

    var shortName: String {
        switch self {
        case .antigravityCLI: return "Antigravity"
        case .claudeCLI: return "Claude CLI"
        case .codexCLI: return "Codex"
        case .geminiCLI: return "Gemini CLI"
        case .anthropicAPI: return "Claude API"
        case .openAIAPI: return "OpenAI"
        case .geminiAPI: return "Gemini API"
        }
    }

    var subtitle: String {
        switch self {
        case .antigravityCLI: return "Usa tu sesión local de Antigravity (agy)"
        case .claudeCLI: return "Usa tu suscripción Claude Pro/Max con `claude -p`"
        case .codexCLI: return "Usa tu suscripción ChatGPT Plus/Pro con `codex exec`"
        case .geminiCLI: return "Usa tu cuenta de Google con `gemini`"
        case .anthropicAPI: return "Conexión directa a api.anthropic.com con API Key"
        case .openAIAPI: return "API Key de OpenAI, OpenRouter o servidor local (Ollama / LM Studio)"
        case .geminiAPI: return "Conexión directa a Gemini API (Google AI Studio)"
        }
    }

    var binaryName: String? {
        switch self {
        case .antigravityCLI: return "agy"
        case .claudeCLI: return "claude"
        case .codexCLI: return "codex"
        case .geminiCLI: return "gemini"
        case .anthropicAPI, .openAIAPI, .geminiAPI: return nil
        }
    }

    var setupHint: String {
        switch self {
        case .antigravityCLI:
            return "Inicia sesión en Antigravity CLI (`agy`) una vez en Terminal."
        case .claudeCLI:
            return "Instala Claude Code (`npm i -g @anthropic-ai/claude-code` o instalador nativo) e inicia sesión con `claude`."
        case .codexCLI:
            return "Instala Codex (`npm i -g @openai/codex`) e inicia sesión con tu cuenta de ChatGPT usando `codex login`."
        case .geminiCLI:
            return "Instala Gemini CLI (`npm i -g @google/gemini-cli`) e inicia sesión con `gemini`."
        case .anthropicAPI:
            return "Obtén tu API Key en console.anthropic.com. Se guarda de forma segura en el Llavero de macOS."
        case .openAIAPI:
            return "Usa tu API Key de platform.openai.com, o cambia la Base URL para Ollama (`http://localhost:11434/v1`) u OpenRouter."
        case .geminiAPI:
            return "Obtén tu API Key en aistudio.google.com. Se guarda de forma segura en el Llavero de macOS."
        }
    }

    var defaultModelPlaceholder: String {
        switch self {
        case .antigravityCLI: return "Por defecto de agy"
        case .claudeCLI: return "Por defecto de claude (ej. sonnet, haiku)"
        case .codexCLI: return "Por defecto de codex (ej. gpt-5.4-mini)"
        case .geminiCLI: return "Por defecto de gemini (ej. gemini-2.5-flash)"
        case .anthropicAPI: return "claude-sonnet-4-5"
        case .openAIAPI: return "gpt-4.1-mini"
        case .geminiAPI: return "gemini-2.5-flash"
        }
    }

    var defaultBaseURL: String {
        switch self {
        case .anthropicAPI: return "https://api.anthropic.com/v1"
        case .openAIAPI: return "https://api.openai.com/v1"
        case .geminiAPI: return "https://generativelanguage.googleapis.com/v1beta"
        default: return ""
        }
    }

    static var cliProviders: [AIProvider] {
        [.antigravityCLI, .claudeCLI, .codexCLI, .geminiCLI]
    }

    static var apiProviders: [AIProvider] {
        [.anthropicAPI, .openAIAPI, .geminiAPI]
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

    /// Active AI provider for email formatting and meeting summaries
    @Published var aiProvider: AIProvider {
        didSet { UserDefaults.standard.set(aiProvider.rawValue, forKey: "aiProvider") }
    }

    /// Antigravity CLI path
    @Published var agyPath: String {
        didSet { UserDefaults.standard.set(agyPath, forKey: "agyPath") }
    }

    /// Optional Antigravity model ID (empty string uses agy's configured default model)
    @Published var agyModel: String {
        didSet { UserDefaults.standard.set(agyModel, forKey: "agyModel") }
    }

    /// Claude Code CLI path & optional model
    @Published var claudeCLIPath: String {
        didSet { UserDefaults.standard.set(claudeCLIPath, forKey: "claudeCLIPath") }
    }
    @Published var claudeCLIModel: String {
        didSet { UserDefaults.standard.set(claudeCLIModel, forKey: "claudeCLIModel") }
    }

    /// OpenAI Codex CLI path & optional model
    @Published var codexCLIPath: String {
        didSet { UserDefaults.standard.set(codexCLIPath, forKey: "codexCLIPath") }
    }
    @Published var codexCLIModel: String {
        didSet { UserDefaults.standard.set(codexCLIModel, forKey: "codexCLIModel") }
    }

    /// Google Gemini CLI path & optional model
    @Published var geminiCLIPath: String {
        didSet { UserDefaults.standard.set(geminiCLIPath, forKey: "geminiCLIPath") }
    }
    @Published var geminiCLIModel: String {
        didSet { UserDefaults.standard.set(geminiCLIModel, forKey: "geminiCLIModel") }
    }

    /// Anthropic API config (API key stored in macOS Keychain)
    @Published var anthropicAPIKey: String {
        didSet { KeychainHelper.save(anthropicAPIKey, account: AIProvider.anthropicAPI.rawValue) }
    }
    @Published var anthropicModel: String {
        didSet { UserDefaults.standard.set(anthropicModel, forKey: "anthropicModel") }
    }
    @Published var anthropicBaseURL: String {
        didSet { UserDefaults.standard.set(anthropicBaseURL, forKey: "anthropicBaseURL") }
    }

    /// OpenAI / OpenAI-compatible API config (API key stored in macOS Keychain)
    @Published var openAIAPIKey: String {
        didSet { KeychainHelper.save(openAIAPIKey, account: AIProvider.openAIAPI.rawValue) }
    }
    @Published var openAIModel: String {
        didSet { UserDefaults.standard.set(openAIModel, forKey: "openAIModel") }
    }
    @Published var openAIBaseURL: String {
        didSet { UserDefaults.standard.set(openAIBaseURL, forKey: "openAIBaseURL") }
    }

    /// Google Gemini API config (API key stored in macOS Keychain)
    @Published var geminiAPIKey: String {
        didSet { KeychainHelper.save(geminiAPIKey, account: AIProvider.geminiAPI.rawValue) }
    }
    @Published var geminiAPIModel: String {
        didSet { UserDefaults.standard.set(geminiAPIModel, forKey: "geminiAPIModel") }
    }
    @Published var geminiAPIBaseURL: String {
        didSet { UserDefaults.standard.set(geminiAPIBaseURL, forKey: "geminiAPIBaseURL") }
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
        let savedProvider = defaults.string(forKey: "aiProvider").flatMap(AIProvider.init(rawValue:))
        self.aiProvider = savedProvider ?? .antigravityCLI
        self.agyPath = defaults.string(forKey: "agyPath") ?? (NSHomeDirectory() + "/.local/bin/agy")
        self.agyModel = defaults.string(forKey: "agyModel") ?? ""
        self.claudeCLIPath = defaults.string(forKey: "claudeCLIPath") ?? ""
        self.claudeCLIModel = defaults.string(forKey: "claudeCLIModel") ?? ""
        self.codexCLIPath = defaults.string(forKey: "codexCLIPath") ?? ""
        self.codexCLIModel = defaults.string(forKey: "codexCLIModel") ?? ""
        self.geminiCLIPath = defaults.string(forKey: "geminiCLIPath") ?? ""
        self.geminiCLIModel = defaults.string(forKey: "geminiCLIModel") ?? ""
        self.anthropicAPIKey = KeychainHelper.load(account: AIProvider.anthropicAPI.rawValue)
        self.anthropicModel = defaults.string(forKey: "anthropicModel") ?? "claude-sonnet-4-5"
        self.anthropicBaseURL = defaults.string(forKey: "anthropicBaseURL") ?? AIProvider.anthropicAPI.defaultBaseURL
        self.openAIAPIKey = KeychainHelper.load(account: AIProvider.openAIAPI.rawValue)
        self.openAIModel = defaults.string(forKey: "openAIModel") ?? "gpt-4.1-mini"
        self.openAIBaseURL = defaults.string(forKey: "openAIBaseURL") ?? AIProvider.openAIAPI.defaultBaseURL
        self.geminiAPIKey = KeychainHelper.load(account: AIProvider.geminiAPI.rawValue)
        self.geminiAPIModel = defaults.string(forKey: "geminiAPIModel") ?? "gemini-2.5-flash"
        self.geminiAPIBaseURL = defaults.string(forKey: "geminiAPIBaseURL") ?? AIProvider.geminiAPI.defaultBaseURL
        self.keepInClipboard = defaults.object(forKey: "keepInClipboard") as? Bool ?? true
        self.summaryPrompt = defaults.string(forKey: "summaryPrompt") ?? Self.defaultSummaryPrompt
        self.notesDirectory = defaults.string(forKey: "notesDirectory") ?? Self.defaultNotesDir

        try? FileManager.default.createDirectory(at: Self.defaultModelsDir, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(atPath: self.notesDirectory, withIntermediateDirectories: true)
    }

    /// Active model string for the currently selected AIProvider
    var activeAIModel: String {
        get {
            switch aiProvider {
            case .antigravityCLI: return agyModel
            case .claudeCLI: return claudeCLIModel
            case .codexCLI: return codexCLIModel
            case .geminiCLI: return geminiCLIModel
            case .anthropicAPI: return anthropicModel
            case .openAIAPI: return openAIModel
            case .geminiAPI: return geminiAPIModel
            }
        }
        set {
            switch aiProvider {
            case .antigravityCLI: agyModel = newValue
            case .claudeCLI: claudeCLIModel = newValue
            case .codexCLI: codexCLIModel = newValue
            case .geminiCLI: geminiCLIModel = newValue
            case .anthropicAPI: anthropicModel = newValue
            case .openAIAPI: openAIModel = newValue
            case .geminiAPI: geminiAPIModel = newValue
            }
        }
    }

    var activeCLIPath: String {
        get {
            switch aiProvider {
            case .antigravityCLI: return agyPath
            case .claudeCLI: return claudeCLIPath
            case .codexCLI: return codexCLIPath
            case .geminiCLI: return geminiCLIPath
            case .anthropicAPI, .openAIAPI, .geminiAPI: return ""
            }
        }
        set {
            switch aiProvider {
            case .antigravityCLI: agyPath = newValue
            case .claudeCLI: claudeCLIPath = newValue
            case .codexCLI: codexCLIPath = newValue
            case .geminiCLI: geminiCLIPath = newValue
            case .anthropicAPI, .openAIAPI, .geminiAPI: break
            }
        }
    }

    var isActiveAIProviderConfigured: Bool {
        switch aiProvider {
        case .antigravityCLI, .claudeCLI, .codexCLI, .geminiCLI:
            return AIProviderClient.resolveBinaryPath(for: aiProvider, preferred: activeCLIPath) != nil
        case .anthropicAPI:
            return !anthropicAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .geminiAPI:
            return !geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .openAIAPI:
            let base = openAIBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let isLocal = base.contains("localhost") || base.contains("127.0.0.1") || base.contains("::1")
            return isLocal || !openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    var activeAIProviderStatusText: String {
        switch aiProvider {
        case .antigravityCLI, .claudeCLI, .codexCLI, .geminiCLI:
            if let path = AIProviderClient.resolveBinaryPath(for: aiProvider, preferred: activeCLIPath) {
                return "\(aiProvider.shortName) detectado en \(path)"
            }
            let bin = aiProvider.binaryName ?? "CLI"
            return "No se encontró el binario `\(bin)`. Instálalo o indica su ruta en Reuniones & IA."
        case .anthropicAPI:
            return anthropicAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "Falta tu API Key de Anthropic (configúrala en Reuniones & IA)."
                : "Anthropic API configurada (\(anthropicModel.isEmpty ? aiProvider.defaultModelPlaceholder : anthropicModel))."
        case .geminiAPI:
            return geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "Falta tu API Key de Google Gemini (configúrala en Reuniones & IA)."
                : "Gemini API configurada (\(geminiAPIModel.isEmpty ? aiProvider.defaultModelPlaceholder : geminiAPIModel))."
        case .openAIAPI:
            let base = openAIBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let isLocal = base.contains("localhost") || base.contains("127.0.0.1") || base.contains("::1")
            let modelName = openAIModel.isEmpty ? aiProvider.defaultModelPlaceholder : openAIModel
            if isLocal {
                return "Endpoint local OpenAI-compatible configurado (\(modelName))."
            }
            return openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "Falta tu API Key de OpenAI (configúrala en Reuniones & IA)."
                : "OpenAI API configurada (\(modelName))."
        }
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
