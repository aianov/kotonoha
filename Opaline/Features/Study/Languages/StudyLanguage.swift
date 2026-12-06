import Foundation

/// A language the study layer teaches. Everything that depends on the language sits behind this protocol:
/// adding one is a new conformance in its own folder, its dictionary file and a line in `StudyLanguages.all`.
protocol StudyLanguage: Sendable {
    /// ISO 639-1 code: caption track and YouTube interface language, translation source.
    var id: String { get }
    /// Name in the picker, «Японский».
    var title: String { get }
    /// Genitive for labels like «Темп японского».
    var genitive: String { get }
    var flag: String { get }
    /// YouTube region for content in this language.
    var region: String { get }
    /// Locale of the on device voice.
    var speechLocale: String { get }
    var voices: [NeuralTTS.VoiceInfo] { get }
    var defaultVoice: String { get }
    /// The small reading above words (furigana, hanja): settings title and panel chip.
    var rubyTitle: String { get }
    var rubyChip: String { get }
    /// Latin transcription under words.
    var romanTitle: String { get }
    /// Character cards block on the word page.
    var charactersTitle: String { get }
    var sample: String { get }
    var sampleTranslation: String { get }

    /// True when no other study language shares the script, so the text alone tells the language.
    /// Latin text could be anything, so English is only assumed when it is the language being studied.
    var distinctScript: Bool { get }

    /// True when the text is written in this language's script.
    func detects(_ text: String) -> Bool
    func analyze(_ text: String) -> AnalyzedLine
    /// Dictionary entries for a word as it appears in text, best first.
    func lookup(_ text: String, limit: Int) -> [LookupResult]
    /// Whether a word gets a small meaning under it; particles and endings do not.
    func wantsGloss(_ word: String) -> Bool
    /// Small line above the headword on the word page, when the script needs one.
    func readingAbove(headword: String, entry: DictEntry?, hint: String?) -> String?
    /// Latin transcription of the headword for the word page.
    func roman(headword: String, entry: DictEntry?, hint: String?) -> String
    /// Character cards for the word page.
    func characters(headword: String, entry: DictEntry?) -> [KanjiInfo]
    /// Second line of a dictionary entry card.
    func entrySubtitle(_ entry: DictEntry) -> String?
}

extension StudyLanguage {
    var distinctScript: Bool { true }

    /// Settings key of the chosen neural voice for words in this language.
    var voiceKey: String { id == "ja" ? Settings.jaVoiceName : "voice.\(id)" }
    var selectedVoice: String { UserDefaults.standard.string(forKey: voiceKey) ?? defaultVoice }
}

enum StudyLanguages {
    static let all: [any StudyLanguage] = [JapaneseLanguage(), KoreanLanguage(), EnglishLanguage()]

    static func language(_ id: String?) -> any StudyLanguage {
        all.first { $0.id == id } ?? all[0]
    }

    /// The language picked in settings.
    static var selected: any StudyLanguage {
        language(UserDefaults.standard.string(forKey: Settings.studyLanguage))
    }

    /// The language a text is written in, the selected one first when several scripts match.
    static func detect(_ text: String) -> (any StudyLanguage)? {
        let chosen = selected
        if chosen.detects(text) { return chosen }
        return all.first { $0.distinctScript && $0.detects(text) }
    }

    /// Posted when the language is switched in settings.
    static let changed = Notification.Name("studyLanguageChanged")
}
