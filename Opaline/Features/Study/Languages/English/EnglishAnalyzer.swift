import Foundation
import NaturalLanguage

/// Splits English text into words, joins phrasal verbs and set phrases the dictionary knows (gave up, a lot of),
/// puts the IPA over each word and a Russian letter reading under it. The on device tagger gives each word its
/// lemma and part of speech in context; the dictionary uses them when that word is tapped.
final class EnglishAnalyzer: @unchecked Sendable {
    static let shared = EnglishAnalyzer()

    struct Hint: Hashable {
        var lemma: String
        var pos: String
    }

    private var cache: [String: AnalyzedLine] = [:]
    private var hints: [String: Hint] = [:]
    private let lock = NSLock()

    /// Context lemma and part of speech of a word, from the last line it was seen in.
    func hint(for word: String) -> Hint? {
        let key = EDict.normalize(word).lowercased()
        lock.lock()
        defer { lock.unlock() }
        return hints[key]
    }

    func analyze(_ text: String) -> AnalyzedLine {
        lock.lock()
        if let hit = cache[text] {
            lock.unlock()
            return hit
        }
        lock.unlock()

        let tokens = text.split(whereSeparator: \.isWhitespace).map(String.init)
        let tagged = tag(text, tokens: tokens)
        var groups: [WordGroup] = []
        var i = 0
        while i < tokens.count {
            if let n = phraseLength(tokens, at: i, hints: tagged) {
                let slice = Array(tokens[i..<(i + n)])
                var parts: [RubyPart] = []
                for (k, t) in slice.enumerated() {
                    if k > 0 { parts.append(RubyPart(text: " ", ruby: nil)) }
                    parts += rubyParts(t)
                }
                let ipas = slice.compactMap { EDict.shared.ipa(EDict.normalize($0)) }
                groups.append(WordGroup(id: groups.count, surface: slice.joined(separator: " "), reading: ipas.joined(separator: " "),
                                        romaji: ipas.map(EnglishReading.cyrillic).joined(separator: " "), parts: parts, isWord: true))
                i += n
                continue
            }
            let t = tokens[i]
            let core = EDict.normalize(t)
            let isWord = core.contains(where: \.isLetter)
            let ipa = isWord ? EDict.shared.ipa(core) : nil
            groups.append(WordGroup(id: groups.count, surface: t, reading: ipa ?? "", romaji: ipa.map(EnglishReading.cyrillic) ?? "",
                                    parts: isWord ? rubyParts(t) : [RubyPart(text: t, ruby: nil)], isWord: isWord))
            i += 1
        }
        let line = AnalyzedLine(text: text, groups: groups, lang: "en")
        lock.lock()
        if cache.count > 4000 { cache.removeAll(keepingCapacity: true) }
        cache[text] = line
        if hints.count > 20000 { hints.removeAll(keepingCapacity: true) }
        for (k, h) in tagged { hints[EDict.normalize(tokens[k]).lowercased()] = h }
        lock.unlock()
        return line
    }

    /// The word gets the IPA, punctuation around it stays bare: "(water," has the reading over water only.
    private func rubyParts(_ token: String) -> [RubyPart] {
        let chars = Array(token)
        guard let first = chars.firstIndex(where: { $0.isLetter || $0.isNumber }),
              let last = chars.lastIndex(where: { $0.isLetter || $0.isNumber }) else { return [RubyPart(text: token, ruby: nil)] }
        let lead = String(chars[..<first])
        let core = String(chars[first...last])
        let tail = String(chars[(last + 1)...])
        var out: [RubyPart] = []
        if !lead.isEmpty { out.append(RubyPart(text: lead, ruby: nil)) }
        out.append(RubyPart(text: core, ruby: EDict.shared.ipa(EDict.normalize(core))))
        if !tail.isEmpty { out.append(RubyPart(text: tail, ruby: nil)) }
        return out
    }

    private static let lexical: [NLTag: String] = [
        .noun: "noun", .verb: "verb", .adjective: "adj", .adverb: "adv", .pronoun: "pron", .preposition: "prep",
        .conjunction: "conj", .interjection: "intj", .number: "num", .determiner: "article", .particle: "particle",
    ]

    /// Lemma and part of speech for each token index, read in the context of the whole line.
    private func tag(_ text: String, tokens: [String]) -> [Int: Hint] {
        guard !tokens.isEmpty else { return [:] }
        var starts: [String.Index] = []
        var search = text.startIndex
        for t in tokens {
            guard let r = text.range(of: t, range: search..<text.endIndex) else { break }
            starts.append(r.lowerBound)
            search = r.upperBound
        }
        guard starts.count == tokens.count else { return [:] }
        let tagger = NLTagger(tagSchemes: [.lexicalClass, .lemma])
        tagger.string = text
        tagger.setLanguage(.english, range: text.startIndex..<text.endIndex)
        var out: [Int: Hint] = [:]
        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .lexicalClass,
                             options: [.omitWhitespace, .omitPunctuation, .omitOther]) { tag, range in
            guard let k = starts.lastIndex(where: { $0 <= range.lowerBound }), out[k] == nil else { return true }
            let lemma = tagger.tag(at: range.lowerBound, unit: .word, scheme: .lemma).0?.rawValue.lowercased() ?? ""
            out[k] = Hint(lemma: lemma, pos: tag.flatMap { Self.lexical[$0] } ?? "")
            return true
        }
        return out
    }

    /// Words of a phrase start nothing: «to be» or «of the» are not looked for.
    private static let noPhraseStart: Set<String> = ["to", "the", "and", "or", "of", "is", "it", "i", "you", "he", "she", "we", "they"]

    /// Length of a set phrase starting at a token, three or two words, when the dictionary has it.
    private func phraseLength(_ tokens: [String], at i: Int, hints: [Int: Hint]) -> Int? {
        for n in [3, 2] where i + n <= tokens.count {
            let slice = tokens[i..<(i + n)]
            // Punctuation inside breaks a phrase: "gave, up" is two words.
            if slice.dropLast().contains(where: { $0.last.map { !$0.isLetter } ?? true }) { continue }
            let words = slice.map { EDict.normalize($0).lowercased() }
            guard words.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isLetter || $0 == "'" } }) else { continue }
            guard !Self.noPhraseStart.contains(words[0]) else { continue }
            let rest = words.dropFirst().joined(separator: " ")
            var firsts = [words[0]]
            if let h = hints[i], !h.lemma.isEmpty, h.lemma != words[0] { firsts.append(h.lemma) }
            for f in EDict.shared.forms(words[0]) where !f.tag.isEmpty {
                if let e = EDict.shared.entry(f.id) { firsts.append(e.headword.lowercased()) }
            }
            for first in firsts {
                let phrase = first + " " + rest
                if EDict.shared.forms(phrase).contains(where: { f in
                    EDict.shared.entry(f.id).map { !$0.ru.isEmpty && ["phrase", "verb", "adv", "prep", "conj", "intj", "adj"].contains($0.pos.first ?? "") } ?? false
                }) {
                    return n
                }
            }
        }
        return nil
    }
}

/// Russian letter approximation of an American pronunciation, with the stress shown by an accent.
enum EnglishReading {
    private static let diphthongs: [(String, String)] = [("aɪ", "ай"), ("aʊ", "ау"), ("eɪ", "эй"), ("oʊ", "оу"), ("ɔɪ", "ой")]
    private static let vowels: [Character: String] = [
        "i": "и", "ɪ": "и", "u": "у", "ʊ": "у", "ɑ": "а", "ʌ": "а", "ə": "э", "ɔ": "о", "æ": "э", "ɛ": "э",
        "e": "э", "o": "о", "a": "а", "ɒ": "о",
    ]
    private static let consonants: [Character: String] = [
        "b": "б", "d": "д", "f": "ф", "ɡ": "г", "g": "г", "h": "х", "k": "к", "l": "л", "m": "м", "n": "н", "ŋ": "нг",
        "p": "п", "r": "р", "s": "с", "t": "т", "v": "в", "z": "з", "ʃ": "ш", "ʒ": "ж", "θ": "с", "ð": "з", "w": "у",
    ]
    private static let iotated: [Character: String] = ["u": "ю", "ʊ": "ю", "ɑ": "я", "æ": "я", "ɛ": "е", "e": "е", "ɔ": "йо", "o": "йо", "ə": "е", "ʌ": "я"]

    static func cyrillic(_ ipa: String) -> String {
        let s = Array(ipa)
        var out = ""
        var i = 0
        var stressNext = false
        func vowel(_ text: String) {
            if stressNext, let first = text.first {
                out += String(first) + "\u{0301}" + String(text.dropFirst())
                stressNext = false
            } else {
                out += text
            }
        }
        while i < s.count {
            let c = s[i]
            let next: Character? = i + 1 < s.count ? s[i + 1] : nil
            if c == "ˈ" { stressNext = true; i += 1; continue }
            if c == "ˌ" || c == "." { i += 1; continue }
            if c == " " { out += " "; i += 1; continue }
            if c == "ɝ" || c == "ɚ" {
                // ё carries its own stress, no accent over it.
                out += stressNext ? "ёр" : "эр"
                stressNext = false
                i += 1
                continue
            }
            if let n = next, let d = diphthongs.first(where: { $0.0 == String([c, n]) }) {
                vowel(d.1)
                i += 2
                continue
            }
            if c == "t", next == "ʃ" { out += "ч"; i += 2; continue }
            if c == "d", next == "ʒ" { out += "дж"; i += 2; continue }
            if c == "j" {
                if let n = next, let v = iotated[n] {
                    vowel(v)
                    i += 2
                } else {
                    out += "й"
                    i += 1
                }
                continue
            }
            if let v = vowels[c] {
                vowel(v)
                i += 1
                continue
            }
            if let k = consonants[c] {
                out += k
                i += 1
                continue
            }
            i += 1
        }
        return out
    }
}
