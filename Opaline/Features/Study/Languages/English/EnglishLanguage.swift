import Foundation

struct EnglishLanguage: StudyLanguage {
    let id = "en"
    let title = "Английский"
    let genitive = "английского"
    let flag = "🇺🇸"
    let region = "US"
    let speechLocale = "en-US"
    let voices: [NeuralTTS.VoiceInfo] = [
        NeuralTTS.VoiceInfo(id: "en-US-AriaNeural", title: "Ария", lang: "en-US"),
        NeuralTTS.VoiceInfo(id: "en-US-GuyNeural", title: "Гай", lang: "en-US"),
        NeuralTTS.VoiceInfo(id: "en-GB-SoniaNeural", title: "Соня, британский", lang: "en-GB"),
        NeuralTTS.VoiceInfo(id: "en-GB-RyanNeural", title: "Райан, британский", lang: "en-GB"),
    ]
    let defaultVoice = "en-US-AriaNeural"
    let rubyTitle = "Транскрипция над словами"
    let rubyChip = "ə"
    let romanTitle = "Чтение русскими буквами"
    let charactersTitle = ""
    let sample = "I'm learning English with YouTube"
    let sampleTranslation = "Я учу английский по YouTube"
    let distinctScript = false

    /// Words every learner knows or that carry grammar only; they get no meaning under them.
    private static let noGloss: Set<String> = [
        "a", "an", "the", "to", "of", "and", "or", "but", "in", "on", "at", "by", "for", "with", "from", "as", "if", "so",
        "i", "you", "he", "she", "it", "we", "they", "me", "him", "her", "us", "them", "my", "your", "his", "its", "our", "their",
        "this", "that", "these", "those", "is", "am", "are", "was", "were", "be", "been", "do", "does", "did", "have", "has", "had",
        "will", "would", "can", "could", "not", "no", "yes", "oh", "uh", "um", "yeah", "ok", "okay", "hey", "hi", "i'm", "it's",
        "don't", "that's", "what", "who", "how", "why", "where", "when", "all", "just", "very", "too", "also", "there", "here",
    ]

    private static let posNames: [String: String] = [
        "noun": "сущ.", "verb": "гл.", "adj": "прил.", "adv": "нареч.", "pron": "мест.", "prep": "предлог", "conj": "союз",
        "intj": "межд.", "num": "числ.", "phrase": "выражение", "article": "артикль", "particle": "частица", "name": "имя",
        "abbrev": "сокращение", "prefix": "приставка", "suffix": "суффикс",
    ]

    func detects(_ text: String) -> Bool {
        var latin = 0, other = 0
        for u in text.unicodeScalars {
            switch u.value {
            case 0x41...0x5A, 0x61...0x7A: latin += 1
            case 0x0400...0x04FF: other += 1
            default: if Translator.isForeignScript(u) { return false }
            }
        }
        return latin >= 2 && other * 2 < latin
    }

    func analyze(_ text: String) -> AnalyzedLine { EnglishAnalyzer.shared.analyze(text) }

    func lookup(_ text: String, limit: Int) -> [LookupResult] {
        EDict.shared.lookup(text, hint: text.contains(" ") ? nil : EnglishAnalyzer.shared.hint(for: text), limit: limit)
    }

    func wantsGloss(_ word: String) -> Bool {
        let w = EDict.normalize(word).lowercased()
        guard w.count > 1, w.contains(where: \.isLetter) else { return false }
        return !Self.noGloss.contains(w)
    }

    /// IPA of the word or of each word of a phrase, in brackets as in Russian dictionaries.
    static func ipa(of text: String) -> String? {
        let parts = EDict.normalize(text).split(separator: " ").compactMap { EDict.shared.ipa(String($0)) }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    func readingAbove(headword: String, entry: DictEntry?, hint: String?) -> String? {
        if let ipa = Self.ipa(of: headword) { return "[\(ipa)]" }
        if let hint, !hint.isEmpty, !hint.hasPrefix("[") { return "[\(hint)]" }
        return hint
    }

    func roman(headword: String, entry: DictEntry?, hint: String?) -> String {
        if let ipa = Self.ipa(of: headword) { return EnglishReading.cyrillic(ipa) }
        guard let hint, !hint.isEmpty else { return "" }
        return EnglishReading.cyrillic(hint.trimmingCharacters(in: CharacterSet(charactersIn: "[]/")))
    }

    func characters(headword: String, entry: DictEntry?) -> [KanjiInfo] { [] }

    func entrySubtitle(_ entry: DictEntry) -> String? {
        var parts: [String] = []
        if let pos = entry.pos.first, let name = Self.posNames[pos] { parts.append(name) }
        if !entry.pronunciation.isEmpty { parts.append(entry.pronunciation) }
        return parts.isEmpty ? nil : parts.joined(separator: "  ")
    }
}
