import Foundation
import SQLite3

/// English words of the Russian Wiktionary with WikDict translations and CMU pronunciations, built by
/// tools/build_en_dict.py. An inflected word is found through the form table, the lemma the on device
/// tagger gave it in its sentence, contractions and suffix rules.
final class EDict: @unchecked Sendable {
    static let shared = EDict()

    private var db: OpaquePointer?
    private let lock = NSLock()
    private var formCache: [String: [(id: Int, tag: String)]] = [:]
    private var entryCache: [Int: DictEntry] = [:]
    private var rankCache: [Int: Int] = [:]
    private var ipaCache: [String: String] = [:]
    private var lookupCache: [String: [LookupResult]] = [:]

    private init() {
        guard let url = Bundle.main.url(forResource: "en", withExtension: "sqlite") else { return }
        let uri = "file:" + url.path + "?immutable=1"
        if sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_FULLMUTEX, nil) != SQLITE_OK {
            db = nil
        }
    }

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    // MARK: Storage

    /// Entries a lowercase written form belongs to, with the inflection it is ("" for the word itself).
    func forms(_ text: String) -> [(id: Int, tag: String)] {
        lock.lock()
        defer { lock.unlock() }
        return formsLocked(text)
    }

    private func formsLocked(_ text: String) -> [(id: Int, tag: String)] {
        if let hit = formCache[text] { return hit }
        var found: [(id: Int, tag: String)] = []
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT entry, tag FROM form WHERE text = ?", -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, text, -1, Self.transient)
            while sqlite3_step(stmt) == SQLITE_ROW {
                let tag = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
                found.append((Int(sqlite3_column_int(stmt, 0)), tag))
            }
        }
        sqlite3_finalize(stmt)
        if formCache.count > 30000 { formCache.removeAll(keepingCapacity: true) }
        formCache[text] = found
        return found
    }

    func has(_ text: String) -> Bool { !forms(text).isEmpty }

    func entry(_ id: Int) -> DictEntry? {
        lock.lock()
        defer { lock.unlock() }
        return entryLocked(id)
    }

    private func entryLocked(_ id: Int) -> DictEntry? {
        if let hit = entryCache[id] { return hit }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "SELECT word, pos, pron, ru, rank FROM entry WHERE id = ?", -1, &stmt, nil) == SQLITE_OK else { return nil }
        sqlite3_bind_int(stmt, 1, Int32(id))
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        func col(_ i: Int32) -> String { sqlite3_column_text(stmt, i).map { String(cString: $0) } ?? "" }
        let rank = Int(sqlite3_column_int(stmt, 4))
        let ru = col(3).split(separator: "\n", omittingEmptySubsequences: true).map { line -> Sense in
            let parts = line.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
            let note = parts.count > 1 ? String(parts[1]).replacingOccurrences(of: "\u{2028}", with: "\n") : ""
            return Sense(tags: [], glosses: String(parts[0]), note: note)
        }
        let entry = DictEntry(id: id, common: rank >= 1100, kanji: [col(0)], kana: [], pos: [col(1)], ru: ru, en: [],
                              pronunciation: col(2))
        entryCache[id] = entry
        rankCache[id] = rank
        return entry
    }

    /// American pronunciation in IPA, without brackets.
    func ipa(_ word: String) -> String? {
        let key = word.lowercased()
        lock.lock()
        defer { lock.unlock() }
        if let hit = ipaCache[key] { return hit.isEmpty ? nil : hit }
        var value = ""
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT ipa FROM ipa WHERE word = ?", -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, key, -1, Self.transient)
            if sqlite3_step(stmt) == SQLITE_ROW { value = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? "" }
        }
        sqlite3_finalize(stmt)
        if ipaCache.count > 30000 { ipaCache.removeAll(keepingCapacity: true) }
        if value.isEmpty, key.contains("-") {
            lock.unlock()
            let parts = key.split(separator: "-").compactMap { ipa(String($0)) }
            lock.lock()
            value = parts.joined(separator: "-")
        }
        ipaCache[key] = value
        return value.isEmpty ? nil : value
    }

    // MARK: Lookup

    static let tagNames: [String: String] = [
        "3sg": "3 лицо ед. числа", "pl": "мн. число", "past": "прошедшее время", "pp": "причастие прошедшего времени",
        "ing": "форма на ing", "cmp": "сравнительная степень", "sup": "превосходная степень", "adv": "наречие от прилагательного",
        "poss": "притяжательная форма", "form": "форма слова",
    ]

    private struct Candidate {
        var text: String
        var reasons: [String]
        var score: Int
    }

    /// Best dictionary entries for a word or a short phrase as written in a sentence.
    func lookup(_ raw: String, hint: EnglishAnalyzer.Hint?, limit: Int = 8) -> [LookupResult] {
        let text = Self.normalize(raw)
        guard text.contains(where: \.isLetter) else { return [] }
        let lower = text.lowercased()
        let cacheKey = lower + "|" + (hint.map { $0.lemma + "/" + $0.pos } ?? "")
        lock.lock()
        if let hit = lookupCache[cacheKey] {
            lock.unlock()
            return Array(hit.prefix(limit))
        }
        lock.unlock()

        var candidates: [Candidate] = [Candidate(text: lower, reasons: [], score: 100)]
        let words = lower.split(separator: " ").map(String.init)
        if words.count > 1 {
            // Phrases: the first word may be inflected, gave up is give up.
            let rest = words.dropFirst().joined(separator: " ")
            for c in Self.stems(words[0]) { candidates.append(Candidate(text: c.text + " " + rest, reasons: c.reasons, score: 92)) }
            for f in forms(words[0]) where !f.tag.isEmpty {
                if let e = entry(f.id) {
                    candidates.append(Candidate(text: e.headword.lowercased() + " " + rest, reasons: [Self.tagNames[f.tag] ?? ""], score: 95))
                }
            }
        } else {
            if let hint, hint.lemma != lower, !hint.lemma.isEmpty {
                candidates.append(Candidate(text: hint.lemma, reasons: [], score: 90))
            }
            candidates += Self.contractions(lower)
            candidates += Self.stems(lower).map { Candidate(text: $0.text, reasons: $0.reasons, score: 60) }
        }

        var scored: [Int: (LookupResult, Int)] = [:]
        for c in candidates {
            for f in forms(c.text) {
                guard let e = entry(f.id) else { continue }
                var score = c.score
                var reasons = c.reasons
                if !f.tag.isEmpty {
                    score -= 4
                    if let name = Self.tagNames[f.tag], !reasons.contains(name) { reasons.insert(name, at: 0) }
                }
                if c.text != lower, reasons.isEmpty, c.score == 90 {
                    reasons = [Self.tagNames["form"]!]
                }
                lock.lock()
                let rank = rankCache[f.id] ?? 0
                lock.unlock()
                score += min(rank, 2000) / 60
                if let pos = e.pos.first, let hint, !hint.pos.isEmpty {
                    if pos == hint.pos { score += 22 } else if pos == "phrase" && words.count > 1 { score += 10 }
                }
                // A capitalized entry is a name: Ran is not ran.
                if let first = e.headword.first, first.isUppercase, let typed = text.first, typed.isLowercase { score -= 30 }
                let matched = c.text == lower ? e.headword : text
                let result = LookupResult(entry: e, matched: matched, form: e.headword, reasons: reasons.filter { !$0.isEmpty })
                if let old = scored[e.id], old.1 >= score { continue }
                scored[e.id] = (result, score)
            }
        }
        var ranked = scored.values.sorted { a, b in a.1 != b.1 ? a.1 > b.1 : a.0.entry.id < b.0.entry.id }.map(\.0)
        // non-procrastinators: the last part carries the meaning.
        if ranked.isEmpty, words.count == 1, let last = lower.split(separator: "-").last, last.count > 2, last != Substring(lower) {
            ranked = lookup(String(last), hint: nil, limit: limit).map { r in
                var r = r
                r.reasons.append("часть слова \(text)")
                return r
            }
        }
        lock.lock()
        if lookupCache.count > 4000 { lookupCache.removeAll(keepingCapacity: true) }
        lookupCache[cacheKey] = ranked
        lock.unlock()
        return Array(ranked.prefix(limit))
    }

    /// Curly apostrophes made straight, punctuation around the word dropped.
    static func normalize(_ raw: String) -> String {
        let straight = raw.replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "\u{2018}", with: "'")
        let trimmed = straight.trimmingCharacters(in: CharacterSet.letters.union(.decimalDigits).inverted)
        return trimmed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func contractions(_ w: String) -> [Candidate] {
        let special: [String: String] = ["won't": "will", "can't": "can", "shan't": "shall", "ain't": "be", "cannot": "can"]
        if let base = special[w] { return [Candidate(text: base, reasons: ["сокращение от \(base) not"], score: 85)] }
        let tails: [(String, String)] = [("n't", "not"), ("'re", "are"), ("'m", "am"), ("'ll", "will"), ("'ve", "have"), ("'d", "would"), ("'s", "is")]
        for (tail, full) in tails where w.hasSuffix(tail) && w.count > tail.count {
            let base = String(w.dropLast(tail.count))
            let fullLemma = ["are": "be", "am": "be", "is": "be", "not": "not"][full] ?? full
            var out = [Candidate(text: base, reasons: ["сокращение от \(base) \(full)"], score: 84)]
            if tail == "'s" { out[0].reasons = ["\(base) с 's"] }
            out.append(Candidate(text: fullLemma, reasons: ["сокращение от \(base) \(full)"], score: tail == "n't" ? 70 : 80))
            return out
        }
        return []
    }

    /// Dictionary form guesses by suffix: studies is study, stopped is stop, bigger is big.
    static func stems(_ w: String) -> [(text: String, reasons: [String])] {
        var out: [(String, [String])] = []
        func add(_ s: String, _ tag: String) {
            guard s.count >= 2 else { return }
            out.append((s, [tagNames[tag] ?? ""]))
        }
        func undouble(_ s: String) -> String? {
            guard s.count >= 3, let last = s.last, s.dropLast().last == last, !"aeiouwxy".contains(last) else { return nil }
            return String(s.dropLast())
        }
        if w.hasSuffix("'s") { add(String(w.dropLast(2)), "poss") }
        if w.hasSuffix("s'") { add(String(w.dropLast(1)), "poss") }
        if w.hasSuffix("ies") { add(String(w.dropLast(3)) + "y", "3sg") }
        if w.hasSuffix("es") { add(String(w.dropLast(2)), "3sg") }
        if w.hasSuffix("s"), !w.hasSuffix("ss") { add(String(w.dropLast()), "pl") }
        if w.hasSuffix("ves") {
            add(String(w.dropLast(3)) + "f", "pl")
            add(String(w.dropLast(3)) + "fe", "pl")
        }
        if w.hasSuffix("ied") { add(String(w.dropLast(3)) + "y", "past") }
        if w.hasSuffix("ed") {
            let s = String(w.dropLast(2))
            add(s, "past")
            add(s + "e", "past")
            if let u = undouble(s) { add(u, "past") }
        }
        if w.hasSuffix("ing") {
            let s = String(w.dropLast(3))
            add(s, "ing")
            add(s + "e", "ing")
            if let u = undouble(s) { add(u, "ing") }
            if s.hasSuffix("y") { add(String(s.dropLast()) + "ie", "ing") }
        }
        if w.hasSuffix("ier") { add(String(w.dropLast(3)) + "y", "cmp") }
        if w.hasSuffix("iest") { add(String(w.dropLast(4)) + "y", "sup") }
        if w.hasSuffix("er") {
            let s = String(w.dropLast(2))
            add(s, "cmp")
            add(s + "e", "cmp")
            if let u = undouble(s) { add(u, "cmp") }
        }
        if w.hasSuffix("est") {
            let s = String(w.dropLast(3))
            add(s, "sup")
            add(s + "e", "sup")
            if let u = undouble(s) { add(u, "sup") }
        }
        if w.hasSuffix("ily") { add(String(w.dropLast(3)) + "y", "adv") }
        if w.hasSuffix("ally") { add(String(w.dropLast(4)), "adv") }
        if w.hasSuffix("ly") { add(String(w.dropLast(2)), "adv") }
        return out.map { (text: $0.0, reasons: $0.1) }
    }
}
