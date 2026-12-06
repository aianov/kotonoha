import Foundation

/// Lines that are only a sound of surprise, agreement or hesitation. A translator sees え alone as 絵 «картина»
/// and はい without context as anything, so these are answered locally with the Russian a person would say.
enum Interjections {
    private static let japanese: [String: String] = [
        "え": "Э?", "えっ": "Что", "えー": "Эээ", "ええ": "Да", "えへ": "Хе", "えと": "Эм", "えっと": "Эм", "ええと": "Эм",
        "あ": "А", "あっ": "Ой", "ああ": "Ах", "あー": "Ааа", "あれ": "А", "あら": "Ой", "あのう": "Эм", "あの": "Эм",
        "お": "О", "おお": "Ого", "おー": "Ооо", "おや": "Ой", "おっ": "О",
        "う": "У", "うん": "Ага", "ううん": "Не", "うーん": "Хмм", "うわ": "Ух", "うわっ": "Ух ты", "うわー": "Ух ты",
        "は": "А", "はい": "Да", "はあ": "Ха", "はっ": "Ха", "はは": "Ха-ха", "ははは": "Ха-ха-ха",
        "へ": "Хе", "へえ": "Ого", "へー": "Ого", "ほう": "Хм", "ほら": "Вот", "ほー": "Ого",
        "ん": "М", "んー": "Ммм", "んっ": "М", "ね": "Да", "ねえ": "Слушай", "な": "Ну", "なに": "Что", "何": "Что",
        "まあ": "Ну", "よし": "Отлично", "よっしゃ": "Есть", "やった": "Ура", "わあ": "Вау", "わー": "Вау", "わ": "Ой",
        "ふーん": "Хм", "ふふ": "Хе-хе", "ふふふ": "Хе-хе-хе", "ひっ": "Ай", "きゃー": "Аааа", "いや": "Нет", "いいえ": "Нет",
        "そう": "Да", "そうか": "Вот как", "そっか": "Вот как", "なるほど": "Понятно", "マジ": "Серьёзно", "まじ": "Серьёзно",
        "すごい": "Круто", "やばい": "Жесть", "ちょっと": "Погоди", "おい": "Эй", "こら": "Эй", "さあ": "Ну",
    ]

    private static let korean: [String: String] = [
        "네": "Да", "예": "Да", "응": "Ага", "어": "А", "아": "А", "아니": "Нет", "아니요": "Нет", "와": "Вау", "우와": "Ух ты",
        "헐": "Ничего себе", "대박": "Круто", "음": "Хм", "흠": "Хм", "에": "Э", "엥": "А", "오": "О", "오오": "Ого",
        "야": "Эй", "자": "Так", "글쎄": "Ну", "그래": "Ладно", "진짜": "Правда", "정말": "Правда", "하하": "Ха-ха",
        "ㅋㅋ": "Ха-ха", "ㅋㅋㅋ": "Ха-ха-ха", "아이고": "Ой-ой", "어머": "Ой", "앗": "Ой", "엇": "Ой",
    ]

    private static let english: [String: String] = [
        "oh": "О", "ooh": "Ооо", "ah": "А", "aah": "Ааа", "eh": "Э", "huh": "А", "hm": "Хм", "hmm": "Хмм", "um": "Эм",
        "uh": "Э", "umm": "Эмм", "uhh": "Эээ", "wow": "Вау", "whoa": "Ого", "yeah": "Ага", "yep": "Ага", "yup": "Ага",
        "nope": "Не", "okay": "Ладно", "ok": "Ладно", "hey": "Эй", "oops": "Упс", "ouch": "Ай", "ugh": "Фу", "yay": "Ура",
        "haha": "Ха-ха", "hahaha": "Ха-ха-ха", "aha": "Ага", "mhm": "Угу", "uh-huh": "Угу", "right": "Точно",
    ]

    /// Russian for a line that is just an interjection, with the line's own ? or ! kept.
    static func russian(for text: String, lang: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 12 else { return nil }
        let marks = CharacterSet(charactersIn: "?？!！.。…、,~〜")
        var core = trimmed.trimmingCharacters(in: marks.union(.whitespaces))
        if lang == "en" { core = core.lowercased() }
        guard !core.isEmpty else { return nil }
        let table: [String: String]
        switch lang {
        case "ko": table = korean
        case "en": table = english
        default: table = japanese
        }
        // A long vowel mark or doubled letters still mean the same sound: えーー is えー.
        let squeezed = squeeze(core)
        guard let base = table[core] ?? table[squeezed] else { return nil }
        let question = trimmed.contains("?") || trimmed.contains("？")
        let exclaim = trimmed.contains("!") || trimmed.contains("！")
        if base.hasSuffix("?") { return exclaim ? String(base.dropLast()) + "!" : base }
        return base + (question ? "?" : exclaim ? "!" : "")
    }

    private static func squeeze(_ s: String) -> String {
        var out = ""
        for ch in s where out.last != ch { out.append(ch) }
        return out
    }
}
