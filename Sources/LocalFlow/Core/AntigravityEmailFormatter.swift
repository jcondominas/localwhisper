import Foundation
import AppKit

/// Uses the local Antigravity CLI (`agy --print`) to turn a raw voice dictation
/// into a clean, well-structured work email with proper paragraphs, punctuation,
/// connectors, and tone.
@MainActor
final class AntigravityEmailFormatter: ObservableObject {
    static let shared = AntigravityEmailFormatter()

    @Published var formattingEntryID: UUID?
    @Published var isFormattingLiveDictation: Bool = false
    @Published var lastError: String?

    private init() {}

    /// Formats raw dictated speech into a polished email using Antigravity CLI.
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
        let agyPath = AntigravitySummarizer.resolveAgyPath(preferred: settings.agyPath)
        guard let agyPath else {
            throw SummarizerError.agyNotFound(settings.agyPath)
        }

        let preferredEmailModel = settings.emailAgyModel.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackModel = settings.agyModel.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = preferredEmailModel.isEmpty ? fallbackModel : preferredEmailModel

        let resolvedTone = tone ?? settings.emailTone
        let customPrompt = settings.emailPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let promptHeader = customPrompt.isEmpty ? AppSettings.defaultEmailPrompt : customPrompt

        var contextLine = ""
        if let app = targetAppName?.trimmingCharacters(in: .whitespacesAndNewlines), !app.isEmpty, app != "macOS" {
            contextLine = "\nAplicación destino: \(app)"
        }

        let fullPrompt = """
        \(promptHeader)

        Tono requerido:
        \(resolvedTone.promptGuidance)\(contextLine)

        ---
        Dictado de voz original (reescríbelo como correo electrónico siguiendo las instrucciones anteriores y responde únicamente con el correo final):
        \"\"\"
        \(trimmed)
        \"\"\"
        """

        let rawOutput = try await AntigravitySummarizer.runAgyCLI(
            agyPath: agyPath,
            model: model,
            prompt: fullPrompt,
            effort: "low"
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

    /// Strips accidental Markdown code fences or outer quotes if the model wrapped the email.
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
