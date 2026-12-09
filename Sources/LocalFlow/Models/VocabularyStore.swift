import Foundation

struct DictionaryEntry: Codable, Identifiable, Equatable {
    let id: UUID
    /// Correct spelling to inject into Whisper prompt & output (e.g. "Antigravity", "Supabase")
    var term: String
    /// Optional misheard phrase to replace automatically (e.g. "anti gravity" -> "Antigravity")
    var spokenVariant: String
    var isEnabled: Bool
    let createdAt: Date

    init(id: UUID = UUID(), term: String, spokenVariant: String = "", isEnabled: Bool = true, createdAt: Date = Date()) {
        self.id = id
        self.term = term
        self.spokenVariant = spokenVariant
        self.isEnabled = isEnabled
        self.createdAt = createdAt
    }
}

struct SnippetEntry: Codable, Identifiable, Equatable {
    let id: UUID
    /// Voice trigger phrase (e.g. "mi calendario", "firma correo")
    var trigger: String
    /// Full expanded text pasted when trigger is spoken
    var expansion: String
    var isEnabled: Bool
    let createdAt: Date

    init(id: UUID = UUID(), trigger: String, expansion: String, isEnabled: Bool = true, createdAt: Date = Date()) {
        self.id = id
        self.trigger = trigger
        self.expansion = expansion
        self.isEnabled = isEnabled
        self.createdAt = createdAt
    }
}

private struct VocabularyPayload: Codable {
    var dictionary: [DictionaryEntry]
    var snippets: [SnippetEntry]
}

@MainActor
final class VocabularyStore: ObservableObject {
    static let shared = VocabularyStore()

    @Published var dictionary: [DictionaryEntry] = []
    @Published var snippets: [SnippetEntry] = []

    private var fileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("LocalFlow", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("vocabulary.json")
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
              let payload = try? decoder.decode(VocabularyPayload.self, from: data) else {
            self.dictionary = []
            self.snippets = []
            return
        }
        self.dictionary = payload.dictionary
        self.snippets = payload.snippets
    }

    private func persist() {
        let payload = VocabularyPayload(dictionary: dictionary, snippets: snippets)
        if let data = try? encoder.encode(payload) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    // MARK: - Dictionary CRUD

    func addDictionaryTerm(term: String, spokenVariant: String = "") {
        let cleanTerm = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTerm.isEmpty else { return }
        let cleanVariant = spokenVariant.trimmingCharacters(in: .whitespacesAndNewlines)
        dictionary.insert(DictionaryEntry(term: cleanTerm, spokenVariant: cleanVariant), at: 0)
        persist()
    }

    func toggleDictionary(id: UUID) {
        guard let idx = dictionary.firstIndex(where: { $0.id == id }) else { return }
        dictionary[idx].isEnabled.toggle()
        persist()
    }

    func deleteDictionary(id: UUID) {
        dictionary.removeAll { $0.id == id }
        persist()
    }

    // MARK: - Snippets CRUD

    func addSnippet(trigger: String, expansion: String) {
        let cleanTrigger = trigger.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanExpansion = expansion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTrigger.isEmpty, !cleanExpansion.isEmpty else { return }
        snippets.insert(SnippetEntry(trigger: cleanTrigger, expansion: cleanExpansion), at: 0)
        persist()
    }

    func updateSnippet(id: UUID, trigger: String, expansion: String) {
        guard let idx = snippets.firstIndex(where: { $0.id == id }) else { return }
        snippets[idx].trigger = trigger.trimmingCharacters(in: .whitespacesAndNewlines)
        snippets[idx].expansion = expansion.trimmingCharacters(in: .whitespacesAndNewlines)
        persist()
    }

    func toggleSnippet(id: UUID) {
        guard let idx = snippets.firstIndex(where: { $0.id == id }) else { return }
        snippets[idx].isEnabled.toggle()
        persist()
    }

    func deleteSnippet(id: UUID) {
        snippets.removeAll { $0.id == id }
        persist()
    }

    // MARK: - Live Whisper Prompt Hint & Post-Processing

    /// Builds a short vocabulary hint string passed to Whisper's `prompt` field
    /// so custom product names, acronyms and colleague names are spelled accurately.
    var whisperPromptHint: String {
        let terms = dictionary.filter(\.isEnabled).map(\.term).prefix(40)
        guard !terms.isEmpty else { return "" }
        return terms.joined(separator: ", ")
    }

    /// Applies enabled snippets and dictionary variant replacements to transcribed text.
    func applyPostProcessing(to rawText: String) -> String {
        var result = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.isEmpty else { return result }

        // 1. Exact or inline snippet triggers (longest trigger first)
        let activeSnippets = snippets
            .filter(\.isEnabled)
            .sorted { $0.trigger.count > $1.trigger.count }

        let strippedPunctuation = result
            .trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespacesAndNewlines))
            .lowercased()

        for snippet in activeSnippets {
            let trigLower = snippet.trigger.lowercased()
            if strippedPunctuation == trigLower {
                return snippet.expansion
            }
            let pattern = "\\b" + NSRegularExpression.escapedPattern(for: snippet.trigger) + "\\b"
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(result.startIndex..<result.endIndex, in: result)
                result = regex.stringByReplacingMatches(
                    in: result,
                    options: [],
                    range: range,
                    withTemplate: NSRegularExpression.escapedTemplate(for: snippet.expansion)
                )
            }
        }

        // 2. Dictionary spoken-variant replacements
        let activeDict = dictionary
            .filter { $0.isEnabled && !$0.spokenVariant.isEmpty }
            .sorted { $0.spokenVariant.count > $1.spokenVariant.count }

        for item in activeDict {
            let pattern = "\\b" + NSRegularExpression.escapedPattern(for: item.spokenVariant) + "\\b"
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(result.startIndex..<result.endIndex, in: result)
                result = regex.stringByReplacingMatches(
                    in: result,
                    options: [],
                    range: range,
                    withTemplate: NSRegularExpression.escapedTemplate(for: item.term)
                )
            }
        }

        return result
    }
}
