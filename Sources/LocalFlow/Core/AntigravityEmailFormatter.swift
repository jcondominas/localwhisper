import Foundation
import AppKit

/// Uses the configured AI provider (Antigravity CLI, Claude CLI, Codex CLI, Gemini CLI,
/// or Anthropic/OpenAI/Gemini API) to turn a raw voice dictation into a clean,
/// well-structured work email with proper paragraphs, punctuation, connectors, and tone.
@MainActor
final class AntigravityEmailFormatter: ObservableObject {
    static let shared = AntigravityEmailFormatter()

    @Published var formattingEntryID: UUID?
    @Published var isFormattingLiveDictation: Bool = false
    @Published var lastError: String?

    private init() {}

    /// Formats raw dictated speech into a polished email using the active AI provider.
    func formatEmail(
        rawText: String,
        tone: EmailTone? = nil,
        targetAppName: String? = nil
    ) async throws -> String {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw SummarizerError.emptyTranscript
        }

        let settings = AppSettings.shared
        let resolvedTone = tone ?? settings.emailTone
        let customPrompt = settings.emailPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let promptHeader = customPrompt.isEmpty ? AppSettings.defaultEmailPrompt : customPrompt

        var extraContext = ""
        if let app = targetAppName?.trimmingCharacters(in: .whitespacesAndNewlines), !app.isEmpty, app != "macOS" {
            extraContext += "\nAplicación destino: \(app)"
        }
        let vocabHint = VocabularyStore.shared.whisperPromptHint
        if !vocabHint.isEmpty {
            extraContext += "\nVocabulario / nombres propios de referencia (corrige su ortografía si aparecen parecidos): \(vocabHint)"
        }

        let fullPrompt = """
        \(promptHeader)

        Tono requerido:
        \(resolvedTone.promptGuidance)\(extraContext)

        ---
        Dictado de voz original (reescríbelo como correo electrónico siguiendo las instrucciones anteriores y responde únicamente con el correo final):
        \"\"\"
        \(trimmed)
        \"\"\"
        """

        let rawOutput = try await AIProviderClient.complete(
            prompt: fullPrompt,
            modelOverride: settings.emailAgyModel,
            lowEffort: true
        )

        return Self.cleanModelOutput(rawOutput)
    }

    /// Formats an existing history entry as an email, updates DictationStore,
    /// and copies the resulting email to the clipboard.
    @discardableResult
    func formatHistoryEntry(_ entry: DictationEntry, tone: EmailTone? = nil) async throws -> String {
        let sourceText = entry.rawText ?? entry.text
        formattingEntryID = entry.id
        lastError = nil
        defer { formattingEntryID = nil }

        do {
            let formatted = try await formatEmail(
                rawText: sourceText,
                tone: tone,
                targetAppName: entry.targetAppName
            )
            DictationStore.shared.updateFormattedEmail(id: entry.id, formattedText: formatted)

            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(formatted, forType: .string)

            return formatted
        } catch {
            lastError = error.localizedDescription
            throw error
        }
    }

    /// Strips accidental Markdown code fences if the model wrapped the email.
    private static func cleanModelOutput(_ text: String) -> String {
        var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.hasPrefix("```") {
            let lines = result.components(separatedBy: .newlines)
            if lines.count >= 2 && lines.last?.trimmingCharacters(in: .whitespaces) == "```" {
                result = lines.dropFirst().dropLast().joined(separator: "\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return result
    }
}
