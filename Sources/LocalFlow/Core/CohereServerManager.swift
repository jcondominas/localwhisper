import Foundation
import Darwin

enum CohereError: LocalizedError {
    case runtimeNotInstalled
    case serverScriptNotFound
    case serverStartFailed(String)
    case transcriptionFailed(String)
    case unsupportedLanguage(String)

    var errorDescription: String? {
        switch self {
        case .runtimeNotInstalled:
            return "Falta instalar el entorno MLX para Cohere Transcribe 2.0. Instálalo desde Ajustes → Motor IA."
        case .serverScriptNotFound:
            return "No se encontró cohere_mlx_server.py. Recompila la app con ./scripts/build_app.sh."
        case .serverStartFailed(let msg):
            return "No se pudo arrancar el servidor Cohere MLX: \(msg)"
        case .transcriptionFailed(let msg):
            return "Error transcribiendo con Cohere 2.0: \(msg)"
        case .unsupportedLanguage(let lang):
            return "Cohere Transcribe 2.0 no soporta el idioma '\(lang)'. Cambia a Whisper o descarga el modelo Whisper para usar respaldo automático."
        }
    }
}

private struct CohereHealthResponse: Codable {
    let status: String?
    let ready: Bool?
    let model: String?
    let error: String?
    let pid: Int?
    let api_version: Int?
}

@MainActor
final class CohereServerManager: ObservableObject {
    static let shared = CohereServerManager()

    @Published var isRunning = false
    @Published var isLoading = false
    @Published var statusMessage = "Detenido"
    @Published var isInstallingRuntime = false
    @Published var installProgress = ""

    private var serverProcess: Process?
    private var serverErrPipe: Pipe?
    private let port = 8179
    private var loadedModelID: String?
    private var lastStderrLine: String = ""

    private init() {}

    static func findServerScript() -> String? {
        var candidates: [String] = []
        if let resURL = Bundle.main.resourceURL {
            candidates.append(resURL.appendingPathComponent("cohere_mlx_server.py").path)
        }
        candidates.append(AppSettings.appSupportDir.appendingPathComponent("cohere_mlx_server.py").path)
        let cwd = FileManager.default.currentDirectoryPath
        candidates.append("\(cwd)/scripts/cohere_mlx_server.py")
        return candidates.first { FileManager.default.fileExists(atPath: $0) }
    }

    static func findInstallScript() -> String? {
        var candidates: [String] = []
        if let resURL = Bundle.main.resourceURL {
            candidates.append(resURL.appendingPathComponent("install_cohere_mlx.sh").path)
        }
        candidates.append(AppSettings.appSupportDir.appendingPathComponent("install_cohere_mlx.sh").path)
        let cwd = FileManager.default.currentDirectoryPath
        candidates.append("\(cwd)/scripts/install_cohere_mlx.sh")
        return candidates.first { FileManager.default.fileExists(atPath: $0) }
    }

    func startIfNeeded(modelID: String) async {
        guard AppSettings.shared.isCohereRuntimeInstalled else {
            statusMessage = "Falta entorno MLX"
            isRunning = false
            isLoading = false
            return
        }

        if isRunning, loadedModelID == modelID, let proc = serverProcess, proc.isRunning {
            if case .ready = await healthStatus(expectedPID: proc.processIdentifier) {
                return
            }
        }

        guard let scriptPath = Self.findServerScript() else {
            statusMessage = "Falta script Cohere"
            isRunning = false
            isLoading = false
            return
        }

        stop()
        await Self.cleanupOrphanedServers(onPort: port, commandMatch: "cohere_mlx_server.py")

        let shortLabel = modelID.contains("nano") ? "Cohere Nano" : "Cohere 2.0"
        isLoading = true
        statusMessage = "Cargando \(shortLabel) (MLX)..."
        lastStderrLine = ""

        let process = Process()
        process.executableURL = URL(fileURLWithPath: AppSettings.mlxPythonPath)
        process.arguments = [
            scriptPath,
            "--model", modelID,
            "--host", "127.0.0.1",
            "--port", "\(port)",
            "--parent-pid", "\(ProcessInfo.processInfo.processIdentifier)"
        ]
        var env = ProcessInfo.processInfo.environment
        env["PYTHONUNBUFFERED"] = "1"
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:" + (env["PATH"] ?? "")
        process.environment = env

        let errPipe = Pipe()
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errPipe

        errPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                // Critical: clear handler on EOF to avoid a 100% CPU busy loop when child exits
                handle.readabilityHandler = nil
                return
            }
            guard let chunk = String(data: data, encoding: .utf8) else { return }
            let lines = chunk
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            guard let last = lines.last else { return }
            NSLog("[LocalFlow] cohere-mlx: %@", last)
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.lastStderrLine = last
                if self.isLoading {
                    if last.localizedCaseInsensitiveContains("download") || last.localizedCaseInsensitiveContains("fetching") {
                        self.statusMessage = "Descargando \(shortLabel)..."
                    }
                }
            }
        }

        do {
            try process.run()
            self.serverProcess = process
            self.serverErrPipe = errPipe
            self.loadedModelID = modelID

            // Allow up to 5 minutes on first run while HuggingFace downloads weights (560MB–2.57GB).
            // Subsequent warm loads finish in ~1–3s.
            for _ in 0..<600 {
                if self.serverProcess !== process {
                    // Stopped or superseded by another engine switch
                    errPipe.fileHandleForReading.readabilityHandler = nil
                    return
                }
                if !process.isRunning {
                    errPipe.fileHandleForReading.readabilityHandler = nil
                    isRunning = false
                    isLoading = false
                    statusMessage = "Error arrancando MLX"
                    return
                }
                switch await healthStatus(expectedPID: process.processIdentifier) {
                case .ready:
                    isRunning = true
                    isLoading = false
                    statusMessage = "\(shortLabel) (MLX)"
                    return
                case .failed(let errMsg):
                    errPipe.fileHandleForReading.readabilityHandler = nil
                    isRunning = false
                    isLoading = false
                    statusMessage = "Error MLX"
                    NSLog("[LocalFlow] cohere-mlx health error: %@", errMsg)
                    return
                case .loading, .unreachable:
                    break
                }
                try? await Task.sleep(nanoseconds: 500_000_000)
            }

            isLoading = false
            isRunning = false
            statusMessage = "Timeout cargando MLX"
        } catch {
            errPipe.fileHandleForReading.readabilityHandler = nil
            isLoading = false
            isRunning = false
            statusMessage = "Error: \(error.localizedDescription)"
        }
    }

    func stop() {
        serverErrPipe?.fileHandleForReading.readabilityHandler = nil
        serverErrPipe = nil
        if let proc = serverProcess, proc.isRunning {
            proc.terminate()
        }
        serverProcess = nil
        loadedModelID = nil
        isRunning = false
        isLoading = false
        statusMessage = "Detenido"
    }

    /// Terminates any orphaned LocalFlow server still listening on `port` from a previous session.
    nonisolated static func cleanupOrphanedServers(onPort port: Int, commandMatch: String) async {
        await Task.detached(priority: .utility) {
            let lsof = Process()
            lsof.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
            lsof.arguments = ["-nP", "-tiTCP:\(port)", "-sTCP:LISTEN"]
            let pipe = Pipe()
            lsof.standardOutput = pipe
            lsof.standardError = FileHandle.nullDevice
            do {
                try lsof.run()
                lsof.waitUntilExit()
            } catch {
                return
            }

            let outData = pipe.fileHandleForReading.readDataToEndOfFile()
            guard let output = String(data: outData, encoding: .utf8) else { return }
            let selfPID = ProcessInfo.processInfo.processIdentifier
            let pids = output
                .components(separatedBy: .whitespacesAndNewlines)
                .compactMap { Int32($0) }
                .filter { $0 > 1 && $0 != selfPID }

            for pid in pids {
                let ps = Process()
                ps.executableURL = URL(fileURLWithPath: "/bin/ps")
                ps.arguments = ["-p", "\(pid)", "-o", "command="]
                let psPipe = Pipe()
                ps.standardOutput = psPipe
                ps.standardError = FileHandle.nullDevice
                do {
                    try ps.run()
                    ps.waitUntilExit()
                } catch {
                    continue
                }
                let cmdData = psPipe.fileHandleForReading.readDataToEndOfFile()
                let cmd = String(data: cmdData, encoding: .utf8) ?? ""
                guard cmd.contains(commandMatch) else { continue }

                NSLog("[LocalFlow] Terminating orphaned %@ process (pid=%d) on port %d", commandMatch, pid, port)
                _ = Darwin.kill(pid, SIGTERM)
                for _ in 0..<20 {
                    if Darwin.kill(pid, 0) != 0 { break }
                    usleep(50_000)
                }
                if Darwin.kill(pid, 0) == 0 {
                    _ = Darwin.kill(pid, SIGKILL)
                    usleep(100_000)
                }
            }
        }.value
    }

    private enum HealthState {
        case ready
        case loading
        case failed(String)
        case unreachable
    }

    private func healthStatus(expectedPID: Int32? = nil) async -> HealthState {
        guard let url = URL(string: "http://127.0.0.1:\(port)/health") else { return .unreachable }
        var req = URLRequest(url: url)
        req.timeoutInterval = 1.5
        req.setValue("close", forHTTPHeaderField: "Connection")
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse else { return .unreachable }
            if let decoded = try? JSONDecoder().decode(CohereHealthResponse.self, from: data) {
                if let expectedPID, decoded.pid != Int(expectedPID) {
                    // Reject responses from any stale/foreign server on the port
                    return .unreachable
                }
                if decoded.ready == true && http.statusCode == 200 {
                    return .ready
                }
                if let err = decoded.error, !err.isEmpty {
                    return .failed(err)
                }
                if decoded.status == "loading" || http.statusCode == 503 {
                    return .loading
                }
            } else if expectedPID != nil {
                return .unreachable
            }
            return http.statusCode == 200 ? .ready : .loading
        } catch {
            return .unreachable
        }
    }

    func transcribeDictation(wavURL: URL, modelID: String) async throws -> String {
        let result = try await transcribeDetailed(wavURL: wavURL, modelID: modelID, wordTimestamps: false)
        return result.text
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func transcribeDetailed(wavURL: URL, modelID: String, wordTimestamps: Bool = true) async throws -> (text: String, segments: [WhisperSegment]) {
        guard AppSettings.shared.isCohereRuntimeInstalled else {
            throw CohereError.runtimeNotInstalled
        }

        await startIfNeeded(modelID: modelID)
        guard isRunning else {
            throw CohereError.serverStartFailed(lastStderrLine.isEmpty ? statusMessage : lastStderrLine)
        }

        let response: WhisperVerboseResponse
        do {
            response = try await sendToServer(wavURL: wavURL, wordTimestamps: wordTimestamps)
        } catch let urlError as URLError where Self.isRetryableConnectionError(urlError) {
            NSLog("[LocalFlow] Cohere connection lost (%d), restarting server and retrying once...", urlError.errorCode)
            stop()
            await startIfNeeded(modelID: modelID)
            guard isRunning else {
                throw CohereError.serverStartFailed(lastStderrLine.isEmpty ? statusMessage : lastStderrLine)
            }
            response = try await sendToServer(wavURL: wavURL, wordTimestamps: wordTimestamps)
        }
        let rawSegments = response.segments ?? []
        var cleanedSegments: [WhisperSegment] = []

        for seg in rawSegments {
            let trimmed = seg.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            if seg.end > seg.start + 0.25 {
                let sliceRMS = WhisperServerManager.computeWAVSliceRMS(url: wavURL, startSec: seg.start, endSec: seg.end)
                if sliceRMS < 0.0025 { continue }
            }
            cleanedSegments.append(WhisperSegment(start: seg.start, end: seg.end, text: trimmed, no_speech_prob: nil))
        }

        let fallback = (response.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanedSegments.isEmpty && !fallback.isEmpty {
            cleanedSegments = [WhisperSegment(start: 0, end: 0, text: fallback, no_speech_prob: nil)]
        }

        let joined = cleanedSegments.map(\.text).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (joined.isEmpty ? fallback : joined, cleanedSegments)
    }

    private static func isRetryableConnectionError(_ error: URLError) -> Bool {
        switch error.code {
        case .networkConnectionLost, .cannotConnectToHost, .cannotFindHost, .notConnectedToInternet:
            return true
        default:
            return false
        }
    }

    private func sendToServer(wavURL: URL, wordTimestamps: Bool) async throws -> WhisperVerboseResponse {
        let url = URL(string: "http://127.0.0.1:\(port)/inference")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 900
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue("close", forHTTPHeaderField: "Connection")

        let settings = AppSettings.shared
        let payload: [String: Any] = [
            "audio_path": wavURL.path,
            "language": settings.language.isEmpty ? "auto" : settings.language,
            "transcript_mode": settings.cohereTranscriptMode.rawValue,
            "word_timestamps": wordTimestamps
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let errText = String(data: data, encoding: .utf8) ?? "HTTP error"
            throw CohereError.transcriptionFailed(errText)
        }

        return try JSONDecoder().decode(WhisperVerboseResponse.self, from: data)
    }

    // MARK: - One-Click Runtime Installer from Settings

    func installRuntime(preloadModelID: String? = nil) {
        guard !isInstallingRuntime else { return }
        isInstallingRuntime = true
        installProgress = "Preparando entorno Python MLX (mlx-audio)..."

        let scriptPath = Self.findInstallScript()

        Task.detached {
            let proc = Process()
            if let scriptPath {
                proc.executableURL = URL(fileURLWithPath: "/bin/bash")
                var args = [scriptPath]
                if let preloadModelID {
                    args.append(preloadModelID)
                }
                proc.arguments = args
            } else {
                // Fallback inline installer if script wasn't bundled
                let modelArg = preloadModelID ?? ""
                let inline = """
                set -euo pipefail
                export PATH="/opt/homebrew/bin:/usr/local/bin:$HOME/.local/bin:$HOME/.cargo/bin:$PATH"
                VENV="$HOME/Library/Application Support/LocalFlow/mlx-venv"
                mkdir -p "$HOME/Library/Application Support/LocalFlow"
                if ! command -v uv >/dev/null 2>&1; then
                  curl -LsSf https://astral.sh/uv/install.sh | env UV_NO_MODIFY_PATH=1 sh
                fi
                [ -x "$VENV/bin/python" ] || uv venv --python 3.11 "$VENV" || uv venv "$VENV"
                uv pip install --python "$VENV/bin/python" --upgrade "mlx-audio @ https://github.com/Blaizzy/mlx-audio/archive/refs/heads/main.zip" soundfile numpy
                if [ -n "\(modelArg)" ]; then
                  "$VENV/bin/python" -c "from mlx_audio.stt import load; load('\(modelArg)')"
                fi
                """
                proc.executableURL = URL(fileURLWithPath: "/bin/bash")
                proc.arguments = ["-lc", inline]
            }

            var env = ProcessInfo.processInfo.environment
            let home = NSHomeDirectory()
            env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:\(home)/.local/bin:\(home)/.cargo/bin:/usr/bin:/bin:" + (env["PATH"] ?? "")
            proc.environment = env

            let outPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = outPipe

            outPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                    return
                }
                guard let text = String(data: data, encoding: .utf8) else { return }
                let lines = text
                    .components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                if let last = lines.last {
                    Task { @MainActor in
                        CohereServerManager.shared.installProgress = last
                    }
                }
            }

            do {
                try proc.run()
                proc.waitUntilExit()
                outPipe.fileHandleForReading.readabilityHandler = nil

                if proc.terminationStatus == 0 {
                    await MainActor.run {
                        CohereServerManager.shared.isInstallingRuntime = false
                        CohereServerManager.shared.installProgress = "¡Entorno MLX listo! Arrancando modelo..."
                        AppSettings.shared.objectWillChange.send()
                    }
                    await TranscriptionManager.shared.startActiveEngine()
                } else {
                    await MainActor.run {
                        CohereServerManager.shared.isInstallingRuntime = false
                        CohereServerManager.shared.installProgress = "Error instalando MLX (código \(proc.terminationStatus)). Revisa conexión o instala uv."
                    }
                }
            } catch {
                outPipe.fileHandleForReading.readabilityHandler = nil
                await MainActor.run {
                    CohereServerManager.shared.isInstallingRuntime = false
                    CohereServerManager.shared.installProgress = "Error: \(error.localizedDescription)"
                }
            }
        }
    }
}
