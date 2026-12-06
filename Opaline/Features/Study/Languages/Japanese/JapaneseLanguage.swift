import Foundation

struct JapaneseLanguage: StudyLanguage {
    let id = "ja"
    let title = "Японский"
    let genitive = "японского"
    let flag = "🇯🇵"
    let region = "JP"
    let speechLocale = "ja-JP"
    let voices: [NeuralTTS.VoiceInfo] = [
        NeuralTTS.VoiceInfo(id: "ja-JP-NanamiNeural", title: "Нанами", lang: "ja-JP"),
        NeuralTTS.VoiceInfo(id: "ja-JP-KeitaNeural", title: "Кейта", lang: "ja-JP"),
    ]
    let defaultVoice = "ja-JP-NanamiNeural"
    let rubyTitle = "Фуригана над кандзи"
    let rubyChip = "ふ"
    let romanTitle = "Ромадзи под словами"
    let charactersTitle = "Кандзи"
    let sample = "日本語を勉強しています"
    let sampleTranslation = "Я изучаю японский"

    private static let noGloss: Set<String> = [
        "は", "が", "を", "に", "で", "へ", "と", "も", "の", "や", "か", "よ", "ね", "な", "わ", "ぞ", "さ",
        "います", "ます", "です", "でした", "ました", "だ", "だった", "ください", "ない", "いる", "ある", "あります",
        "する", "します", "した", "して", "いた", "って", "ので", "から", "けど", "まで", "より", "こと", "もの",
        "よう", "そう", "ん", "んです", "でしょう", "じゃない", "ている", "てる", "ちゃう", "けれど", "しか", "だけ",
    ]

    func detects(_ text: String) -> Bool { Kana.hasJapanese(text) }

    func analyze(_ text: String) -> AnalyzedLine { Analyzer.shared.analyze(text) }

    func lookup(_ text: String, limit: Int) -> [LookupResult] { JDict.shared.lookup(text, limit: limit) }

    func wantsGloss(_ word: String) -> Bool {
        !(Self.noGloss.contains(word) || (word.count <= 1 && !Kana.hasKanji(word)))
    }

    private func reading(_ headword: String, _ entry: DictEntry?, _ hint: String?) -> String {
        if let r = entry?.reading, !r.isEmpty { return r }
        return hint ?? Analyzer.shared.reading(of: headword)
    }

    func readingAbove(headword: String, entry: DictEntry?, hint: String?) -> String? {
        Kana.hasKanji(headword) ? reading(headword, entry, hint) : nil
    }

    func roman(headword: String, entry: DictEntry?, hint: String?) -> String {
        Kana.romaji(reading(headword, entry, hint))
    }

    func characters(headword: String, entry: DictEntry?) -> [KanjiInfo] { JDict.shared.kanji(in: headword) }

    func entrySubtitle(_ entry: DictEntry) -> String? {
        entry.kanji.isEmpty ? nil : entry.kana.joined(separator: ", ")
    }
}
