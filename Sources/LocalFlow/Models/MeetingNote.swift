import Foundation

struct TranscriptSegment: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    let start: TimeInterval
    let end: TimeInterval
    let speaker: String
    let text: String

    var formattedTimestamp: String {
        let totalSeconds = max(0, Int(start))
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }
}

struct MeetingNote: Codable, Identifiable, Equatable {
    let id: UUID
    var title: String
    let appName: String
    let date: Date
    var durationSeconds: TimeInterval
    var segments: [TranscriptSegment]
    var transcriptText: String
    var summary: String?
    var summaryModel: String?
    var summaryDate: Date?
    var markdownPath: String

    var formattedDuration: String {
        let total = max(0, Int(durationSeconds))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%dh %02dm", h, m)
        } else if m > 0 {
            return String(format: "%dm %02ds", m, s)
        }
        return String(format: "%ds", s)
    }

    var formattedDate: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "es_ES")
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    func renderMarkdown() -> String {
        var md = """
        # \(title)

        - **App:** \(appName)
        - **Fecha:** \(formattedDate)
        - **Duración:** \(formattedDuration)

        """

        if let summary = summary, !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let modelLabel = summaryModel.map { " (\($0))" } ?? ""
            md += """
            ---

            ## Resumen\(modelLabel)

            \(summary)

            """
        }

        md += """
        ---

        ## Transcripción

        \(transcriptText)
        """

        return md
    }
}

@MainActor
final class NoteStore: ObservableObject {
    static let shared = NoteStore()

    @Published var notes: [MeetingNote] = []

    private let jsonEncoder: JSONEncoder = {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        return enc
    }()

    private let jsonDecoder: JSONDecoder = {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }()

    private var indexFileURL: URL {
        let dir = URL(fileURLWithPath: AppSettings.shared.notesDirectory, isDirectory: true)
        return dir.appendingPathComponent(".localflow_index.json")
    }

    private init() {
        load()
    }

    func load() {
        guard let data = try? Data(contentsOf: indexFileURL),
              let decoded = try? jsonDecoder.decode([MeetingNote].self, from: data) else {
            self.notes = []
            return
        }
        self.notes = decoded.sorted { $0.date > $1.date }
    }

    private func persistIndex() {
        let dir = URL(fileURLWithPath: AppSettings.shared.notesDirectory, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? jsonEncoder.encode(notes) {
            try? data.write(to: indexFileURL, options: .atomic)
        }
    }

    func addNote(
        appName: String,
        date: Date = Date(),
        duration: TimeInterval,
        segments: [TranscriptSegment],
        rawTranscript: String? = nil
    ) -> MeetingNote {
        let dir = URL(fileURLWithPath: AppSettings.shared.notesDirectory, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let fileFormatter = DateFormatter()
        fileFormatter.dateFormat = "yyyy-MM-dd_HH-mm"
        let safeApp = appName.replacingOccurrences(of: " ", with: "-")
            .replacingOccurrences(of: "/", with: "-")
        let fileName = "\(fileFormatter.string(from: date))_\(safeApp).md"
        let mdURL = dir.appendingPathComponent(fileName)

        let titleFormatter = DateFormatter()
        titleFormatter.locale = Locale(identifier: "es_ES")
        titleFormatter.dateFormat = "d MMM, HH:mm"
        let title = "\(appName) — \(titleFormatter.string(from: date))"

        let transcript = Self.formatTranscript(segments: segments, rawTranscript: rawTranscript)

        let note = MeetingNote(
            id: UUID(),
            title: title,
            appName: appName,
            date: date,
            durationSeconds: duration,
            segments: segments,
            transcriptText: transcript,
            summary: nil,
            summaryModel: nil,
            summaryDate: nil,
            markdownPath: mdURL.path
        )

        notes.insert(note, at: 0)
        writeMarkdown(for: note)
        persistIndex()
        return note
    }

    /// Updates an existing meeting note incrementally as new 5-minute chunks finish transcribing.
    /// Writes the Markdown file and index atomically so progress is preserved on crash.
    @discardableResult
    func updateNoteTranscript(
        noteID: UUID,
        duration: TimeInterval,
        segments: [TranscriptSegment]
    ) -> MeetingNote? {
        guard let idx = notes.firstIndex(where: { $0.id == noteID }) else { return nil }
        notes[idx].durationSeconds = max(notes[idx].durationSeconds, duration)
        notes[idx].segments = segments
        notes[idx].transcriptText = Self.formatTranscript(segments: segments, rawTranscript: nil)
        writeMarkdown(for: notes[idx])
        persistIndex()
        return notes[idx]
    }

    static func formatTranscript(segments: [TranscriptSegment], rawTranscript: String?) -> String {
        if let raw = rawTranscript, !raw.isEmpty {
            return raw
        } else if !segments.isEmpty {
            return segments.map { "**[\($0.formattedTimestamp)] \($0.speaker):** \($0.text)" }
                .joined(separator: "\n\n")
        } else {
            return "_(No se detectó voz en la grabación)_"
        }
    }

    func updateSummary(noteID: UUID, summary: String, model: String) {
        guard let idx = notes.firstIndex(where: { $0.id == noteID }) else { return }
        notes[idx].summary = summary
        notes[idx].summaryModel = model
        notes[idx].summaryDate = Date()
        writeMarkdown(for: notes[idx])
        persistIndex()
    }

    func updateTitle(noteID: UUID, newTitle: String) {
        guard let idx = notes.firstIndex(where: { $0.id == noteID }) else { return }
        notes[idx].title = newTitle
        writeMarkdown(for: notes[idx])
        persistIndex()
    }

    func delete(noteID: UUID) {
        guard let idx = notes.firstIndex(where: { $0.id == noteID }) else { return }
        let path = notes[idx].markdownPath
        try? FileManager.default.removeItem(atPath: path)
        notes.remove(at: idx)
        persistIndex()
    }

    private func writeMarkdown(for note: MeetingNote) {
        let content = note.renderMarkdown()
        try? content.write(toFile: note.markdownPath, atomically: true, encoding: .utf8)
    }
}
