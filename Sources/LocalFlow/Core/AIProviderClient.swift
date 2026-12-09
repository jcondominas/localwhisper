import Foundation

enum AIProviderError: LocalizedError {
    case binaryNotFound(provider: String, binary: String)
    case missingAPIKey(provider: String)
    case invalidURL(String)
    case executionFailed(provider: String, message: String)
    case emptyResponse(provider: String)

    var errorDescription: String? {
        switch self {
        case .binaryNotFound(let provider, let binary):
            return "No se encontró el CLI `\(binary)` para \(provider). Instálalo o configura su ruta en Ajustes → Reuniones & IA."
        case .missingAPIKey(let provider):
            return "Falta la API Key de \(provider). Añádela en Ajustes → Reuniones & IA."
        case .invalidURL(let url):
            return "La URL configurada no es válida: \(url)"
        case .executionFailed(let provider, let message):
            return "Error en \(provider): \(message)"
        case .emptyResponse(let provider):
            return "\(provider) devolvió una respuesta vacía."
        }
    }
}

/// Unified client that routes AI prompts (email formatting & meeting summaries)
/// to whichever subscription CLI or API provider the user configured in Settings.
enum AIProviderClient {

    // MARK: - Public Entry Points

    /// Runs a text completion using the currently active AIProvider in AppSettings.
    static func complete(
        prompt: String,
        modelOverride: String? = nil,
        lowEffort: Bool = false
    ) async throws -> String {
        let config = await MainActor.run { captureConfig(modelOverride: modelOverride) }

        switch config.provider {
        case .antigravityCLI:
            return try await runAntigravityCLI(config: config, prompt: prompt, lowEffort: lowEffort)
        case .claudeCLI:
            return try await runClaudeCLI(config: config, prompt: prompt)
        case .codexCLI:
            return try await runCodexCLI(config: config, prompt: prompt)
        case .geminiCLI:
            return try await runGeminiCLI(config: config, prompt: prompt)
        case .anthropicAPI:
            return try await runAnthropicAPI(config: config, prompt: prompt)
        case .openAIAPI:
            return try await runOpenAIAPI(config: config, prompt: prompt)
        case .geminiAPI:
            return try await runGeminiAPI(config: config, prompt: prompt)
        }
    }

    /// Sends a tiny ping prompt to verify CLI login or API credentials.
    static func testConnection() async throws -> String {
        let providerName = await MainActor.run { AppSettings.shared.aiProvider.shortName }
        let reply = try await complete(
            prompt: "Responde únicamente con la palabra: OK",
            lowEffort: true
        )
        let preview = reply.replacingOccurrences(of: "\n", with: " ").prefix(40)
        return "Conexión correcta con \(providerName) (\(preview))"
    }

    // MARK: - Snapshot of MainActor Settings

    private struct ResolvedConfig: Sendable {
        let provider: AIProvider
        let cliPath: String
        let model: String
        let apiKey: String
        let baseURL: String
    }

    @MainActor
    private static func captureConfig(modelOverride: String?) -> ResolvedConfig {
        let s = AppSettings.shared
        let provider = s.aiProvider
        let overrideTrimmed = modelOverride?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let defaultModel = s.activeAIModel.trimmingCharacters(in: .whitespacesAndNewlines)
        let chosenModel = overrideTrimmed.isEmpty ? defaultModel : overrideTrimmed

        let apiKey: String
        let baseURL: String
        switch provider {
        case .anthropicAPI:
            apiKey = s.anthropicAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
            baseURL = s.anthropicBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        case .openAIAPI:
            apiKey = s.openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
            baseURL = s.openAIBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        case .geminiAPI:
            apiKey = s.geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
            baseURL = s.geminiAPIBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        default:
            apiKey = ""
            baseURL = ""
        }

        return ResolvedConfig(
            provider: provider,
            cliPath: s.activeCLIPath.trimmingCharacters(in: .whitespacesAndNewlines),
            model: chosenModel,
            apiKey: apiKey,
            baseURL: baseURL
        )
    }

    // MARK: - Binary Resolution & PATH Discovery (macOS GUI App Safe)

    static func resolveBinaryPath(for provider: AIProvider, preferred: String) -> String? {
        guard let binary = provider.binaryName else { return nil }
        let fm = FileManager.default

        let expandedPreferred = (preferred as NSString).expandingTildeInPath
        if !expandedPreferred.isEmpty && fm.isExecutableFile(atPath: expandedPreferred) {
            return expandedPreferred
        }

        for dir in standardBinaryDirectories() {
            let candidate = (dir as NSString).appendingPathComponent(binary)
            if fm.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    private static func standardBinaryDirectories() -> [String] {
        let home = NSHomeDirectory()
        let fm = FileManager.default

        var dirs: [String] = [
            home + "/.local/bin",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            home + "/.npm-global/bin",
            home + "/.volta/bin",
            home + "/.asdf/shims",
            home + "/.local/share/mise/shims",
            home + "/.bun/bin",
            home + "/.cargo/bin"
        ]

        // Scan NVM node versions (newest first) so `codex`, `gemini`, `claude`, and `node` are found in GUI apps
        let nvmDir = home + "/.nvm/versions/node"
        if let versions = try? fm.contentsOfDirectory(atPath: nvmDir) {
            for v in versions.sorted(by: { $0.compare($1, options: .numeric) == .orderedDescending }) {
                dirs.append("\(nvmDir)/\(v)/bin")
            }
        }

        // Scan fnm node versions
        let fnmDir = home + "/Library/Application Support/fnm/node-versions"
        if let versions = try? fm.contentsOfDirectory(atPath: fnmDir) {
            for v in versions.sorted(by: { $0.compare($1, options: .numeric) == .orderedDescending }) {
                dirs.append("\(fnmDir)/\(v)/installation/bin")
            }
        }

        dirs.append(contentsOf: ["/usr/bin", "/bin"])
        return dirs
    }

    private static func buildEnvironment(binaryPath: String) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let binaryDir = (binaryPath as NSString).deletingLastPathComponent
        var pathParts = [binaryDir] + standardBinaryDirectories()
        if let existing = env["PATH"], !existing.isEmpty {
            pathParts.append(existing)
        }
        // Deduplicate preserving order
        var seen = Set<String>()
        let unique = pathParts.filter { !$0.isEmpty && seen.insert($0).inserted }
        env["PATH"] = unique.joined(separator: ":")
        return env
    }

    // MARK: - CLI Runners

    private static func runAntigravityCLI(config: ResolvedConfig, prompt: String, lowEffort: Bool) async throws -> String {
        guard let path = resolveBinaryPath(for: .antigravityCLI, preferred: config.cliPath) else {
            throw AIProviderError.binaryNotFound(provider: config.provider.shortName, binary: "agy")
        }

        func makeArgs(withEffort: Bool) -> [String] {
            var args = [
                "--disable-slash-commands",
                "--output-format", "text"
            ]
            if !config.model.isEmpty {
                args.append(contentsOf: ["--model", config.model])
            }
            if withEffort {
                args.append(contentsOf: ["--effort", "low"])
            }
            args.append("--print=\(prompt)")
            return args
        }

        do {
            return try await executeProcess(
                executablePath: path,
                arguments: makeArgs(withEffort: lowEffort),
                stdinText: nil,
                providerName: config.provider.shortName
            )
        } catch {
            if lowEffort {
                return try await executeProcess(
                    executablePath: path,
                    arguments: makeArgs(withEffort: false),
                    stdinText: nil,
                    providerName: config.provider.shortName
                )
            }
            throw error
        }
    }

    private static func runClaudeCLI(config: ResolvedConfig, prompt: String) async throws -> String {
        guard let path = resolveBinaryPath(for: .claudeCLI, preferred: config.cliPath) else {
            throw AIProviderError.binaryNotFound(provider: config.provider.shortName, binary: "claude")
        }

        var args = ["-p", "--output-format", "text"]
        if !config.model.isEmpty {
            args.append(contentsOf: ["--model", config.model])
        }

        return try await executeProcess(
            executablePath: path,
            arguments: args,
            stdinText: prompt,
            providerName: config.provider.shortName
        )
    }

    private static func runCodexCLI(config: ResolvedConfig, prompt: String) async throws -> String {
        guard let path = resolveBinaryPath(for: .codexCLI, preferred: config.cliPath) else {
            throw AIProviderError.binaryNotFound(provider: config.provider.shortName, binary: "codex")
        }

        let tmpOutURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("localflow_codex_\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: tmpOutURL) }

        var args = [
            "exec",
            "--skip-git-repo-check",
            "--sandbox", "read-only",
            "--ephemeral",
            "-o", tmpOutURL.path
        ]
        if !config.model.isEmpty {
            args.append(contentsOf: ["-m", config.model])
        }
        args.append("-")

        let stdoutText = try await executeProcess(
            executablePath: path,
            arguments: args,
            stdinText: prompt,
            providerName: config.provider.shortName,
            allowEmptyStdout: true
        )

        if let fileText = try? String(contentsOf: tmpOutURL, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !fileText.isEmpty {
            return fileText
        }

        let cleanStdout = stdoutText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanStdout.isEmpty else {
            throw AIProviderError.emptyResponse(provider: config.provider.shortName)
        }
        return cleanStdout
    }

    private static func runGeminiCLI(config: ResolvedConfig, prompt: String) async throws -> String {
        guard let path = resolveBinaryPath(for: .geminiCLI, preferred: config.cliPath) else {
            throw AIProviderError.binaryNotFound(provider: config.provider.shortName, binary: "gemini")
        }

        var args = ["-p", "", "--output-format", "text"]
        if !config.model.isEmpty {
            args.append(contentsOf: ["-m", config.model])
        }

        return try await executeProcess(
            executablePath: path,
            arguments: args,
            stdinText: prompt,
            providerName: config.provider.shortName
        )
    }

    private static func executeProcess(
        executablePath: String,
        arguments: [String],
        stdinText: String?,
        providerName: String,
        allowEmptyStdout: Bool = false
    ) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executablePath)
                process.arguments = arguments
                process.environment = buildEnvironment(binaryPath: executablePath)
                process.currentDirectoryURL = FileManager.default.temporaryDirectory

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe

                var stdinPipe: Pipe?
                if stdinText != nil {
                    let pipe = Pipe()
                    process.standardInput = pipe
                    stdinPipe = pipe
                } else {
                    process.standardInput = FileHandle.nullDevice
                }

                do {
                    try process.run()

                    // Write stdin on a background queue and close write end so the CLI receives EOF
                    if let stdinText, let stdinPipe {
                        let data = Data(stdinText.utf8)
                        DispatchQueue.global(qos: .userInitiated).async {
                            stdinPipe.fileHandleForWriting.write(data)
                            try? stdinPipe.fileHandleForWriting.close()
                        }
                    }

                    // Drain stdout and stderr concurrently to avoid pipe-buffer deadlocks
                    var outData = Data()
                    var errData = Data()
                    let group = DispatchGroup()

                    group.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                        group.leave()
                    }

                    group.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                        group.leave()
                    }

                    process.waitUntilExit()
                    group.wait()

                    let output = String(data: outData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

                    if process.terminationStatus == 0 && (!output.isEmpty || allowEmptyStdout) {
                        continuation.resume(returning: output)
                    } else {
                        let detail = errText.isEmpty ? "Código de salida \(process.terminationStatus)" : errText
                        continuation.resume(throwing: AIProviderError.executionFailed(provider: providerName, message: detail))
                    }
                } catch {
                    continuation.resume(throwing: AIProviderError.executionFailed(provider: providerName, message: error.localizedDescription))
                }
            }
        }
    }

    // MARK: - Direct HTTP API Runners

    private static func runAnthropicAPI(config: ResolvedConfig, prompt: String) async throws -> String {
        guard !config.apiKey.isEmpty else {
            throw AIProviderError.missingAPIKey(provider: config.provider.shortName)
        }

        let base = normalizedBaseURL(config.baseURL, fallback: AIProvider.anthropicAPI.defaultBaseURL)
        guard let url = URL(string: "\(base)/messages") else {
            throw AIProviderError.invalidURL("\(base)/messages")
        }

        let model = config.model.isEmpty ? AIProvider.anthropicAPI.defaultModelPlaceholder : config.model
        let body: [String: Any] = [
            "model": model,
            "max_tokens": 4096,
            "messages": [
                ["role": "user", "content": prompt]
            ]
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(config.apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        try validateHTTPResponse(response, data: data, provider: config.provider.shortName)

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = json["content"] as? [[String: Any]] else {
            throw AIProviderError.emptyResponse(provider: config.provider.shortName)
        }

        let text = content
            .filter { ($0["type"] as? String) == "text" }
            .compactMap { $0["text"] as? String }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !text.isEmpty else {
            throw AIProviderError.emptyResponse(provider: config.provider.shortName)
        }
        return text
    }

    private static func runOpenAIAPI(config: ResolvedConfig, prompt: String) async throws -> String {
        let base = normalizedBaseURL(config.baseURL, fallback: AIProvider.openAIAPI.defaultBaseURL)
        let lowerBase = base.lowercased()
        let isLocal = lowerBase.contains("localhost") || lowerBase.contains("127.0.0.1") || lowerBase.contains("::1")

        if !isLocal && config.apiKey.isEmpty {
            throw AIProviderError.missingAPIKey(provider: config.provider.shortName)
        }

        let endpoint = base.hasSuffix("/chat/completions") ? base : "\(base)/chat/completions"
        guard let url = URL(string: endpoint) else {
            throw AIProviderError.invalidURL(endpoint)
        }

        let model = config.model.isEmpty ? AIProvider.openAIAPI.defaultModelPlaceholder : config.model
        let body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "user", "content": prompt]
            ]
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !config.apiKey.isEmpty {
            request.setValue("Bearer \(config.apiKey)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        try validateHTTPResponse(response, data: data, provider: config.provider.shortName)

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any] else {
            throw AIProviderError.emptyResponse(provider: config.provider.shortName)
        }

        let text: String
        if let str = message["content"] as? String {
            text = str.trimmingCharacters(in: .whitespacesAndNewlines)
        } else if let parts = message["content"] as? [[String: Any]] {
            text = parts.compactMap { $0["text"] as? String }.joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            text = ""
        }

        guard !text.isEmpty else {
            throw AIProviderError.emptyResponse(provider: config.provider.shortName)
        }
        return text
    }

    private static func runGeminiAPI(config: ResolvedConfig, prompt: String) async throws -> String {
        guard !config.apiKey.isEmpty else {
            throw AIProviderError.missingAPIKey(provider: config.provider.shortName)
        }

        let base = normalizedBaseURL(config.baseURL, fallback: AIProvider.geminiAPI.defaultBaseURL)
        let model = config.model.isEmpty ? AIProvider.geminiAPI.defaultModelPlaceholder : config.model
        let cleanModel = model.hasPrefix("models/") ? String(model.dropFirst("models/".count)) : model
        let endpoint = "\(base)/models/\(cleanModel):generateContent"
        guard let url = URL(string: endpoint) else {
            throw AIProviderError.invalidURL(endpoint)
        }

        let body: [String: Any] = [
            "contents": [
                [
                    "role": "user",
                    "parts": [["text": prompt]]
                ]
            ]
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(config.apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        try validateHTTPResponse(response, data: data, provider: config.provider.shortName)

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else {
            throw AIProviderError.emptyResponse(provider: config.provider.shortName)
        }

        let text = parts
            .compactMap { $0["text"] as? String }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !text.isEmpty else {
            throw AIProviderError.emptyResponse(provider: config.provider.shortName)
        }
        return text
    }

    // MARK: - HTTP Helpers

    private static func normalizedBaseURL(_ raw: String, fallback: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let chosen = trimmed.isEmpty ? fallback : trimmed
        return chosen.hasSuffix("/") ? String(chosen.dropLast()) : chosen
    }

    private static func validateHTTPResponse(_ response: URLResponse, data: Data, provider: String) throws {
        guard let http = response as? HTTPURLResponse else {
            throw AIProviderError.executionFailed(provider: provider, message: "Respuesta HTTP inválida")
        }
        guard (200...299).contains(http.statusCode) else {
            let apiMessage = extractErrorMessage(from: data) ?? "HTTP \(http.statusCode)"
            throw AIProviderError.executionFailed(provider: provider, message: apiMessage)
        }
    }

    private static func extractErrorMessage(from data: Data) -> String? {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let errObj = json["error"] as? [String: Any], let msg = errObj["message"] as? String, !msg.isEmpty {
                return msg
            }
            if let msg = json["message"] as? String, !msg.isEmpty {
                return msg
            }
        }
        let raw = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return raw?.isEmpty == false ? String(raw!.prefix(260)) : nil
    }
}
