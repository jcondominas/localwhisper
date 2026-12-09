import Foundation

struct DictationEntry: Codable, Identifiable, Equatable {
    let id: UUID
    let date: Date
    var text: String
    let durationSeconds: TimeInterval
    let wordCount: Int
    let targetAppName: String
    var isStarred: Bool
    var isEmailFormatted: Bool?
    var rawText: String?

    var formattedAsEmail: Bool {
        isEmailFormatted ?? false
    }

    var formattedTime: String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }

    var wpm: Int {
        guard durationSeconds > 0.5, wordCount > 0 else { return 0 }
        return min(350, Int(Double(wordCount) / (durationSeconds / 60.0)))
    }
}

struct DailyWordCount: Identifiable {
    let id: Date
    let date: Date
    let label: String
    let words: Int
}

@MainActor
final class DictationStore: ObservableObject {
    static let shared = DictationStore()

    @Published var entries: [DictationEntry] = []

    private let maxEntries = 2000

    private var fileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("LocalFlow", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("dictation_history.json")
    }

    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted]
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    private init() {
        load()
    }

    func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? decoder.decode([DictationEntry].self, from: data) else {
            self.entries = []
            return
        }
        self.entries = decoded.sorted { $0.date > $1.date }
    }

    private func persist() {
        if let data = try? encoder.encode(entries) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    @discardableResult
    func record(
        text: String,
        durationSeconds: TimeInterval,
        targetAppName: String,
        isEmailFormatted: Bool = false,
        rawText: String? = nil
    ) -> DictationEntry {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = trimmed.split { $0.isWhitespace || $0.isNewline }.count
        let entry = DictationEntry(
            id: UUID(),
            date: Date(),
            text: trimmed,
            durationSeconds: max(0.5, durationSeconds),
            wordCount: words,
            targetAppName: targetAppName.isEmpty ? "macOS" : targetAppName,
            isStarred: false,
            isEmailFormatted: isEmailFormatted ? true : nil,
            rawText: isEmailFormatted ? rawText : nil
        )
        entries.insert(entry, at: 0)
        if entries.count > maxEntries {
            entries = Array(entries.prefix(maxEntries))
        }
        persist()
        return entry
    }

    func updateFormattedEmail(id: UUID, formattedText: String) {
        guard let idx = entries.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = formattedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if entries[idx].rawText == nil {
            entries[idx].rawText = entries[idx].text
        }
        entries[idx].text = trimmed
        entries[idx].isEmailFormatted = true
        persist()
    }

    func revertToOriginal(id: UUID) {
        guard let idx = entries.firstIndex(where: { $0.id == id }),
              let original = entries[idx].rawText else { return }
        entries[idx].text = original
        entries[idx].rawText = nil
        entries[idx].isEmailFormatted = nil
        persist()
    }

    func toggleStar(id: UUID) {
        guard let idx = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[idx].isStarred.toggle()
        persist()
    }

    func delete(id: UUID) {
        entries.removeAll { $0.id == id }
        persist()
    }

    func clearAll() {
        entries.removeAll()
        persist()
    }

    // MARK: - Analytics

    var totalWords: Int {
        entries.reduce(0) { $0 + $1.wordCount }
    }

    var wordsToday: Int {
        let cal = Calendar.current
        return entries.filter { cal.isDateInToday($0.date) }.reduce(0) { $0 + $1.wordCount }
    }

    var wordsThisWeek: Int {
        let cutoff = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        return entries.filter { $0.date >= cutoff }.reduce(0) { $0 + $1.wordCount }
    }

    var averageWPM: Int {
        let valid = entries.filter { $0.wordCount >= 3 && $0.durationSeconds >= 1.0 }
        guard !valid.isEmpty else { return 0 }
        let totalW = valid.reduce(0) { $0 + $1.wordCount }
        let totalSec = valid.reduce(0.0) { $0 + $1.durationSeconds }
        guard totalSec > 0 else { return 0 }
        return min(320, Int(Double(totalW) / (totalSec / 60.0)))
    }

    /// Estimated minutes saved vs average typing speed (42 WPM)
    var estimatedMinutesSaved: Int {
        let typingMinutes = Double(totalWords) / 42.0
        let speakingMinutes = entries.reduce(0.0) { $0 + $1.durationSeconds } / 60.0
        return max(0, Int(round(typingMinutes - speakingMinutes)))
    }

    var currentStreakDays: Int {
        let cal = Calendar.current
        let uniqueDays = Set(entries.map { cal.startOfDay(for: $0.date) })
        guard !uniqueDays.isEmpty else { return 0 }

        var streak = 0
        var day = cal.startOfDay(for: Date())
        // Allow streak to continue if user hasn't dictated yet today but did yesterday
        if !uniqueDays.contains(day) {
            guard let yesterday = cal.date(byAdding: .day, value: -1, to: day),
                  uniqueDays.contains(yesterday) else {
                return 0
            }
            day = yesterday
        }

        while uniqueDays.contains(day) {
            streak += 1
            guard let prev = cal.date(byAdding: .day, value: -1, to: day) else { break }
            day = prev
        }
        return streak
    }

    func last14DaysActivity() -> [DailyWordCount] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let labelFmt = DateFormatter()
        labelFmt.locale = Locale(identifier: "es_ES")
        labelFmt.dateFormat = "d/M"

        var grouped: [Date: Int] = [:]
        for entry in entries {
            let d = cal.startOfDay(for: entry.date)
            grouped[d, default: 0] += entry.wordCount
        }

        return (0..<14).reversed().compactMap { offset -> DailyWordCount? in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return DailyWordCount(
                id: day,
                date: day,
                label: labelFmt.string(from: day),
                words: grouped[day] ?? 0
            )
        }
    }

    func topApps(limit: Int = 6) -> [(app: String, words: Int, count: Int)] {
        var map: [String: (words: Int, count: Int)] = [:]
        for entry in entries {
            let prev = map[entry.targetAppName] ?? (0, 0)
            map[entry.targetAppName] = (prev.words + entry.wordCount, prev.count + 1)
        }
        return map.map { (app: $0.key, words: $0.value.words, count: $0.value.count) }
            .sorted { $0.words > $1.words }
            .prefix(limit)
            .map { $0 }
    }
}
