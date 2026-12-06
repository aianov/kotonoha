import Foundation

/// A word starred under a video becomes a card in «Мои карточки» of its language, with the sentence it
/// came from as the example; unstarring removes the card again.
@MainActor
enum MojiBridge {
    static func add(_ w: SavedWord) {
        let lang = w.lang ?? "ja"
        // Cards live in the deck of the language being studied; a word of another language waits in the word list.
        guard lang == MojiStudyScope.languageID, !w.isPhrase else { return }
        var input = MojiOwnWordInput()
        input.written = w.word
        input.reading = lang == "ja" ? (!w.reading.isEmpty && w.reading.unicodeScalars.allSatisfy(Kana.isKana) ? w.reading : "") : w.reading
        input.meaning = w.meaning
        if let context = w.context, !context.isEmpty {
            input.sentence = tokens(context, target: w.word, lang: lang)
            input.translation = w.contextTranslation ?? ""
        }
        guard input.isValid else { return }
        Task { _ = await WordsActionsStore.shared.addOwnWordAction(input) }
    }

    static func remove(_ w: SavedWord) {
        guard (w.lang ?? "ja") == MojiStudyScope.languageID else { return }
        WordsActionsStore.shared.deleteOwnWordsAction(written: w.word)
    }

    /// Japanese examples keep furigana over kanji words; other languages are one plain run of text.
    private static func tokens(_ text: String, target: String, lang: String) -> [MojiWordToken] {
        guard lang == "ja" else { return [MojiWordToken(surface: text, reading: nil)] }
        return JapaneseLanguage().analyze(text).groups.map { g in
            let kanji = g.surface.contains { MojiFurigana.isKanji($0) }
            return MojiWordToken(surface: g.surface, reading: kanji && !g.reading.isEmpty ? g.reading : nil,
                                 isTarget: g.surface.contains(target) || target.contains(g.surface) && g.surface.count > 1)
        }
    }
}
