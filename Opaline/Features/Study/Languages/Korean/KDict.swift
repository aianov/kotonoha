import Foundation
import SQLite3

/// Read only Basic Korean Dictionary of NIKL with Russian, English and Japanese equivalents, built by
/// tools/build_ko_dict.py. A word in text is found by peeling particles and verb endings off it.
final class KDict: @unchecked Sendable {
    static let shared = KDict()

    private var db: OpaquePointer?
    private let lock = NSLock()
    private var formCache: [String: [Int]] = [:]
    private var entryCache: [Int: DictEntry] = [:]
    private var lookupCache: [String: [LookupResult]] = [:]

    private init() {
        guard let url = Bundle.main.url(forResource: "ko", withExtension: "sqlite") else { return }
        let uri = "file:" + url.path + "?immutable=1"
        if sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_FULLMUTEX, nil) != SQLITE_OK {
            db = nil
        }
    }

    // MARK: Storage

    func entries(form: String) -> [DictEntry] {
        lock.lock()
        defer { lock.unlock() }
        let ids: [Int]
        if let hit = formCache[form] {
            ids = hit
        } else {
            var found: [Int] = []
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "SELECT entry FROM form WHERE text = ?", -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_text(stmt, 1, form, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
                while sqlite3_step(stmt) == SQLITE_ROW { found.append(Int(sqlite3_column_int(stmt, 0))) }
            }
            sqlite3_finalize(stmt)
            if formCache.count > 20000 { formCache.removeAll(keepingCapacity: true) }
            formCache[form] = found
            ids = found
        }
        return ids.compactMap(loadEntry)
    }

    /// Caller holds the lock.
    private func loadEntry(_ id: Int) -> DictEntry? {
        if let hit = entryCache[id] { return hit }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "SELECT word, pos, level, origin, pron, ru, en, ja, homonym FROM entry WHERE id = ?", -1, &stmt, nil) == SQLITE_OK else { return nil }
        sqlite3_bind_int(stmt, 1, Int32(id))
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        func col(_ i: Int32) -> String { sqlite3_column_text(stmt, i).map { String(cString: $0) } ?? "" }
        func lines(_ s: String) -> [String] { s.isEmpty ? [] : s.components(separatedBy: "\n") }
        let level = Int(sqlite3_column_int(stmt, 2))
        let ru = lines(col(5)).map { line -> Sense in
            let parts = line.components(separatedBy: "\t")
            return Sense(tags: [], glosses: parts[0], note: parts.count > 1 ? parts[1] : "")
        }
        let entry = DictEntry(
            id: id,
            common: level == 1 || level == 2,
            kanji: [col(0)],
            kana: [],
            pos: [col(1)],
            ru: ru,
            en: lines(col(6)).map { Sense(tags: [], glosses: $0) },
            origin: col(3),
            pronunciation: col(4),
            level: level,
            ja: lines(col(7)),
            homonym: Int(sqlite3_column_int(stmt, 8))
        )
        entryCache[id] = entry
        return entry
    }

    // MARK: Lookup

    private static let nominalPOS: Set<String> = ["명사", "대명사", "수사", "의존 명사", "부사", "관형사", "감탄사"]
    private static let predicatePOS: Set<String> = ["동사", "형용사", "보조 동사", "보조 형용사"]
    private static let functionPOS: Set<String> = ["조사", "어미", "접사"]

    /// Best dictionary entries for a word as written in a sentence, with what was peeled off as the reason.
    func lookup(_ raw: String, limit: Int = 8) -> [LookupResult] {
        let word = String(raw.filter(Hangul.isHangul))
        guard !word.isEmpty else { return [] }
        lock.lock()
        if let hit = lookupCache[word] {
            lock.unlock()
            return Array(hit.prefix(limit))
        }
        lock.unlock()

        let chars = Array(word)
        var scored: [(LookupResult, Int)] = []
        var seen: Set<Int> = []
        for k in stride(from: min(chars.count, 12), through: 1, by: -1) {
            let part = String(chars[0..<k])
            let rest = String(chars[k...])
            let restNominal = KoreanMorph.isParticleChain(rest)
            let restVerbal = KoreanMorph.isEndingChain(rest)
            guard restNominal || restVerbal else { continue }
            if restNominal {
                for e in entries(form: part) where !seen.contains(e.id) {
                    let pos = e.pos.first ?? ""
                    if Self.predicatePOS.contains(pos) { continue }
                    // A bare particle or ending entry only when it is the whole word.
                    if Self.functionPOS.contains(pos), k < chars.count { continue }
                    seen.insert(e.id)
                    var score = k * 4 + Self.levelScore(e.level) + 2
                    if rest.isEmpty { score += word.hasSuffix("요") ? -2 : 1 }
                    // Interjections do not take particles: 그래요 is 그렇다, not 그래.
                    if pos == "감탄사", !rest.isEmpty { score -= 4 }
                    let reasons = rest.isEmpty ? [] : ["частица " + rest]
                    scored.append((LookupResult(entry: e, matched: word, form: e.headword, reasons: reasons), score))
                }
            }
            if restVerbal || restNominal {
                for (stem, changes) in KoreanMorph.predicateStems(chars[0..<k], next: rest.first) {
                    for e in entries(form: stem + "다") where !seen.contains(e.id) {
                        guard Self.predicatePOS.contains(e.pos.first ?? "") else { continue }
                        seen.insert(e.id)
                        var score = k * 4 + Self.levelScore(e.level) - changes * 2
                        if restVerbal { score += 2 }
                        // Polite and plain sentence endings are far more often a verb than a noun.
                        if word.hasSuffix("요") { score += 5 } else if word.hasSuffix("다") || word.hasSuffix("까") { score += 3 }
                        if e.pos.first?.hasPrefix("보조") == true { score -= 3 }
                        let reasons = rest.isEmpty ? [] : ["окончание -" + rest]
                        scored.append((LookupResult(entry: e, matched: word, form: e.headword, reasons: reasons), score))
                    }
                }
            }
        }
        // Grammar words alone, like 은 or 에서, when nothing else fits.
        if scored.isEmpty {
            for e in entries(form: word) where !seen.contains(e.id) {
                seen.insert(e.id)
                scored.append((LookupResult(entry: e, matched: word, form: e.headword, reasons: []), 0))
            }
        }
        let results = scored.sorted { a, b in
            if a.1 != b.1 { return a.1 > b.1 }
            // The dictionary numbers homonyms by how basic the meaning is.
            if a.0.entry.homonym != b.0.entry.homonym { return a.0.entry.homonym < b.0.entry.homonym }
            return a.0.entry.id < b.0.entry.id
        }.map(\.0)
        lock.lock()
        if lookupCache.count > 5000 { lookupCache.removeAll(keepingCapacity: true) }
        lookupCache[word] = results
        lock.unlock()
        return Array(results.prefix(limit))
    }

    private static func levelScore(_ level: Int) -> Int {
        switch level {
        case 1: return 4
        case 2: return 2
        case 3: return 1
        default: return 0
        }
    }
}

/// Korean particles, endings and the spelling changes a verb stem goes through before them.
enum KoreanMorph {
    static let particles: Set<String> = [
        "이", "가", "은", "는", "을", "를", "에", "에서", "에게", "에게서", "한테", "한테서", "께", "께서", "의", "도", "만",
        "로", "으로", "로서", "으로서", "로써", "으로써", "와", "과", "랑", "이랑", "하고", "나", "이나", "나마", "이나마",
        "까지", "부터", "마다", "보다", "처럼", "같이", "만큼", "밖에", "조차", "마저", "야", "아", "이야", "요", "이요",
        "든지", "이든지", "라도", "이라도", "들", "뿐", "대로", "씩", "쯤", "엔", "에선", "에겐", "론", "으론", "인가",
        "이다", "다", "입니다", "입니까", "이에요", "예요", "이었다", "였다", "이었어요", "였어요", "이었어", "였어", "인데",
        "이고", "고", "라고", "이라고", "란", "이란", "인", "이면", "면", "이지", "지", "이죠", "죠", "이네", "네", "이니까",
        "니까", "라서", "이라서", "잖아", "이잖아", "거든", "이거든", "냐", "이냐", "니", "이니", "이세요", "세요", "이라",
        "라", "인가요", "가요", "일", "이었", "였", "이에", "에요", "이야말로", "야말로",
    ]

    static let endings: Set<String> = [
        "다", "요", "어", "아", "여", "어요", "아요", "여요", "에요", "예요", "었", "았", "였", "겠", "시", "으시", "세요",
        "으세요", "셨", "으셨", "셔", "으셔", "십", "으십", "신", "으신", "실", "으실", "습니다", "니다", "습니까", "니까",
        "으니까", "면", "으면", "고", "지", "지만", "죠", "지요", "는데", "은데", "데", "는", "은", "을", "던", "기", "게",
        "거나", "려고", "으려고", "러", "으러", "자", "라", "어라", "아라", "서", "어서", "아서", "도", "어도", "아도", "네",
        "네요", "군", "군요", "는군요", "구나", "는구나", "잖아", "잖아요", "거든", "거든요", "더라", "다가", "도록", "는지",
        "은지", "지도", "냐", "니", "나", "까", "을까", "래", "대", "단다", "답니다", "랍니다", "야", "거예요", "게요",
        "을게", "을게요", "께", "께요", "을래", "래요", "을래요", "는다", "든", "든지", "던데", "는다고", "다고", "냐고",
        "라고", "자고", "라는", "다는", "는다는", "대요", "재요", "며", "으며", "면서", "으면서", "므로", "으므로", "니까요",
        "거라", "만", "고요", "구요", "지마", "지마요", "죠", "음", "기에", "기로", "기도", "고서", "자마자", "ㅂ니다",
        "어야", "아야", "어야지", "아야지", "어서요", "아서요", "든가", "는가", "은가", "나요", "는데요", "은데요", "데요",
        "을까요", "까요", "을게요", "을래", "랍니다", "더니", "었는데", "았는데", "겠네", "겠어요", "였는데", "어도요",
    ]

    /// The text after a noun is particles and copula forms one after another, like 들 + 에게 + 는.
    static func isParticleChain(_ rest: String) -> Bool { segments(rest, particles) }

    /// The text after a verb stem is endings, optionally followed by particles, like 었 + 어요 or 기 + 는.
    static func isEndingChain(_ rest: String) -> Bool { segments(rest, endings.union(particles)) }

    private static func segments(_ s: String, _ set: Set<String>) -> Bool {
        let c = Array(s)
        guard !c.isEmpty else { return true }
        var ok = [Bool](repeating: false, count: c.count + 1)
        ok[0] = true
        for i in 0..<c.count where ok[i] {
            for len in 1...min(5, c.count - i) where set.contains(String(c[i..<(i + len)])) {
                ok[i + len] = true
            }
        }
        return ok[c.count]
    }

    /// Possible dictionary stems (without 다) for the front part of a word, with how many spelling changes
    /// were undone: 가 from 갔, 하 from 했, 마시 from 마셔, 덥 from 더워, 모르 from 몰라, 살 from 사는.
    static func predicateStems(_ part: ArraySlice<Character>, next: Character? = nil) -> [(String, Int)] {
        var out: [(String, Int)] = [(String(part), 0)]
        guard let last = part.last, let s = Hangul.decompose(last) else { return out }
        let head = String(part.dropLast())
        func with(_ l: Int, _ v: Int, _ t: Int) -> String { head + String(Hangul.compose(l, v, t)) }
        func contracted(_ l: Int, _ v: Int, cost: Int) {
            switch v {
            case 9: out.append((with(l, 8, 0), cost))
            case 14: out.append((with(l, 13, 0), cost))
            case 10: out.append((with(l, 11, 0), cost))
            case 6: out.append((with(l, 20, 0), cost))
            case 1:
                if l == 18 { out.append((with(l, 0, 0), cost)) }
                out.append((with(l, 4, 27), cost + 1))
                out.append((with(l, 0, 27), cost + 1))
            case 3: out.append((with(l, 2, 27), cost + 1))
            case 4, 0: out.append((with(l, 18, 0), cost))
            default: break
            }
        }
        // Finals that belong to the ending: ㄴ ㄹ ㅁ ㅂ ㅆ, as in 간, 갈, 감, 갑니다, 갔어요.
        if [4, 8, 16, 17, 20].contains(s.tail) {
            out.append((with(s.lead, s.vowel, 0), 1))
            contracted(s.lead, s.vowel, cost: 2)
            if s.tail == 4 || s.tail == 17 || s.tail == 16 { out.append((with(s.lead, s.vowel, 8), 1)) }
            if s.tail == 4 { out.append((with(s.lead, s.vowel, 27), 1)) }
        }
        if s.tail == 0 {
            contracted(s.lead, s.vowel, cost: 1)
            let following = next.flatMap(Hangul.decompose)
            // ㄹ drops before ㄴ and ㅅ: 사세요 살, 아니까 알.
            if let f = following, f.lead == 2 || f.lead == 9 { out.append((with(s.lead, s.vowel, 8), 1)) }
            // ㅅ drops before a vowel: 나아요 낫, 지어 짓.
            if let f = following, f.lead == 11 { out.append((with(s.lead, s.vowel, 19), 1)) }
        }
        if s.tail == 8 { out.append((with(s.lead, s.vowel, 7), 1)) }
        // ㅂ irregular: 더워 덥, 고마워 고맙, 도와 돕, 더운 덥.
        if s.lead == 11, s.vowel == 14 || s.vowel == 9 || (s.vowel == 13 && [0, 4, 8].contains(s.tail)) || (s.vowel == 14 && s.tail == 20),
           let prev = head.last, let p = Hangul.decompose(prev), p.tail == 0 {
            out.append((String(head.dropLast()) + String(Hangul.compose(p.lead, p.vowel, 17)), 2))
        }
        // 르 irregular: 몰라 모르, 불러 부르, 빨랐 빠르.
        if s.lead == 5, s.vowel == 0 || s.vowel == 4, s.tail == 0 || s.tail == 20,
           let prev = head.last, let p = Hangul.decompose(prev), p.tail == 8 {
            out.append((String(head.dropLast()) + String(Hangul.compose(p.lead, p.vowel, 0)) + "르", 2))
        }
        var seen: Set<String> = []
        return out.filter { seen.insert($0.0).inserted }
    }
}
