import Foundation

struct SavedWord: Codable, Identifiable, Hashable {
    var id = UUID()
    var word: String
    var reading: String
    var meaning: String
    var context: String?
    var contextTranslation: String?
    var videoID: String?
    var time: Double?
    var added = Date()
    var due = Date()
    var streak = 0
    var isPhrase = false
    /// Study language; nil in words saved before Korean was added, which are all Japanese.
    var lang: String?
}

/// The personal vocabulary list with a light spaced repetition schedule, kept as JSON in Documents.
@MainActor
final class WordStore: ObservableObject {
    static let shared = WordStore()

    @Published private(set) var words: [SavedWord] = []

    private let url: URL = {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("words.json")
    }()

    init() {
        if let data = try? Data(contentsOf: url), let list = try? JSONDecoder().decode([SavedWord].self, from: data) {
            words = list
        }
    }

    var dueCount: Int { words.filter { $0.due <= Date() }.count }

    func contains(_ word: String) -> Bool { words.contains { $0.word == word } }

    func toggle(_ w: SavedWord) {
        if let i = words.firstIndex(where: { $0.word == w.word }) {
            words.remove(at: i)
            MojiBridge.remove(w)
        } else {
            words.insert(w, at: 0)
            MojiBridge.add(w)
        }
        save()
    }

    func remove(_ ids: Set<UUID>) {
        words.removeAll { ids.contains($0.id) }
        save()
    }

    func review(_ id: UUID, knew: Bool) {
        guard let i = words.firstIndex(where: { $0.id == id }) else { return }
        var w = words[i]
        if knew {
            w.streak += 1
            let days = [1.0, 3, 7, 16, 35, 80, 180][min(w.streak - 1, 6)]
            w.due = Date().addingTimeInterval(days * 86400)
        } else {
            w.streak = 0
            w.due = Date().addingTimeInterval(600)
        }
        words[i] = w
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(words) { try? data.write(to: url, options: .atomic) }
    }
}
