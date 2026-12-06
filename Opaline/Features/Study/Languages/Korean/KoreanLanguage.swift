import Foundation

struct KoreanLanguage: StudyLanguage {
    let id = "ko"
    let title = "Корейский"
    let genitive = "корейского"
    let flag = "🇰🇷"
    let region = "KR"
    let speechLocale = "ko-KR"
    let voices: [NeuralTTS.VoiceInfo] = [
        NeuralTTS.VoiceInfo(id: "ko-KR-SunHiNeural", title: "Сонхи", lang: "ko-KR"),
        NeuralTTS.VoiceInfo(id: "ko-KR-InJoonNeural", title: "Инджун", lang: "ko-KR"),
    ]
    let defaultVoice = "ko-KR-SunHiNeural"
    let rubyTitle = "Ханча над словами"
    let rubyChip = "漢"
    let romanTitle = "Романизация под словами"
    let charactersTitle = "Ханча"
    let sample = "한국어를 공부하고 있어요"
    let sampleTranslation = "Я изучаю корейский"

    /// Words too common or too grammatical to deserve a meaning under them.
    private static let noGloss: Set<String> = ["것", "거", "수", "네", "예", "응", "음", "아", "어", "야", "그", "이", "저", "좀"]

    private static let posNames: [String: String] = [
        "명사": "сущ.", "대명사": "мест.", "수사": "числ.", "동사": "гл.", "형용사": "прил.", "부사": "нареч.",
        "관형사": "определит.", "감탄사": "межд.", "조사": "частица", "의존 명사": "служ. сущ.", "보조 동사": "вспом. гл.",
        "보조 형용사": "вспом. прил.", "어미": "окончание", "접사": "аффикс",
    ]

    private static let levelNames = [1: "начальный", 2: "средний", 3: "продвинутый"]

    func detects(_ text: String) -> Bool { Hangul.hasHangul(text) }

    func analyze(_ text: String) -> AnalyzedLine { KoreanAnalyzer.shared.analyze(text) }

    func lookup(_ text: String, limit: Int) -> [LookupResult] { KDict.shared.lookup(text, limit: limit) }

    func wantsGloss(_ word: String) -> Bool {
        let core = String(word.filter(Hangul.isHangul))
        guard !core.isEmpty, !Self.noGloss.contains(core) else { return false }
        return !KoreanMorph.isParticleChain(core)
    }

    /// The hanja a Sino-Korean word is written with, from the start of its origin field.
    static func hanja(of entry: DictEntry) -> String {
        String(entry.origin.unicodeScalars.prefix(while: Hangul.isHanja).map(Character.init))
    }

    func readingAbove(headword: String, entry: DictEntry?, hint: String?) -> String? {
        guard let entry else { return nil }
        let h = Self.hanja(of: entry)
        return h.isEmpty ? nil : h
    }

    func roman(headword: String, entry: DictEntry?, hint: String?) -> String {
        Hangul.romanize(headword)
    }

    func characters(headword: String, entry: DictEntry?) -> [KanjiInfo] {
        guard let entry else { return [] }
        let h = Self.hanja(of: entry)
        return h.isEmpty ? [] : JDict.shared.kanji(in: h)
    }

    func entrySubtitle(_ entry: DictEntry) -> String? {
        var parts: [String] = []
        if let pos = entry.pos.first, let name = Self.posNames[pos] { parts.append(name) }
        let pron = entry.pronunciation.replacingOccurrences(of: "ː", with: "")
        if !pron.isEmpty, pron != entry.headword { parts.append("[\(pron)]") }
        if !entry.origin.isEmpty, entry.origin != entry.headword { parts.append(entry.origin) }
        if let level = Self.levelNames[entry.level] { parts.append(level) }
        return parts.isEmpty ? nil : parts.joined(separator: "  ")
    }
}
