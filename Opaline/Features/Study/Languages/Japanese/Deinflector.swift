import Foundation

/// Rule based deinflection in the spirit of rikaichan and yomichan: walks conjugated forms back to dictionary forms.
enum Deinflector {
    struct WordType: OptionSet, Hashable {
        let rawValue: UInt8
        static let v1 = WordType(rawValue: 1 << 0)
        static let v5 = WordType(rawValue: 1 << 1)
        static let vk = WordType(rawValue: 1 << 2)
        static let vs = WordType(rawValue: 1 << 3)
        static let adjI = WordType(rawValue: 1 << 4)
        static let teIru = WordType(rawValue: 1 << 5)
        static let any: WordType = []
    }

    struct Candidate: Hashable {
        var text: String
        var type: WordType
        var reasons: [String]
    }

    private struct Rule {
        let from: String
        let to: String
        let inType: WordType
        let outType: WordType
        let reason: String
    }

    private static let godanRows: [(i: String, a: String, e: String, o: String, u: String)] = [
        ("い", "わ", "え", "お", "う"), ("き", "か", "け", "こ", "く"), ("ぎ", "が", "げ", "ご", "ぐ"),
        ("し", "さ", "せ", "そ", "す"), ("ち", "た", "て", "と", "つ"), ("に", "な", "ね", "の", "ぬ"),
        ("び", "ば", "べ", "ぼ", "ぶ"), ("み", "ま", "め", "も", "む"), ("り", "ら", "れ", "ろ", "る"),
    ]

    private static let rules: [Rule] = {
        var r: [Rule] = []
        func add(_ from: String, _ to: String, _ inType: WordType, _ outType: WordType, _ reason: String) {
            r.append(Rule(from: from, to: to, inType: inType, outType: outType, reason: reason))
        }
        // Suffixes attached to the masu stem.
        let stemSuffixes: [(String, WordType, String)] = [
            ("ます", .any, "вежл."), ("ました", .any, "вежл. прош."), ("ません", .any, "вежл. отриц."),
            ("ませんでした", .any, "вежл. прош. отриц."), ("ましょう", .any, "вежл. призыв"), ("まして", .any, "вежл. те"),
            ("たい", .adjI, "хочу"), ("ながら", .any, "одновременно"), ("なさい", .any, "приказ"),
            ("そう", .any, "похоже"), ("すぎる", .v1, "слишком"), ("方", .any, "способ"), ("に", .any, "цель"),
            ("", .any, "основа"),
        ]
        for (suffix, inType, reason) in stemSuffixes {
            add(suffix, "る", inType, .v1, reason)
            for row in godanRows { add(row.i + suffix, row.u, inType, .v5, reason) }
            add("し" + suffix, "する", inType, .vs, reason)
            add("き" + suffix, "くる", inType, .vk, reason)
            add("来" + suffix, "来る", inType, .vk, reason)
        }
        // Te form, past, conditional, representative.
        let teForms: [(te: String, de: String, inType: WordType, reason: String)] = [
            ("て", "で", .teIru, "те"), ("た", "だ", .any, "прош."), ("たら", "だら", .any, "если"),
            ("たり", "だり", .any, "то и дело"),
        ]
        for f in teForms {
            let inType = f.inType
            add(f.te, "る", inType, .v1, f.reason)
            add("っ" + f.te, "う", inType, .v5, f.reason)
            add("っ" + f.te, "つ", inType, .v5, f.reason)
            add("っ" + f.te, "る", inType, .v5, f.reason)
            add("い" + f.te, "く", inType, .v5, f.reason)
            add("い" + f.de, "ぐ", inType, .v5, f.reason)
            add("し" + f.te, "す", inType, .v5, f.reason)
            add("ん" + f.de, "ぬ", inType, .v5, f.reason)
            add("ん" + f.de, "ぶ", inType, .v5, f.reason)
            add("ん" + f.de, "む", inType, .v5, f.reason)
            add("行っ" + f.te, "行く", inType, .v5, f.reason)
            add("いっ" + f.te, "いく", inType, .v5, f.reason)
            add("し" + f.te, "する", inType, .vs, f.reason)
            add("き" + f.te, "くる", inType, .vk, f.reason)
            add("来" + f.te, "来る", inType, .vk, f.reason)
            if f.te != "て" { add("かっ" + f.te, "い", .adjI, .adjI, f.reason) }
        }
        // Progressive and completion auxiliaries that hang on the te form.
        for (aux, inType) in [("ている", WordType.v1), ("てる", .v1), ("ています", .any), ("てた", .any), ("てしまう", .v5), ("ておく", .v5), ("とく", .v5), ("ちゃう", .v5), ("てくる", .vk), ("ていく", .v5), ("てあげる", .v1), ("てくれる", .v1), ("てもらう", .v5), ("てみる", .v1)] {
            add(aux, "て", inType, .teIru, "те + вспом.")
        }
        for (aux, inType) in [("でいる", WordType.v1), ("でる", .v1), ("でいます", .any), ("でた", .any), ("でしまう", .v5), ("じゃう", .v5), ("でおく", .v5), ("どく", .v5), ("でみる", .v1)] {
            add(aux, "で", inType, .teIru, "те + вспом.")
        }
        add("ちゃった", "て", .any, .teIru, "завершённость")
        add("じゃった", "で", .any, .teIru, "завершённость")
        // Negative, which conjugates like an i adjective.
        add("ない", "る", .adjI, .v1, "отриц.")
        for row in godanRows { add(row.a + "ない", row.u, .adjI, .v5, "отриц.") }
        add("しない", "する", .adjI, .vs, "отриц.")
        add("こない", "くる", .adjI, .vk, "отриц.")
        add("来ない", "来る", .adjI, .vk, "отриц.")
        add("ず", "る", .any, .v1, "отриц. книжн.")
        for row in godanRows { add(row.a + "ず", row.u, .any, .v5, "отриц. книжн.") }
        add("せず", "する", .any, .vs, "отриц. книжн.")
        add("ん", "る", .any, .v1, "отриц. разг.")
        for row in godanRows { add(row.a + "ん", row.u, .any, .v5, "отриц. разг.") }
        // Potential, passive and causative all conjugate like ichidan verbs.
        add("られる", "る", .v1, .v1, "пассив или потенц.")
        for row in godanRows { add(row.e + "る", row.u, .v1, .v5, "потенц.") }
        for row in godanRows { add(row.a + "れる", row.u, .v1, .v5, "пассив") }
        for row in godanRows { add(row.a + "せる", row.u, .v1, .v5, "побуд.") }
        add("させる", "る", .v1, .v1, "побуд.")
        add("させる", "する", .v1, .vs, "побуд.")
        add("される", "する", .v1, .vs, "пассив")
        add("できる", "する", .v1, .vs, "потенц.")
        add("こられる", "くる", .v1, .vk, "потенц.")
        // Volitional, conditional, imperative.
        add("よう", "る", .any, .v1, "давай")
        for row in godanRows { add(row.o + "う", row.u, .any, .v5, "давай") }
        add("しよう", "する", .any, .vs, "давай")
        add("こよう", "くる", .any, .vk, "давай")
        add("れば", "る", .any, .v1, "если")
        for row in godanRows { add(row.e + "ば", row.u, .any, .v5, "если") }
        add("すれば", "する", .any, .vs, "если")
        add("くれば", "くる", .any, .vk, "если")
        add("ろ", "る", .any, .v1, "приказ")
        for row in godanRows { add(row.e, row.u, .any, .v5, "приказ") }
        add("しろ", "する", .any, .vs, "приказ")
        add("こい", "くる", .any, .vk, "приказ")
        // I adjectives.
        add("かった", "い", .adjI, .adjI, "прош.")
        add("くない", "い", .adjI, .adjI, "отриц.")
        add("くて", "い", .any, .adjI, "те")
        add("く", "い", .any, .adjI, "наречие")
        add("ければ", "い", .any, .adjI, "если")
        add("さ", "い", .any, .adjI, "сущ.")
        add("そう", "い", .any, .adjI, "похоже")
        add("すぎる", "い", .v1, .adjI, "слишком")
        add("かったら", "い", .any, .adjI, "если")
        return r.filter { $0.from != $0.to }
    }()

    static func candidates(for text: String) -> [Candidate] {
        var result: [Candidate] = [Candidate(text: text, type: .any, reasons: [])]
        var seen: Set<String> = [text + "#0"]
        var i = 0
        while i < result.count, result.count < 400 {
            let current = result[i]
            i += 1
            if current.reasons.count >= 5 { continue }
            for rule in rules where current.text.hasSuffix(rule.from) {
                if current.type != .any, current.type.isDisjoint(with: rule.inType) { continue }
                if current.type != .any, rule.inType == .any { continue }
                let stem = current.text.dropLast(rule.from.count)
                guard !stem.isEmpty || !rule.to.isEmpty else { continue }
                let next = String(stem) + rule.to
                guard next.count >= 1, next != current.text else { continue }
                let key = next + "#\(rule.outType.rawValue)"
                guard !seen.contains(key) else { continue }
                seen.insert(key)
                result.append(Candidate(text: next, type: rule.outType, reasons: [rule.reason] + current.reasons))
            }
        }
        return result
    }

    static func type(ofPOS pos: Set<String>) -> WordType {
        var t: WordType = []
        for p in pos {
            if p.hasPrefix("v1") { t.insert(.v1) }
            else if p.hasPrefix("v5") { t.insert(.v5) }
            else if p == "vk" { t.insert(.vk) }
            else if p.hasPrefix("vs") || p == "vz" { t.insert(.vs) }
            else if p == "adj-i" || p == "adj-ix" { t.insert(.adjI) }
        }
        return t
    }
}
