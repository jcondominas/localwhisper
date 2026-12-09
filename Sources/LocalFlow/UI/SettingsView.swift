import SwiftUI

struct SettingsView: View {
    var embeddedInHub: Bool = false

    @ObservedObject var controller = AppController.shared
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var permissions = PermissionsManager.shared
    @ObservedObject var whisper = WhisperServerManager.shared
    @ObservedObject var cohere = CohereServerManager.shared
    @ObservedObject var transcription = TranscriptionManager.shared

    @State private var isDownloadingModel = false
    @State private var downloadProgress: String = ""
    @State private var showAPIKey = false
    @State private var isTestingAI = false
    @State private var aiTestMessage: String?
    @State private var aiTestSucceeded = false

    var body: some View {
        VStack(spacing: 0) {
            if embeddedInHub {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Ajustes")
                            .font(.system(size: 24, weight: .bold))
                        Text("Configura tu tecla de dictado, motor de transcripción local (Whisper / Cohere 2.0), reuniones y permisos.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 10)
            }

            // Always-visible top tab bar (never collapses behind >> chevron on macOS 26)
            HStack(spacing: 6) {
                ForEach(SettingsTab.allCases) { tab in
                    let isSelected = controller.selectedSettingsTab == tab
                    Button {
                        controller.selectedSettingsTab = tab
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: tab.icon)
                                .font(.caption)
                            Text(tab.rawValue)
                                .font(.subheadline.weight(isSelected ? .semibold : .regular))
                            if tab == .permissions && (!permissions.microphoneGranted || !permissions.accessibilityGranted) {
                                Circle()
                                    .fill(Color.orange)
                                    .frame(width: 6, height: 6)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            isSelected ? Color.accentColor.opacity(0.16) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 7)
                        )
                        .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
                if embeddedInHub { Spacer() }
            }
            .padding(.horizontal, embeddedInHub ? 20 : 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            Group {
                switch controller.selectedSettingsTab {
                case .dictation:
                    generalTab
                case .whisper:
                    whisperTab
                case .meetings:
                    meetingsTab
                case .permissions:
                    permissionsTab
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: embeddedInHub ? 600 : 580, minHeight: embeddedInHub ? 480 : 460)
    }

    private var availableEmailHotkeys: [EmailHotkeyOption] {
        EmailHotkeyOption.allCases.filter { opt in
            opt.hotkeyOption != settings.hotkey
        }
    }

    private var activeCLIPathBinding: Binding<String> {
        Binding(
            get: { settings.activeCLIPath },
            set: { settings.activeCLIPath = $0 }
        )
    }

    private var activeAIModelBinding: Binding<String> {
        Binding(
            get: { settings.activeAIModel },
            set: { settings.activeAIModel = $0 }
        )
    }

    private var activeAPIKeyBinding: Binding<String> {
        Binding(
            get: {
                switch settings.aiProvider {
                case .anthropicAPI: return settings.anthropicAPIKey
                case .openAIAPI: return settings.openAIAPIKey
                case .geminiAPI: return settings.geminiAPIKey
                default: return ""
                }
            },
            set: { newValue in
                switch settings.aiProvider {
                case .anthropicAPI: settings.anthropicAPIKey = newValue
                case .openAIAPI: settings.openAIAPIKey = newValue
                case .geminiAPI: settings.geminiAPIKey = newValue
                default: break
                }
            }
        )
    }

    private var activeBaseURLBinding: Binding<String> {
        Binding(
            get: {
                switch settings.aiProvider {
                case .anthropicAPI: return settings.anthropicBaseURL
                case .openAIAPI: return settings.openAIBaseURL
                case .geminiAPI: return settings.geminiAPIBaseURL
                default: return ""
                }
            },
            set: { newValue in
                switch settings.aiProvider {
                case .anthropicAPI: settings.anthropicBaseURL = newValue
                case .openAIAPI: settings.openAIBaseURL = newValue
                case .geminiAPI: settings.geminiAPIBaseURL = newValue
                default: break
                }
            }
        )
    }

    private var generalTab: some View {
        Form {
            Section("Dictado rápido (local)") {
                Picker("Tecla de dictado normal:", selection: $settings.hotkey) {
                    ForEach(HotkeyOption.allCases) { opt in
                        Text(opt.displayName).tag(opt)
                    }
                }

                if settings.hotkey == .fnKey {
                    HStack {
                        Text("Consejo MacBook: en Ajustes del Sistema → Teclado, pon \"Al pulsar 🌐\" en \"No hacer nada\" para que no salte el selector de emojis.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Abrir Teclado") {
                            permissions.openKeyboardSettings()
                        }
                        .controlSize(.small)
                    }
                }

                Picker("Idioma de transcripción:", selection: $settings.language) {
                    Text("Automático (ES / EN / ...)").tag("auto")
                    Text("Español (es)").tag("es")
                    Text("Inglés (en)").tag("en")
                    Text("Catalán (ca — solo Whisper)").tag("ca")
                    Text("Francés (fr)").tag("fr")
                    Text("Alemán (de)").tag("de")
                    Text("Italiano (it)").tag("it")
                    Text("Portugués (pt)").tag("pt")
                }
                .onChange(of: settings.language) { _, _ in
                    if !settings.transcriptionEngine.isCohere {
                        Task { await transcription.startActiveEngine() }
                    }
                }

                if settings.transcriptionEngine.isCohere && !settings.isLanguageSupportedByActiveEngine {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(
                            settings.isWhisperModelInstalled
                                ? "Cohere Transcribe 2.0 no soporta Catalán (14 idiomas). LocalFlow usará Whisper automáticamente mientras tengas Catalán seleccionado."
                                : "Cohere Transcribe 2.0 no soporta Catalán. Cambia el motor a Whisper o descarga el modelo Whisper en Motor IA."
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }

                Toggle("Mantener texto dictado en el portapapeles tras pegarlo", isOn: $settings.keepInClipboard)
            }

            Section("Modo Email con IA (✨)") {
                Picker("Tecla para dictar email:", selection: $settings.emailHotkey) {
                    ForEach(availableEmailHotkeys) { opt in
                        Text(opt.displayName).tag(opt)
                    }
                }

                if settings.emailHotkey != .disabled {
                    Text("Mantén pulsada **\(settings.emailHotkey.displayName)** para dictar (o doble toque manos libres): LocalFlow transcribe en local y pasa el texto por **\(settings.aiProvider.shortName)** para eliminar muletillas y formatearlo como un correo profesional antes de pegarlo.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Picker("Tono por defecto:", selection: $settings.emailTone) {
                    ForEach(EmailTone.allCases) { tone in
                        Text(tone.displayName).tag(tone)
                    }
                }
                .pickerStyle(.segmented)

                TextField(
                    "Modelo rápido solo para emails (opcional):",
                    text: $settings.emailAgyModel,
                    prompt: Text("Mismo que \(settings.aiProvider.shortName)")
                )
                    .font(.caption.monospaced())

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Prompt de formateo de email:")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Restaurar por defecto") {
                            settings.emailPrompt = AppSettings.defaultEmailPrompt
                        }
                        .controlSize(.mini)
                        .disabled(settings.emailPrompt == AppSettings.defaultEmailPrompt)
                    }
                    TextEditor(text: $settings.emailPrompt)
                        .font(.caption)
                        .frame(height: 110)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25)))
                }

                HStack(spacing: 8) {
                    Image(systemName: settings.isActiveAIProviderConfigured ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(settings.isActiveAIProviderConfigured ? .green : .orange)
                    Text(settings.activeAIProviderStatusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Spacer()
                    Button("Cambiar proveedor") {
                        controller.selectedSettingsTab = .meetings
                    }
                    .controlSize(.small)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var whisperTab: some View {
        Form {
            Section("Motor de transcripción local (Apple Silicon)") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(TranscriptionEngine.allCases) { engine in
                        let isSelected = settings.transcriptionEngine == engine
                        Button {
                            guard settings.transcriptionEngine != engine else { return }
                            settings.transcriptionEngine = engine
                            Task { await transcription.startActiveEngine() }
                        } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                                    .padding(.top, 1)

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(engine.displayName)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                        if engine == .cohereNano {
                                            Text("Recomendado ES/EN")
                                                .font(.caption2.weight(.semibold))
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Color.accentColor.opacity(0.16), in: Capsule())
                                                .foregroundStyle(Color.accentColor)
                                        }
                                    }
                                    Text(engine.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .padding(9)
                            .background(
                                isSelected ? Color.accentColor.opacity(0.08) : Color.secondary.opacity(0.05),
                                in: RoundedRectangle(cornerRadius: 8)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(isSelected ? Color.accentColor.opacity(0.45) : Color.clear, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)

                HStack {
                    Text("Estado del motor activo:")
                    Spacer()
                    if cohere.isLoading && settings.transcriptionEngine.isCohere {
                        ProgressView().controlSize(.small)
                    } else {
                        Circle()
                            .fill(transcription.isRunning ? Color.green : Color.orange)
                            .frame(width: 8, height: 8)
                    }
                    Text(transcription.statusMessage)
                        .foregroundStyle(.secondary)
                }
            }

            if settings.transcriptionEngine.isCohere {
                Section("Cohere Transcribe 2.0 (MLX · Apple Silicon)") {
                    Picker("Estilo de transcripción:", selection: $settings.cohereTranscriptMode) {
                        ForEach(CohereTranscriptMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }

                    HStack {
                        Text("Modelo MLX:")
                        Spacer()
                        Text(settings.transcriptionEngine.cohereModelID ?? "")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }

                    HStack {
                        Text("Entorno Python MLX:")
                        Spacer()
                        Image(systemName: settings.isCohereRuntimeInstalled ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                            .foregroundStyle(settings.isCohereRuntimeInstalled ? .green : .orange)
                        Text(settings.isCohereRuntimeInstalled ? "Instalado (mlx-audio)" : "No instalado")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    HStack {
                        Button("Reiniciar motor Cohere") {
                            Task { await transcription.restartActiveEngine() }
                        }
                        .disabled(!settings.isCohereRuntimeInstalled || cohere.isInstallingRuntime)

                        Spacer()

                        Button(
                            cohere.isInstallingRuntime
                                ? "Instalando..."
                                : (settings.isCohereRuntimeInstalled ? "Reinstalar / Actualizar MLX" : "Instalar entorno MLX (1 clic)")
                        ) {
                            cohere.installRuntime(preloadModelID: settings.transcriptionEngine.cohereModelID)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(cohere.isInstallingRuntime)
                    }

                    if !cohere.installProgress.isEmpty {
                        Text(cohere.installProgress)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }

                    Text("Soporta 14 idiomas (ES, EN, FR, DE, IT, PT, NL, PL, EL, AR, ZH, JA, KO, VI) con timestamps nativos por palabra. El modelo se descarga automáticamente de Hugging Face la primera vez que arranca. Los snippets y variantes habladas del Diccionario siguen funcionando mediante post-procesado.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Section("Whisper local (whisper.cpp Metal)") {
                    HStack {
                        Text("Ruta del modelo (.bin):")
                        Spacer()
                        Text(URL(fileURLWithPath: settings.whisperModelPath).lastPathComponent)
                            .font(.caption.monospaced())
                            .foregroundStyle(settings.isWhisperModelInstalled ? Color.primary : Color.orange)
                    }

                    HStack {
                        Button("Reiniciar motor Whisper") {
                            Task { await transcription.restartActiveEngine() }
                        }
                        .disabled(!settings.isWhisperModelInstalled)

                        Spacer()

                        Button(isDownloadingModel ? "Descargando..." : "Descargar large-v3-turbo (574 MB)") {
                            downloadDefaultModel()
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isDownloadingModel)
                    }

                    if !downloadProgress.isEmpty {
                        Text(downloadProgress)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var meetingsTab: some View {
        Form {
            Section("Proveedor de IA (Modo Email y Resúmenes de reuniones)") {
                Picker("Proveedor activo:", selection: $settings.aiProvider) {
                    Section("Suscripciones (CLI local · sin coste API extra)") {
                        ForEach(AIProvider.cliProviders) { provider in
                            Text(provider.displayName).tag(provider)
                        }
                    }
                    Section("API Key / LLM local") {
                        ForEach(AIProvider.apiProviders) { provider in
                            Text(provider.displayName).tag(provider)
                        }
                    }
                }
                .onChange(of: settings.aiProvider) { _, _ in
                    aiTestMessage = nil
                    showAPIKey = false
                }

                Text(settings.aiProvider.setupHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if settings.aiProvider.isCLI {
                    let detectedPath = AIProviderClient.resolveBinaryPath(
                        for: settings.aiProvider,
                        preferred: settings.activeCLIPath
                    )
                    HStack(spacing: 6) {
                        TextField(
                            "Ruta del CLI (opcional):",
                            text: activeCLIPathBinding,
                            prompt: Text(detectedPath ?? "Auto-detectar (\(settings.aiProvider.binaryName ?? ""))")
                        )
                        .font(.caption.monospaced())

                        if !settings.activeCLIPath.isEmpty {
                            Button("Auto") {
                                settings.activeCLIPath = ""
                            }
                            .controlSize(.small)
                            .help("Usar detección automática del binario")
                        }
                    }

                    TextField(
                        "Modelo (opcional):",
                        text: activeAIModelBinding,
                        prompt: Text(settings.aiProvider.defaultModelPlaceholder)
                    )
                    .font(.caption.monospaced())
                } else {
                    HStack(spacing: 6) {
                        if showAPIKey {
                            TextField("API Key:", text: activeAPIKeyBinding, prompt: Text("sk-... / AIza..."))
                                .font(.caption.monospaced())
                        } else {
                            SecureField("API Key:", text: activeAPIKeyBinding, prompt: Text("Guardada en Llavero de macOS"))
                                .font(.caption.monospaced())
                        }
                        Button {
                            showAPIKey.toggle()
                        } label: {
                            Image(systemName: showAPIKey ? "eye.slash" : "eye")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                        .help(showAPIKey ? "Ocultar API Key" : "Mostrar API Key")
                    }

                    TextField(
                        "Modelo:",
                        text: activeAIModelBinding,
                        prompt: Text(settings.aiProvider.defaultModelPlaceholder)
                    )
                    .font(.caption.monospaced())

                    TextField(
                        "Base URL:",
                        text: activeBaseURLBinding,
                        prompt: Text(settings.aiProvider.defaultBaseURL)
                    )
                    .font(.caption.monospaced())

                    if settings.aiProvider == .openAIAPI {
                        HStack(spacing: 6) {
                            Text("Presets rápidos:")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Button("OpenAI") {
                                settings.openAIBaseURL = "https://api.openai.com/v1"
                                settings.openAIModel = "gpt-4.1-mini"
                            }
                            .controlSize(.mini)
                            Button("Ollama local") {
                                settings.openAIBaseURL = "http://localhost:11434/v1"
                                settings.openAIModel = "llama3.2"
                            }
                            .controlSize(.mini)
                            Button("OpenRouter") {
                                settings.openAIBaseURL = "https://openrouter.ai/api/v1"
                                settings.openAIModel = "anthropic/claude-sonnet-4.5"
                            }
                            .controlSize(.mini)
                            Spacer()
                        }
                    }
                }

                HStack(spacing: 8) {
                    Image(systemName: settings.isActiveAIProviderConfigured ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(settings.isActiveAIProviderConfigured ? .green : .orange)
                    Text(settings.activeAIProviderStatusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Spacer()
                    Button {
                        testActiveAIProvider()
                    } label: {
                        if isTestingAI {
                            HStack(spacing: 4) {
                                ProgressView().controlSize(.mini)
                                Text("Probando...")
                            }
                        } else {
                            Text("Probar conexión")
                        }
                    }
                    .controlSize(.small)
                    .disabled(isTestingAI || !settings.isActiveAIProviderConfigured)
                }

                if let aiTestMessage {
                    HStack(spacing: 6) {
                        Image(systemName: aiTestSucceeded ? "checkmark.seal.fill" : "xmark.octagon.fill")
                            .foregroundStyle(aiTestSucceeded ? .green : .red)
                        Text(aiTestMessage)
                            .font(.caption)
                            .foregroundStyle(aiTestSucceeded ? Color.primary : Color.red)
                            .textSelection(.enabled)
                    }
                }
            }

            Section("Detección automática de reuniones") {
                Toggle("Grabar automáticamente al entrar en Slack, Google Meet, Zoom o Teams", isOn: $settings.autoRecordMeetings)
                HStack {
                    Text("Carpeta de notas (.md):")
                    Spacer()
                    Text(settings.notesDirectory)
                        .font(.caption.monospaced())
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Button("Abrir") {
                        NSWorkspace.shared.open(URL(fileURLWithPath: settings.notesDirectory))
                    }
                    .controlSize(.small)
                }
            }

            Section("Resúmenes de reuniones") {
                Toggle("Resumir automáticamente al terminar cada reunión", isOn: $settings.autoSummarizeMeetings)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Prompt de resumen:")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Restaurar por defecto") {
                            settings.summaryPrompt = AppSettings.defaultSummaryPrompt
                        }
                        .controlSize(.mini)
                        .disabled(settings.summaryPrompt == AppSettings.defaultSummaryPrompt)
                    }
                    TextEditor(text: $settings.summaryPrompt)
                        .font(.caption)
                        .frame(height: 95)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25)))
                }
            }
        }
        .formStyle(.grouped)
    }

    private func testActiveAIProvider() {
        isTestingAI = true
        aiTestMessage = nil
        Task {
            do {
                let msg = try await AIProviderClient.testConnection()
                aiTestSucceeded = true
                aiTestMessage = msg
            } catch {
                aiTestSucceeded = false
                aiTestMessage = error.localizedDescription
            }
            isTestingAI = false
        }
    }

    private var permissionsTab: some View {
        Form {
            Section("Permisos de macOS necesarios") {
                permissionRow(
                    title: "Micrófono",
                    subtitle: "Para escuchar tu voz al pulsar Fn y en reuniones.",
                    granted: permissions.microphoneGranted
                ) {
                    permissions.requestMicrophone()
                }

                permissionRow(
                    title: "Accesibilidad",
                    subtitle: "Para detectar la tecla Fn globalmente y pegar en el input activo.",
                    granted: permissions.accessibilityGranted
                ) {
                    permissions.requestAccessibility()
                }

                permissionRow(
                    title: "Grabación de pantalla y audio del sistema",
                    subtitle: "Para grabar también la voz de los demás participantes en Meet/Slack/Zoom sin drivers extra.",
                    granted: permissions.screenRecordingGranted
                ) {
                    permissions.requestScreenRecording()
                }

                HStack {
                    Spacer()
                    Button("Comprobar de nuevo") {
                        permissions.refresh()
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func permissionRow(title: String, subtitle: String, granted: Bool, action: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(granted ? .green : .orange)
                    Text(title).font(.subheadline.weight(.medium))
                }
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if !granted {
                Button("Activar", action: action)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            } else {
                Text("Activo")
                    .font(.caption)
                    .foregroundStyle(.green)
            }
        }
    }

    private func downloadDefaultModel() {
        isDownloadingModel = true
        downloadProgress = "Descargando ggml-large-v3-turbo-q5_0.bin desde HuggingFace..."
        let destPath = AppSettings.defaultModelPath
        let urlStr = "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q5_0.bin"

        Task.detached {
            let dir = URL(fileURLWithPath: destPath).deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
            proc.arguments = ["-L", "--fail", "-o", destPath + ".part", urlStr]
            do {
                try proc.run()
                proc.waitUntilExit()
                if proc.terminationStatus == 0 {
                    try? FileManager.default.removeItem(atPath: destPath)
                    try FileManager.default.moveItem(atPath: destPath + ".part", toPath: destPath)
                    await MainActor.run {
                        AppSettings.shared.whisperModelPath = destPath
                        downloadProgress = "¡Modelo descargado! Arrancando servidor Metal..."
                        isDownloadingModel = false
                    }
                    await TranscriptionManager.shared.startActiveEngine()
                } else {
                    await MainActor.run {
                        downloadProgress = "Error al descargar (código \(proc.terminationStatus))."
                        isDownloadingModel = false
                    }
                }
            } catch {
                await MainActor.run {
                    downloadProgress = "Error: \(error.localizedDescription)"
                    isDownloadingModel = false
                }
            }
        }
    }
}
