import Foundation

/// Hangul syllables: splitting into letters, building back, and romanization by how a word sounds.
enum Hangul {
    struct Syllable: Hashable {
        /// Indexes into the Unicode tables: 19 initials, 21 vowels, 28 finals with 0 for none.
        var lead: Int
        var vowel: Int
        var tail: Int
    }

    static func isSyllable(_ s: Unicode.Scalar) -> Bool { (0xAC00...0xD7A3).contains(s.value) }

    static func isHangul(_ c: Character) -> Bool { c.unicodeScalars.allSatisfy(isSyllable) }

    static func hasHangul(_ text: String) -> Bool { text.unicodeScalars.contains(where: isSyllable) }

    static func isHanja(_ s: Unicode.Scalar) -> Bool {
        (0x4E00...0x9FFF).contains(s.value) || (0x3400...0x4DBF).contains(s.value) || (0xF900...0xFAFF).contains(s.value)
    }

    static func decompose(_ c: Character) -> Syllable? {
        guard c.unicodeScalars.count == 1, let s = c.unicodeScalars.first, isSyllable(s) else { return nil }
        let index = Int(s.value) - 0xAC00
        return Syllable(lead: index / 588, vowel: (index % 588) / 28, tail: index % 28)
    }

    static func compose(_ lead: Int, _ vowel: Int, _ tail: Int) -> Character {
        Character(Unicode.Scalar(UInt32(0xAC00 + lead * 588 + vowel * 28 + tail))!)
    }

    // MARK: Romanization

    private static let leadRoman = ["g", "kk", "n", "d", "tt", "r", "m", "b", "pp", "s", "ss", "", "j", "jj", "ch", "k", "t", "p", "h"]
    private static let vowelRoman = ["a", "ae", "ya", "yae", "eo", "e", "yeo", "ye", "o", "wa", "wae", "oe", "yo", "u", "wo", "we", "wi", "yu", "eu", "ui", "i"]

    /// How a final consonant sounds before a pause: one of seven.
    private enum Final {
        case none, k, n, t, l, m, p, ng

        var roman: String {
            switch self {
            case .none: return ""
            case .k: return "k"
            case .n: return "n"
            case .t: return "t"
            case .l: return "l"
            case .m: return "m"
            case .p: return "p"
            case .ng: return "ng"
            }
        }

        init(tail: Int) {
            switch tail {
            case 0: self = .none
            case 1, 2, 3, 9, 24: self = .k
            case 4, 5, 6: self = .n
            case 7, 19, 20, 22, 23, 25, 27: self = .t
            case 8, 11, 12, 13, 15: self = .l
            case 10, 16: self = .m
            case 14, 17, 18, 26: self = .p
            case 21: self = .ng
            default: self = .none
            }
        }
    }

    /// Initial that a final becomes when it moves into the next syllable.
    private static func leadFor(tail: Int) -> Int? {
        switch tail {
        case 1: return 0
        case 2: return 1
        case 4: return 2
        case 7: return 3
        case 8: return 5
        case 16: return 6
        case 17: return 7
        case 19: return 9
        case 20: return 10
        case 22: return 12
        case 23: return 14
        case 24: return 15
        case 25: return 16
        case 26: return 17
        default: return nil
        }
    }

    /// Double finals before a vowel: the part that stays and the initial that moves over. A moved ㅅ sounds
    /// tense, but Revised Romanization does not write tensing, so it stays s.
    private static func splitDouble(_ tail: Int) -> (keep: Int, move: Int)? {
        switch tail {
        case 3: return (1, 9)
        case 5: return (4, 12)
        case 6: return (0, 2)
        case 9: return (8, 0)
        case 10: return (8, 6)
        case 11: return (8, 7)
        case 12: return (8, 9)
        case 13: return (8, 16)
        case 14: return (8, 17)
        case 15: return (0, 5)
        case 18: return (17, 9)
        default: return nil
        }
    }

    /// Revised Romanization of what is heard, not of the spelling: 먹는다 is meongneunda, 좋아요 is joayo.
    static func romanize(_ text: String) -> String {
        var out = ""
        var run: [Syllable] = []
        for c in text {
            if let s = decompose(c) {
                run.append(s)
            } else {
                out += romanizeRun(run)
                run = []
                out.append(c)
            }
        }
        out += romanizeRun(run)
        return out
    }

    private static func romanizeRun(_ input: [Syllable]) -> String {
        guard !input.isEmpty else { return "" }
        var s = input
        // Liaison, aspiration and silent ㅎ between syllables.
        for i in 0..<(s.count - 1) {
            let t = s[i].tail
            guard t != 0 else { continue }
            let next = s[i + 1].lead
            if next == 11 {
                if t == 21 { continue }
                if t == 27 {
                    s[i].tail = 0
                    continue
                }
                if let d = splitDouble(t) {
                    s[i].tail = d.keep
                    s[i + 1].lead = d.move
                } else if let lead = leadFor(tail: t) {
                    s[i].tail = 0
                    s[i + 1].lead = lead
                }
                // 같이 sounds 가치, 굳이 sounds 구지.
                if s[i + 1].vowel == 20 {
                    if s[i + 1].lead == 3 { s[i + 1].lead = 12 } else if s[i + 1].lead == 16 { s[i + 1].lead = 14 }
                }
                continue
            }
            if next == 18 {
                switch t {
                case 1, 9:
                    s[i].tail = t == 9 ? 8 : 0
                    s[i + 1].lead = 15
                case 7, 19, 25:
                    s[i].tail = 0
                    s[i + 1].lead = 16
                case 22, 23:
                    s[i].tail = 0
                    s[i + 1].lead = 14
                case 17, 11:
                    s[i].tail = t == 11 ? 8 : 0
                    s[i + 1].lead = 17
                default:
                    break
                }
                continue
            }
            if t == 27 || t == 6 || t == 15 {
                let keep = t == 6 ? 4 : (t == 15 ? 8 : 0)
                switch next {
                case 0: s[i + 1].lead = 15
                case 3: s[i + 1].lead = 16
                case 12: s[i + 1].lead = 14
                case 9: s[i + 1].lead = 10
                default: break
                }
                s[i].tail = (t == 27 && next == 2) ? 4 : keep
            }
        }
        // Finals by sound, then nasal and liquid assimilation.
        var finals = s.map { Final(tail: $0.tail) }
        for i in 0..<(s.count - 1) {
            let next = s[i + 1].lead
            switch (finals[i], next) {
            case (.k, 2), (.k, 6): finals[i] = .ng
            case (.t, 2), (.t, 6): finals[i] = .n
            case (.p, 2), (.p, 6): finals[i] = .m
            case (.n, 5): finals[i] = .l
            case (.l, 2): s[i + 1].lead = 5
            case (.m, 5), (.ng, 5): s[i + 1].lead = 2
            case (.k, 5):
                finals[i] = .ng
                s[i + 1].lead = 2
            case (.p, 5):
                finals[i] = .m
                s[i + 1].lead = 2
            case (.t, 5):
                finals[i] = .n
                s[i + 1].lead = 2
            default: break
            }
        }
        var r = ""
        for (i, x) in s.enumerated() {
            let afterL = i > 0 && finals[i - 1] == .l
            r += (x.lead == 5 && afterL) ? "l" : leadRoman[x.lead]
            r += vowelRoman[x.vowel]
            r += finals[i].roman
        }
        return r
    }
}
