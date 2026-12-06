import UIKit

/// Collects titles from cells for a moment and translates them in one batch.
@MainActor
final class TitleTranslations {
    static let shared = TitleTranslations()
    private var waiting: [String: [(String?) -> Void]] = [:]
    private var flushTask: Task<Void, Never>?

    var enabled: Bool { UserDefaults.standard.object(forKey: Settings.titleTranslate) as? Bool ?? true }

    func translate(_ title: String, done: @escaping (String?) -> Void) {
        guard enabled, StudyLanguages.detect(title) != nil else { return done(nil) }
        if let hit = Translator.shared.cached(title) { return done(hit) }
        waiting[title, default: []].append(done)
        guard flushTask == nil else { return }
        flushTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            await self?.flush()
        }
    }

    private func flush() async {
        let batch = waiting
        waiting = [:]
        flushTask = nil
        // One request per language, a feed can mix Japanese and Korean titles.
        let byLanguage = Dictionary(grouping: batch.keys) { StudyLanguages.detect($0)?.id ?? "auto" }
        for (source, titles) in byLanguage {
            let result = await Translator.shared.translateBatch(titles, from: source)
            for (title, tr) in zip(titles, result) { batch[title]?.forEach { $0(tr) } }
        }
    }

    /// Original title on the first line, the translation on the second, each cut to one line.
    static func attributed(title: String, translation: String, font: UIFont, color: UIColor) -> NSAttributedString {
        let p = NSMutableParagraphStyle()
        p.lineBreakMode = .byTruncatingTail
        let s = NSMutableAttributedString(string: title + "\n", attributes: [.font: font, .foregroundColor: color, .paragraphStyle: p])
        s.append(NSAttributedString(string: translation, attributes: [
            .font: font.withSize(font.pointSize - 0.5), .foregroundColor: UIColor.systemBlue, .paragraphStyle: p,
        ]))
        return s
    }
}
