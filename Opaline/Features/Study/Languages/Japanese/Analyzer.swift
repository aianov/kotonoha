import Foundation

struct RubyPart: Hashable, Codable {
    var text: String
    var ruby: String?
}

struct WordGroup: Hashable, Identifiable {
    var id: Int
    var surface: String
    var reading: String
    var romaji: String
    var parts: [RubyPart]
    /// Contains Japanese letters, so it can be looked up in the dictionary.
    var isWord: Bool
    var isSpace: Bool { surface.allSatisfy(\.isWhitespace) }
}

struct AnalyzedLine: Hashable {
    var text: String
    var groups: [WordGroup]
    /// Study language the line was analyzed as; decides the dictionary and glosses for its words.
    var lang = "ja"
    var romaji: String { groups.map(\.romaji).filter { !$0.isEmpty }.joined(separator: " ") }
    var reading: String { groups.map(\.reading).joined() }
}

/// On-device morphology on top of CFStringTokenizer: word boundaries, readings, furigana and romaji.
final class Analyzer: @unchecked Sendable {
    static let shared = Analyzer()

    private var cache: [String: AnalyzedLine] = [:]
    private let lock = NSLock()

    private struct Token {
        var surface: String
        var reading: String
    }

    private static let particles: Set<String> = [
        "は", "が", "を", "に", "で", "へ", "と", "も", "の", "や", "か", "よ", "ね", "な", "から", "まで", "より",
        "って", "けど", "けれど", "し", "ぞ", "ぜ", "さ", "わ", "ね", "かな", "だけ", "しか", "ほど", "など", "なら",
    ]
    private static let strongAux: Set<String> = [
        "ます", "まし", "ませ", "ましょ", "ましょう", "ません", "たい", "たく", "たかっ", "たけれ", "られ", "られる",
        "れる", "させ", "させる", "せる", "ちゃ", "ちゃっ", "ちゃう", "じゃっ", "じゃう", "てる", "てた", "とく", "とい",
    ]
    private static let weakAux: Set<String> = [
        "た", "て", "で", "だ", "ない", "なかっ", "なく", "なけれ", "ば", "う", "よう", "ん", "たら", "だら", "たり",
        "だり", "ず", "ぬ", "れ", "せ", "さ", "そう", "すぎ",
    ]

    func analyze(_ text: String) -> AnalyzedLine {
        lock.lock()
        if let hit = cache[text] {
            lock.unlock()
            return hit
        }
        lock.unlock()
        let line = build(text)
        lock.lock()
        if cache.count > 4000 { cache.removeAll(keepingCapacity: true) }
        cache[text] = line
        lock.unlock()
        return line
    }

    /// Furigana segments for page text: kanji runs carry a reading, everything else is plain.
    func furigana(_ text: String) -> [RubyPart] {
        var parts: [RubyPart] = []
        for t in refine(tokenize(text)) {
            for p in Self.align(surface: t.surface, reading: t.reading) {
                if p.ruby == nil, let last = parts.last, last.ruby == nil {
                    parts[parts.count - 1].text += p.text
                } else {
                    parts.append(p)
                }
            }
        }
        return parts
    }

    func reading(of text: String) -> String {
        refine(tokenize(text)).map(\.reading).joined()
    }

    /// Fixes readings with JMdict and joins kanji compounds the tokenizer split (日本 + 語).
    private func refine(_ tokens: [Token]) -> [Token] {
        var out: [Token] = []
        var i = 0
        let dict = JDict.shared
        while i < tokens.count {
            let t = tokens[i]
            guard Kana.hasKanji(t.surface) else {
                out.append(t)
                i += 1
                continue
            }
            var merged = false
            var n = min(4, tokens.count - i)
            while n >= 2 {
                let slice = tokens[i..<(i + n)]
                if slice.allSatisfy({ Self.isKanjiOnly($0.surface) }) {
                    let surface = slice.map(\.surface).joined()
                    if let r = dict.readings(forKanjiForm: surface).first {
                        out.append(Token(surface: surface, reading: r))
                        i += n
                        merged = true
                        break
                    }
                }
                n -= 1
            }
            if merged { continue }
            let known = dict.readings(forKanjiForm: t.surface)
            if let best = known.first, !known.contains(t.reading) || !Kana.isAllKana(t.reading) {
                out.append(Token(surface: t.surface, reading: best))
            } else {
                out.append(t)
            }
            i += 1
        }
        return out
    }

    private static func isKanjiOnly(_ s: String) -> Bool {
        !s.isEmpty && s.unicodeScalars.allSatisfy(Kana.isKanji)
    }

    private func build(_ text: String) -> AnalyzedLine {
        let tokens = refine(tokenize(text))
        var groups: [[Token]] = []
        for t in tokens {
            if let lastGroup = groups.last, attaches(t, to: lastGroup) {
                groups[groups.count - 1].append(t)
            } else {
                groups.append([t])
            }
        }
        var result: [WordGroup] = []
        for (i, g) in groups.enumerated() {
            let surface = g.map(\.surface).joined()
            let reading = g.map(\.reading).joined()
            var parts: [RubyPart] = []
            for t in g {
                for p in Self.align(surface: t.surface, reading: t.reading) {
                    if p.ruby == nil, let last = parts.last, last.ruby == nil {
                        parts[parts.count - 1].text += p.text
                    } else {
                        parts.append(p)
                    }
                }
            }
            let isWord = Kana.hasJapanese(surface)
            var romaji: String
            if g.count == 1, Self.particles.contains(surface) {
                switch surface {
                case "は": romaji = "wa"
                case "へ": romaji = "e"
                case "を": romaji = "o"
                default: romaji = Kana.romaji(reading)
                }
            } else if isWord {
                romaji = Kana.romaji(reading)
            } else {
                romaji = Kana.romaji(surface).trimmingCharacters(in: .whitespaces)
            }
            result.append(WordGroup(id: i, surface: surface, reading: reading, romaji: romaji, parts: parts, isWord: isWord))
        }
        return AnalyzedLine(text: text, groups: result)
    }

    private func attaches(_ t: Token, to group: [Token]) -> Bool {
        guard let prev = group.last else { return false }
        let prevText = group.map(\.surface).joined()
        if !Kana.hasJapanese(prev.surface) || !Kana.hasJapanese(t.surface) { return false }
        if group.count == 1, Self.particles.contains(prevText) { return false }
        if Kana.hasKanji(t.surface) { return false }
        let h = Kana.toHiragana(t.surface)
        if prev.surface.hasSuffix("っ") || prev.surface.hasSuffix("ッ") { return true }
        if Self.strongAux.contains(h) { return true }
        if Self.weakAux.contains(h), let last = prev.surface.unicodeScalars.last, Kana.isHiragana(last) {
            if (h == "で" || h == "だ"), !prev.surface.hasSuffix("ん"), !prev.surface.hasSuffix("い") { return false }
            return true
        }
        return false
    }

    private func tokenize(_ text: String) -> [Token] {
        let ns = text as NSString
        let cf = text as CFString
        let length = CFStringGetLength(cf)
        guard length > 0 else { return [] }
        let tokenizer = CFStringTokenizerCreate(nil, cf, CFRange(location: 0, length: length), kCFStringTokenizerUnitWordBoundary, Locale(identifier: "ja") as CFLocale)
        var tokens: [Token] = []
        var cursor = 0
        func plain(_ range: NSRange) {
            guard range.length > 0 else { return }
            let s = ns.substring(with: range)
            tokens.append(Token(surface: s, reading: Kana.toHiragana(s)))
        }
        while !CFStringTokenizerAdvanceToNextToken(tokenizer).isEmpty {
            let r = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            if r.location > cursor { plain(NSRange(location: cursor, length: r.location - cursor)) }
            let surface = ns.substring(with: NSRange(location: r.location, length: r.length))
            var reading = Kana.toHiragana(surface)
            if Kana.hasKanji(surface),
               let latin = CFStringTokenizerCopyCurrentTokenAttribute(tokenizer, kCFStringTokenizerAttributeLatinTranscription) as? String,
               let hira = latin.applyingTransform(.latinToHiragana, reverse: false) {
                let cleaned = hira.replacingOccurrences(of: "~", with: "").replacingOccurrences(of: "'", with: "")
                if Kana.isAllKana(cleaned) { reading = cleaned }
            }
            tokens.append(Token(surface: surface, reading: reading))
            cursor = r.location + r.length
        }
        if cursor < length { plain(NSRange(location: cursor, length: length - cursor)) }
        return tokens
    }

    /// Splits a token into kanji runs with readings and kana runs without them (okurigana alignment).
    static func align(surface: String, reading: String) -> [RubyPart] {
        guard Kana.hasKanji(surface), Kana.isAllKana(reading) else { return [RubyPart(text: surface, ruby: nil)] }
        var runs: [(text: String, kanji: Bool)] = []
        for ch in surface {
            let kanji = ch.unicodeScalars.contains(where: Kana.isKanji)
            if let last = runs.last, last.kanji == kanji {
                runs[runs.count - 1].text.append(ch)
            } else {
                runs.append((String(ch), kanji))
            }
        }
        if runs.count == 1 { return [RubyPart(text: surface, ruby: reading)] }
        var pattern = "^"
        for run in runs {
            pattern += run.kanji ? "(.+?)" : "(" + NSRegularExpression.escapedPattern(for: Kana.toHiragana(run.text)) + ")"
        }
        pattern += "$"
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: reading, range: NSRange(reading.startIndex..., in: reading)),
              m.numberOfRanges == runs.count + 1 else {
            return [RubyPart(text: surface, ruby: reading)]
        }
        var parts: [RubyPart] = []
        for (i, run) in runs.enumerated() {
            if run.kanji, let r = Range(m.range(at: i + 1), in: reading) {
                parts.append(RubyPart(text: run.text, ruby: String(reading[r])))
            } else {
                parts.append(RubyPart(text: run.text, ruby: nil))
            }
        }
        return parts
    }
}
