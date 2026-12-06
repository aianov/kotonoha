import Foundation

/// Splits Korean text into words by spaces, romanizes each by sound and puts hanja over Sino-Korean stems.
final class KoreanAnalyzer: @unchecked Sendable {
    static let shared = KoreanAnalyzer()

    private var cache: [String: AnalyzedLine] = [:]
    private let lock = NSLock()

    func analyze(_ text: String) -> AnalyzedLine {
        lock.lock()
        if let hit = cache[text] {
            lock.unlock()
            return hit
        }
        lock.unlock()
        var groups: [WordGroup] = []
        for token in text.split(whereSeparator: \.isWhitespace).map(String.init) {
            let isWord = Hangul.hasHangul(token)
            groups.append(WordGroup(
                id: groups.count,
                surface: token,
                reading: "",
                romaji: isWord ? Hangul.romanize(token) : token,
                parts: isWord ? rubyParts(token) : [RubyPart(text: token, ruby: nil)],
                isWord: isWord
            ))
        }
        let line = AnalyzedLine(text: text, groups: groups, lang: "ko")
        lock.lock()
        if cache.count > 4000 { cache.removeAll(keepingCapacity: true) }
        cache[text] = line
        lock.unlock()
        return line
    }

    /// Hanja of the dictionary word over the Hangul it stands for: 學校 over 학교 in 학교에서.
    private func rubyParts(_ token: String) -> [RubyPart] {
        let plain = [RubyPart(text: token, ruby: nil)]
        let core = String(token.prefix { Hangul.isHangul($0) })
        guard !core.isEmpty, let entry = KDict.shared.lookup(core, limit: 1).first?.entry else { return plain }
        let hanja = KoreanLanguage.hanja(of: entry)
        guard !hanja.isEmpty, hanja.count <= core.count,
              entry.headword.hasPrefix(String(core.prefix(hanja.count))) else { return plain }
        let head = String(token.prefix(hanja.count))
        let tail = String(token.dropFirst(hanja.count))
        return tail.isEmpty ? [RubyPart(text: head, ruby: hanja)] : [RubyPart(text: head, ruby: hanja), RubyPart(text: tail, ruby: nil)]
    }
}
