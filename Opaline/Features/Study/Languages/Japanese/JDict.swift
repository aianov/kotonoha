import Foundation
import SQLite3

struct Sense: Hashable {
    var tags: [String]
    var glosses: String
    /// A longer explanation, where the dictionary has one (the Korean one does).
    var note = ""
}

struct DictEntry: Identifiable, Hashable {
    var id: Int
    var common: Bool
    var kanji: [String]
    var kana: [String]
    var pos: Set<String>
    var ru: [Sense]
    var en: [Sense]
    /// Korean dictionary extras: source characters (hanja or a foreign word), pronunciation in Hangul,
    /// vocabulary level (1 beginner, 2 intermediate, 3 advanced) and Japanese equivalents.
    var origin = ""
    var pronunciation = ""
    var level = 0
    var ja: [String] = []
    var homonym = 0

    var headword: String { kanji.first ?? kana.first ?? "" }
    var reading: String { kana.first ?? "" }

    var shortMeaning: String {
        if let s = ru.first(where: { !$0.glosses.isEmpty }) { return s.glosses }
        if let s = en.first(where: { !$0.glosses.isEmpty }) { return s.glosses }
        return ru.first?.note ?? ""
    }
}

struct LookupResult: Identifiable, Hashable {
    var entry: DictEntry
    var matched: String
    var form: String
    var reasons: [String]
    var id: Int { entry.id }
}

struct KanjiInfo: Identifiable, Hashable {
    var ch: String
    var onyomi: String
    var kunyomi: String
    var meaning: String
    var grade: Int?
    var jlpt: Int?
    var strokes: Int?
    var id: String { ch }
}

/// Read only JMdict (Russian and English glosses) plus KANJIDIC2, built by tools/build_dict.py.
final class JDict: @unchecked Sendable {
    static let shared = JDict()

    private var db: OpaquePointer?
    private let lock = NSLock()
    private var entryCache: [Int: DictEntry] = [:]

    private init() {
        guard let url = Bundle.main.url(forResource: "dict", withExtension: "sqlite") else { return }
        let uri = "file:" + url.path + "?immutable=1"
        if sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_FULLMUTEX, nil) != SQLITE_OK {
            db = nil
        }
    }

    /// Longest match from the start of the text, with deinflection, like a pop up dictionary.
    func lookup(_ raw: String, limit: Int = 8) -> [LookupResult] {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        let chars = Array(text)
        var length = min(chars.count, 16)
        while length > 0 {
            let prefix = String(chars[0..<length])
            var found: [LookupResult] = []
            var seen: Set<Int> = []
            var variants = [prefix]
            let hira = Kana.toHiragana(prefix)
            if hira != prefix { variants.append(hira) }
            for variant in variants {
                for cand in Deinflector.candidates(for: variant) {
                    for entry in entries(form: cand.text) where !seen.contains(entry.id) {
                        if cand.type != .any, Deinflector.type(ofPOS: entry.pos).isDisjoint(with: cand.type) { continue }
                        seen.insert(entry.id)
                        found.append(LookupResult(entry: entry, matched: prefix, form: cand.text, reasons: cand.reasons))
                    }
                }
            }
            if !found.isEmpty {
                found.sort { a, b in
                    if a.reasons.count != b.reasons.count { return a.reasons.count < b.reasons.count }
                    if a.entry.common != b.entry.common { return a.entry.common }
                    let ar = !a.entry.ru.isEmpty, br = !b.entry.ru.isEmpty
                    if ar != br { return ar }
                    return a.entry.id < b.entry.id
                }
                return Array(found.prefix(limit))
            }
            length -= 1
        }
        return []
    }

    func entries(form: String) -> [DictEntry] {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { return [] }
        var stmt: OpaquePointer?
        let sql = "SELECT DISTINCT entry FROM form WHERE text = ? LIMIT 12"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, form, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        var ids: [Int] = []
        while sqlite3_step(stmt) == SQLITE_ROW { ids.append(Int(sqlite3_column_int64(stmt, 0))) }
        return ids.compactMap(loadEntry)
    }

    private func loadEntry(_ id: Int) -> DictEntry? {
        if let hit = entryCache[id] { return hit }
        guard let db else { return nil }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT common, kanji, kana, pos, ru, en FROM entry WHERE id = ?", -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, Int64(id))
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        func col(_ i: Int32) -> String { sqlite3_column_text(stmt, i).map { String(cString: $0) } ?? "" }
        func split(_ s: String) -> [String] { s.isEmpty ? [] : s.components(separatedBy: "、") }
        func senses(_ s: String) -> [Sense] {
            s.split(separator: "\n").map { line in
                let pieces = line.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
                let tags = pieces.count > 1 ? pieces[0].split(separator: " ").map(String.init) : []
                return Sense(tags: tags, glosses: String(pieces.last ?? ""))
            }
        }
        let entry = DictEntry(
            id: id, common: sqlite3_column_int(stmt, 0) != 0, kanji: split(col(1)), kana: split(col(2)),
            pos: Set(col(3).split(separator: " ").map(String.init)), ru: senses(col(4)), en: senses(col(5)))
        if entryCache.count > 3000 { entryCache.removeAll() }
        entryCache[id] = entry
        return entry
    }

    private var readingMemo: [String: [String]] = [:]

    /// First readings of the entries that have this exact kanji spelling, most common first.
    func readings(forKanjiForm form: String) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        if let hit = readingMemo[form] { return hit }
        guard let db else { return [] }
        var stmt: OpaquePointer?
        let sql = "SELECT e.kana FROM form f JOIN entry e ON e.id = f.entry WHERE f.text = ? AND f.kana = 0 ORDER BY f.common DESC, e.common DESC, e.id LIMIT 8"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, form, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        var out: [String] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let kana = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? ""
            if let first = kana.components(separatedBy: "、").first, !first.isEmpty {
                let h = Kana.toHiragana(first)
                if !out.contains(h) { out.append(h) }
            }
        }
        if readingMemo.count > 20000 { readingMemo.removeAll() }
        readingMemo[form] = out
        return out
    }

    func kanji(in text: String) -> [KanjiInfo] {
        var seen: Set<String> = []
        var result: [KanjiInfo] = []
        for ch in text where ch.unicodeScalars.contains(where: Kana.isKanji) {
            let s = String(ch)
            guard !seen.contains(s), let info = kanji(s) else { continue }
            seen.insert(s)
            result.append(info)
        }
        return result
    }

    private func kanji(_ ch: String) -> KanjiInfo? {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { return nil }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT onyomi, kunyomi, meaning, grade, jlpt, strokes FROM kanji WHERE ch = ?", -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, ch, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        func col(_ i: Int32) -> String { sqlite3_column_text(stmt, i).map { String(cString: $0) } ?? "" }
        func int(_ i: Int32) -> Int? { sqlite3_column_type(stmt, i) == SQLITE_NULL ? nil : Int(sqlite3_column_int(stmt, i)) }
        return KanjiInfo(ch: ch, onyomi: col(0), kunyomi: col(1), meaning: col(2), grade: int(3), jlpt: int(4), strokes: int(5))
    }

    static let tagNames: [String: String] = [
        "n": "сущ.", "pn": "мест.", "adv": "нареч.", "adj-i": "прил. на い", "adj-na": "прил. на な", "adj-no": "прил. с の",
        "adj-pn": "определит.", "adj-t": "прил. на と", "adj-f": "определит.", "adj-ix": "прил. いい", "prt": "частица",
        "conj": "союз", "int": "межд.", "exp": "выражение", "pref": "префикс", "suf": "суффикс", "ctr": "счётный суффикс",
        "aux-v": "вспом. гл.", "aux-adj": "вспом. прил.", "aux": "вспом.", "num": "числ.", "cop": "связка",
        "v1": "гл. ichidan", "v1-s": "гл. ichidan", "vk": "гл. くる", "vs": "с する", "vs-i": "гл. する", "vs-s": "гл. する",
        "vz": "гл. ずる", "vt": "перех.", "vi": "неперех.", "uk": "обычно каной", "col": "разг.", "sl": "сленг",
        "hon": "почтит.", "hum": "скромн.", "pol": "вежл.", "arch": "арх.", "abbr": "сокр.", "male": "муж. речь",
        "fem": "жен. речь", "vulg": "груб.", "derog": "пренебр.", "fam": "фамильярн.", "joc": "шутл.", "on-mim": "звукоподр.",
        "id": "идиома", "yoji": "ёдзидзюкуго", "proverb": "пословица", "net-sl": "интернет сленг", "rare": "редк.",
        "obs": "устар.", "dated": "устар.", "poet": "поэт.", "chn": "детск.", "form": "офиц.", "ksb": "кансай",
        "adv-to": "нареч. с と", "n-suf": "суффикс", "n-pref": "префикс",
    ]

    static func label(_ tag: String) -> String? {
        if let name = tagNames[tag] { return name }
        if tag.hasPrefix("v5") { return "гл. godan" }
        if tag.hasPrefix("v4") || tag.hasPrefix("v2") { return "гл. стар." }
        return nil
    }
}
