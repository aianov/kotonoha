import Foundation

enum Kana {
    static func isKanji(_ u: Unicode.Scalar) -> Bool {
        switch u.value {
        case 0x4E00...0x9FFF, 0x3400...0x4DBF, 0xF900...0xFAFF, 0x3005, 0x3006, 0x30F6: return true
        default: return false
        }
    }

    static func isHiragana(_ u: Unicode.Scalar) -> Bool { (0x3041...0x309F).contains(u.value) }
    static func isKatakana(_ u: Unicode.Scalar) -> Bool { (0x30A0...0x30FF).contains(u.value) || (0xFF66...0xFF9F).contains(u.value) }
    static func isKana(_ u: Unicode.Scalar) -> Bool { isHiragana(u) || isKatakana(u) }
    static func isJapanese(_ u: Unicode.Scalar) -> Bool { isKana(u) || isKanji(u) }

    static func hasKanji(_ s: String) -> Bool { s.unicodeScalars.contains(where: isKanji) }
    static func hasJapanese(_ s: String) -> Bool { s.unicodeScalars.contains(where: isJapanese) }
    static func isAllKana(_ s: String) -> Bool { !s.isEmpty && s.unicodeScalars.allSatisfy { isKana($0) || $0 == "ー" } }

    static func toHiragana(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            if (0x30A1...0x30F6).contains(u.value), let h = Unicode.Scalar(u.value - 0x60) {
                out.append(h)
            } else {
                out.append(u)
            }
        }
        return String(out)
    }

    static func toKatakana(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            if (0x3041...0x3096).contains(u.value), let k = Unicode.Scalar(u.value + 0x60) {
                out.append(k)
            } else {
                out.append(u)
            }
        }
        return String(out)
    }

    private static let digraphs: [String: String] = [
        "きゃ": "kya", "きゅ": "kyu", "きょ": "kyo", "しゃ": "sha", "しゅ": "shu", "しょ": "sho",
        "ちゃ": "cha", "ちゅ": "chu", "ちょ": "cho", "にゃ": "nya", "にゅ": "nyu", "にょ": "nyo",
        "ひゃ": "hya", "ひゅ": "hyu", "ひょ": "hyo", "みゃ": "mya", "みゅ": "myu", "みょ": "myo",
        "りゃ": "rya", "りゅ": "ryu", "りょ": "ryo", "ぎゃ": "gya", "ぎゅ": "gyu", "ぎょ": "gyo",
        "じゃ": "ja", "じゅ": "ju", "じょ": "jo", "ぢゃ": "ja", "ぢゅ": "ju", "ぢょ": "jo",
        "びゃ": "bya", "びゅ": "byu", "びょ": "byo", "ぴゃ": "pya", "ぴゅ": "pyu", "ぴょ": "pyo",
        "しぇ": "she", "じぇ": "je", "ちぇ": "che", "てぃ": "ti", "でぃ": "di", "とぅ": "tu", "どぅ": "du",
        "ふぁ": "fa", "ふぃ": "fi", "ふぇ": "fe", "ふぉ": "fo", "うぃ": "wi", "うぇ": "we", "うぉ": "wo",
        "ゔぁ": "va", "ゔぃ": "vi", "ゔぇ": "ve", "ゔぉ": "vo", "つぁ": "tsa", "つぃ": "tsi", "つぇ": "tse",
        "つぉ": "tso", "いぇ": "ye", "くぁ": "kwa", "ぐぁ": "gwa", "てゅ": "tyu", "でゅ": "dyu", "ふゅ": "fyu",
    ]

    private static let monographs: [Character: String] = [
        "あ": "a", "い": "i", "う": "u", "え": "e", "お": "o",
        "か": "ka", "き": "ki", "く": "ku", "け": "ke", "こ": "ko",
        "さ": "sa", "し": "shi", "す": "su", "せ": "se", "そ": "so",
        "た": "ta", "ち": "chi", "つ": "tsu", "て": "te", "と": "to",
        "な": "na", "に": "ni", "ぬ": "nu", "ね": "ne", "の": "no",
        "は": "ha", "ひ": "hi", "ふ": "fu", "へ": "he", "ほ": "ho",
        "ま": "ma", "み": "mi", "む": "mu", "め": "me", "も": "mo",
        "や": "ya", "ゆ": "yu", "よ": "yo",
        "ら": "ra", "り": "ri", "る": "ru", "れ": "re", "ろ": "ro",
        "わ": "wa", "ゐ": "wi", "ゑ": "we", "を": "o", "ん": "n",
        "が": "ga", "ぎ": "gi", "ぐ": "gu", "げ": "ge", "ご": "go",
        "ざ": "za", "じ": "ji", "ず": "zu", "ぜ": "ze", "ぞ": "zo",
        "だ": "da", "ぢ": "ji", "づ": "zu", "で": "de", "ど": "do",
        "ば": "ba", "び": "bi", "ぶ": "bu", "べ": "be", "ぼ": "bo",
        "ぱ": "pa", "ぴ": "pi", "ぷ": "pu", "ぺ": "pe", "ぽ": "po",
        "ぁ": "a", "ぃ": "i", "ぅ": "u", "ぇ": "e", "ぉ": "o",
        "ゃ": "ya", "ゅ": "yu", "ょ": "yo", "ゎ": "wa", "ゔ": "vu", "ゕ": "ka", "ゖ": "ke",
        "、": ",", "。": ".", "！": "!", "？": "?", "「": "\"", "」": "\"", "『": "\"", "』": "\"",
        "（": "(", "）": ")", "・": " ", "〜": "~", "～": "~", "　": " ", "…": "...",
    ]

    /// Hepburn romanization in the typing style (toukyou, raamen) so it matches what a keyboard expects.
    static func romaji(_ text: String) -> String {
        let chars = Array(toHiragana(text))
        var out = ""
        var i = 0
        var geminate = false
        while i < chars.count {
            let c = chars[i]
            if c == "っ" {
                geminate = true
                i += 1
                continue
            }
            var piece: String
            if i + 1 < chars.count, let d = digraphs[String([c, chars[i + 1]])] {
                piece = d
                i += 2
            } else if c == "ー" {
                piece = out.last.map { "aeiou".contains($0) ? String($0) : "" } ?? ""
                i += 1
            } else if let m = monographs[c] {
                piece = m
                i += 1
                if c == "ん", i < chars.count, let next = monographs[chars[i]], let first = next.first, "aeiouy".contains(first) {
                    piece = "n'"
                }
            } else {
                piece = String(c)
                i += 1
            }
            if geminate {
                if piece.hasPrefix("ch") {
                    piece = "t" + piece
                } else if let first = piece.first, first.isLetter, !"aeiou".contains(first) {
                    piece = String(first) + piece
                }
                geminate = false
            }
            out += piece
        }
        return out
    }
}
