import Foundation

enum SummarizerError: LocalizedError {
    case agyNotFound(String)
    case emptyTranscript
    case executionFailed(String)

    var errorDescription: String? {
        switch self {
        case .agyNotFound(let path):
            return "No se encontró el CLI de Antigravity (agy) en \(path). Verifica la ruta en Ajustes."
        case .emptyTranscript:
            return "La transcripción está vacía; no hay texto que resumir."
        case .executionFailed(let msg):
            return "Error ejecutando Antigravity CLI: \(msg)"
        }
    }
}

/// Calls the local Antigravity CLI (`agy --print`) to summarize a meeting transcript
/// using the user's selected model (or agy's configured default model).
/// For long meetings (> 55k chars, e.g. 2–4h), automatically uses hierarchical map-reduce
/// chunking so CLI arguments never exceed macOS ARG_MAX and long discussions stay detailed.
@MainActor
final class AntigravitySummarizer: ObservableObject {
    static let shared = AntigravitySummarizer()

    @Published var summarizingNoteID: UUID?
    @Published var progressMessage: String?
    @Published var lastError: String?

    /// Safe single-call prompt threshold (well below macOS ARG_MAX ~256KB-1MB)
    private let singlePassMaxChars = 55_000
    private let mapChunkTargetChars = 42_000

    private init() {}

    func summarize(note: MeetingNote) async throws -> String {
        let transcript = note.transcriptText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !transcript.isEmpty else {
            throw SummarizerError.emptyTranscript
        }

        let settings = AppSettings.shared
        let agyPath = Self.resolveAgyPath(preferred: settings.agyPath)
        guard let agyPath else {
            throw SummarizerError.agyNotFound(settings.agyPath)
        }

        let model = settings.agyModel.trimmingCharacters(in: .whitespacesAndNewlines)
        let promptHeader = settings.summaryPrompt

        summarizingNoteID = note.id
        progressMessage = nil
        lastError = nil
        defer {
            summarizingNoteID = nil
            progressMessage = nil
        }

        let summary: String
        if transcript.count <= singlePassMaxChars {
            let fullPrompt = """
            \(promptHeader)

            ---
            Metadatos de la reunión:
            - Título: \(note.title)
            - App: \(note.appName)
            - Fecha: \(note.formattedDate)
            - Duración: \(note.formattedDuration)

            Transcripción completa:
            \(transcript)
            """
            summary = try await Self.runAgyCLI(agyPath: agyPath, model: model, prompt: fullPrompt)
        } else {
            // Hierarchical Map-Reduce for long (2h–4h+) meetings: avoids macOS ARG_MAX and improves recall
            let blocks = Self.splitTranscript(transcript, maxChars: mapChunkTargetChars)
            var partialSummaries: [String] = []

            for (idx, block) in blocks.enumerated() {
                progressMessage = "Resumiendo parte \(idx + 1)/\(blocks.count)..."
                let mapPrompt = """
                Eres un asistente experto en actas de reuniones largas.
                A continuación tienes el bloque \(idx + 1) de \(blocks.count) de la reunión "\(note.title)" (\(note.appName), duración total \(note.formattedDuration)).
                Extrae en español, de forma concisa y fiel sin inventar nada:
                - Temas principales tratados en este bloque
                - Decisiones o acuerdos concretos
                - Action items / tareas con responsable y plazo (si se mencionan)
                - Datos, nombres o cifras clave

                Transcripción del bloque \(idx + 1)/\(blocks.count):
                \(block)
                """
                let partial = try await Self.runAgyCLI(agyPath: agyPath, model: model, prompt: mapPrompt)
                partialSummaries.append("### Bloque \(idx + 1)/\(blocks.count)\n\(partial)")
            }

            progressMessage = "Consolidando resumen final..."
            var combined = partialSummaries.joined(separator: "\n\n")
            if combined.count > singlePassMaxChars {
                combined = String(combined.prefix(singlePassMaxChars))
            }

            let reducePrompt = """
            \(promptHeader)

            ---
            Metadatos de la reunión:
            - Título: \(note.title)
            - App: \(note.appName)
            - Fecha: \(note.formattedDate)
            - Duración: \(note.formattedDuration)

            Nota: Esta reunión fue larga (\(blocks.count) bloques). A continuación tienes el resumen fiel de cada bloque cronológico. Consolídalos en un único resumen final coherente sin duplicar puntos:

            \(combined)
            """
            summary = try await Self.runAgyCLI(agyPath: agyPath, model: model, prompt: reducePrompt)
        }

        let modelLabel = model.isEmpty ? "Antigravity" : model
        NoteStore.shared.updateSummary(noteID: note.id, summary: summary, model: modelLabel)
        return summary
    }

    private static func splitTranscript(_ text: String, maxChars: Int) -> [String] {
        let paragraphs = text.components(separatedBy: "\n\n")
        var chunks: [String] = []
        var current = ""

        for para in paragraphs {
            if para.count > maxChars {
                if !current.isEmpty {
                    chunks.append(current)
                    current = ""
                }
                var start = para.startIndex
                while start < para.endIndex {
                    let end = para.index(start, offsetBy: maxChars, limitedBy: para.endIndex) ?? para.endIndex
                    chunks.append(String(para[start..<end]))
                    start = end
                }
                continue
            }

            if !current.isEmpty && (current.count + para.count + 2) > maxChars {
                chunks.append(current)
                current = para
            } else {
                current = current.isEmpty ? para : (current + "\n\n" + para)
            }
        }
        if !current.isEmpty {
            chunks.append(current)
        }
        return chunks
    }

    static func resolveAgyPath(preferred: String) -> String? {
        let candidates = [
            preferred,
            NSHomeDirectory() + "/.local/bin/agy",
            "/opt/homebrew/bin/agy",
            "/usr/local/bin/agy"
        ]
        return candidates.first { !$0.isEmpty && FileManager.default.isExecutableFile(atPath: $0) }
    }

    static func runAgyCLI(
        agyPath: String,
        model: String,
        prompt: String,
        effort: String? = nil
    ) async throws -> String {
        do {
            return try await executeAgyCLI(agyPath: agyPath, model: model, prompt: prompt, effort: effort)
        } catch {
            // If an optional --effort flag is unsupported by an older agy or model, retry cleanly without it
            if effort != nil {
                return try await executeAgyCLI(agyPath: agyPath, model: model, prompt: prompt, effort: nil)
            }
            throw error
        }
    }

    private static func executeAgyCLI(
        agyPath: String,
        model: String,
        prompt: String,
        effort: String?
    ) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: agyPath)

                var args = [
                    "--disable-slash-commands",
                    "--output-format", "text"
                ]
                if !model.isEmpty {
                    args.append(contentsOf: ["--model", model])
                }
                if let effort, !effort.isEmpty {
                    args.append(contentsOf: ["--effort", effort])
                }
                args.append("--print=\(prompt)")

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()

                process.arguments = args
                process.standardInput = FileHandle.nullDevice
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe

                // Ensure GUI app inherits PATH containing Homebrew & ~/.local/bin
                var env = ProcessInfo.processInfo.environment
                let extraPaths = [
                    NSHomeDirectory() + "/.local/bin",
                    "/opt/homebrew/bin",
                    "/usr/local/bin",
                    "/usr/bin",
                    "/bin"
                ].joined(separator: ":")
                env["PATH"] = extraPaths + ":" + (env["PATH"] ?? "")
                process.environment = env

                do {
                    try process.run()

                    let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                    let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()

                    let output = String(data: outData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

                    if process.terminationStatus == 0 && !output.isEmpty {
                        continuation.resume(returning: output)
                    } else {
                        let msg = errText.isEmpty ? "Código de salida \(process.terminationStatus)" : errText
                        continuation.resume(throwing: SummarizerError.executionFailed(msg))
                    }
                } catch {
                    continuation.resume(throwing: SummarizerError.executionFailed(error.localizedDescription))
                }
            }
        }
    }
}
