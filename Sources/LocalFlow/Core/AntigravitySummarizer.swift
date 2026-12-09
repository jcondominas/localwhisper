import Foundation

enum SummarizerError: LocalizedError {
    case emptyTranscript
    case executionFailed(String)

    var errorDescription: String? {
        switch self {
        case .emptyTranscript:
            return "La transcripción está vacía; no hay texto que resumir."
        case .executionFailed(let msg):
            return "Error generando resumen: \(msg)"
        }
    }
}

/// Summarizes meeting transcripts using whichever AI provider the user configured
/// in Settings (Antigravity CLI, Claude CLI, Codex CLI, Gemini CLI, Anthropic/OpenAI/Gemini API).
/// For long meetings (> 55k chars, e.g. 2–4h), automatically uses hierarchical map-reduce
/// chunking so CLI arguments and model context stay fast and detailed.
@MainActor
final class AntigravitySummarizer: ObservableObject {
    static let shared = AntigravitySummarizer()

    @Published var summarizingNoteID: UUID?
    @Published var progressMessage: String?
    @Published var lastError: String?

    private let singlePassMaxChars = 55_000
    private let mapChunkTargetChars = 42_000

    private init() {}

    func summarize(note: MeetingNote) async throws -> String {
        let transcript = note.transcriptText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !transcript.isEmpty else {
            throw SummarizerError.emptyTranscript
        }

        let settings = AppSettings.shared
        let provider = settings.aiProvider
        let model = settings.activeAIModel.trimmingCharacters(in: .whitespacesAndNewlines)
        let promptHeader = settings.summaryPrompt
        let vocabHint = VocabularyStore.shared.whisperPromptHint
        let vocabBlock = vocabHint.isEmpty
            ? ""
            : "\nVocabulario / nombres propios de referencia (úsalos si aparecen mal transcritos): \(vocabHint)"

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
            \(promptHeader)\(vocabBlock)

            ---
            Metadatos de la reunión:
            - Título: \(note.title)
            - App: \(note.appName)
            - Fecha: \(note.formattedDate)
            - Duración: \(note.formattedDuration)

            Transcripción completa:
            \(transcript)
            """
            summary = try await AIProviderClient.complete(prompt: fullPrompt, lowEffort: false)
        } else {
            // Hierarchical Map-Reduce for long (2h–4h+) meetings
            let blocks = Self.splitTranscript(transcript, maxChars: mapChunkTargetChars)
            var partialSummaries: [String] = []

            for (idx, block) in blocks.enumerated() {
                progressMessage = "Resumiendo parte \(idx + 1)/\(blocks.count)..."
                let mapPrompt = """
                Eres un asistente experto en actas de reuniones largas.
                A continuación tienes el bloque \(idx + 1) de \(blocks.count) de la reunión "\(note.title)" (\(note.appName), duración total \(note.formattedDuration)).\(vocabBlock)
                Extrae en español, de forma concisa y fiel sin inventar nada:
                - Temas principales tratados en este bloque
                - Decisiones o acuerdos concretos
                - Action items / tareas con responsable y plazo (si se mencionan)
                - Datos, nombres o cifras clave

                Transcripción del bloque \(idx + 1)/\(blocks.count):
                \(block)
                """
                let partial = try await AIProviderClient.complete(prompt: mapPrompt, lowEffort: false)
                partialSummaries.append("### Bloque \(idx + 1)/\(blocks.count)\n\(partial)")
            }

            progressMessage = "Consolidando resumen final..."
            var combined = partialSummaries.joined(separator: "\n\n")
            if combined.count > singlePassMaxChars {
                combined = String(combined.prefix(singlePassMaxChars))
            }

            let reducePrompt = """
            \(promptHeader)\(vocabBlock)

            ---
            Metadatos de la reunión:
            - Título: \(note.title)
            - App: \(note.appName)
            - Fecha: \(note.formattedDate)
            - Duración: \(note.formattedDuration)

            Nota: Esta reunión fue larga (\(blocks.count) bloques). A continuación tienes el resumen fiel de cada bloque cronológico. Consolídalos en un único resumen final coherente sin duplicar puntos:

            \(combined)
            """
            summary = try await AIProviderClient.complete(prompt: reducePrompt, lowEffort: false)
        }

        let modelLabel = model.isEmpty ? provider.shortName : "\(provider.shortName) · \(model)"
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
}
