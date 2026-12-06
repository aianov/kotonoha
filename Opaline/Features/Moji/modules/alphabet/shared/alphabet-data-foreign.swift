import Foundation

/// Alphabets of the other study languages in the same chart, lesson and practice machinery as kana.
/// Hangul answers in Revised Romanization with the Russian sound as the hint; English letters answer
/// with their Russian letter names; transcription sounds answer with an example word.
extension MojiAlphabetData {
    static let hangul = MojiPageDefinition(
        page: .hangul,
        idPrefix: "ko",
        sections: [
            MojiSectionDefinition(
                key: "consonants",
                title: "Согласные",
                subtitle: "В начале слога звучат мягче, в конце глуше",
                columns: 5,
                cells: [
                    .letter("ㄱ", "g", id: "g", name: "기역", hint: "г/к", say: "기역"),
                    .letter("ㄴ", "n", id: "n", name: "니은", hint: "н", say: "니은"),
                    .letter("ㄷ", "d", id: "d", name: "디귿", hint: "д/т", say: "디귿"),
                    .letter("ㄹ", "r", id: "r", name: "리을", hint: "р/л", say: "리을"),
                    .letter("ㅁ", "m", id: "m", name: "미음", hint: "м", say: "미음"),
                    .letter("ㅂ", "b", id: "b", name: "비읍", hint: "б/п", say: "비읍"),
                    .letter("ㅅ", "s", id: "s", name: "시옷", hint: "с", say: "시옷"),
                    .letter("ㅇ", "ng", id: "ng", name: "이응", hint: "немая/нг", say: "이응"),
                    .letter("ㅈ", "j", id: "j", name: "지읒", hint: "дж", say: "지읒"),
                    .letter("ㅎ", "h", id: "h", name: "히읗", hint: "х", say: "히읗")
                ]
            ),
            MojiSectionDefinition(
                key: "aspirated",
                title: "С придыханием и напряжённые",
                subtitle: "Придыхание как выдох после звука, напряжённые без выдоха и твёрже",
                columns: 5,
                cells: [
                    .letter("ㅋ", "k", id: "k", name: "키읔", hint: "к с выдохом", say: "키읔"),
                    .letter("ㅌ", "t", id: "t", name: "티읕", hint: "т с выдохом", say: "티읕"),
                    .letter("ㅍ", "p", id: "p", name: "피읖", hint: "п с выдохом", say: "피읖"),
                    .letter("ㅊ", "ch", id: "ch", name: "치읓", hint: "ч с выдохом", say: "치읓"),
                    .gap,
                    .letter("ㄲ", "kk", id: "kk", name: "쌍기역", hint: "твёрдое к", say: "쌍기역"),
                    .letter("ㄸ", "tt", id: "tt", name: "쌍디귿", hint: "твёрдое т", say: "쌍디귿"),
                    .letter("ㅃ", "pp", id: "pp", name: "쌍비읍", hint: "твёрдое п", say: "쌍비읍"),
                    .letter("ㅆ", "ss", id: "ss", name: "쌍시옷", hint: "твёрдое с", say: "쌍시옷"),
                    .letter("ㅉ", "jj", id: "jj", name: "쌍지읒", hint: "твёрдое ч", say: "쌍지읒")
                ]
            ),
            MojiSectionDefinition(
                key: "vowels",
                title: "Гласные",
                subtitle: "Чёрточка в сторону даёт й перед звуком",
                columns: 5,
                cells: [
                    .letter("ㅏ", "a", id: "a", name: "아", hint: "а", say: "아"),
                    .letter("ㅑ", "ya", id: "ya", name: "야", hint: "я", say: "야"),
                    .letter("ㅓ", "eo", id: "eo", name: "어", hint: "открытое о", say: "어"),
                    .letter("ㅕ", "yeo", id: "yeo", name: "여", hint: "открытое йо", say: "여"),
                    .letter("ㅗ", "o", id: "o", name: "오", hint: "о", say: "오"),
                    .letter("ㅛ", "yo", id: "yo", name: "요", hint: "йо", say: "요"),
                    .letter("ㅜ", "u", id: "u", name: "우", hint: "у", say: "우"),
                    .letter("ㅠ", "yu", id: "yu", name: "유", hint: "ю", say: "유"),
                    .letter("ㅡ", "eu", id: "eu", name: "으", hint: "ы", say: "으"),
                    .letter("ㅣ", "i", id: "i", name: "이", hint: "и", say: "이")
                ]
            ),
            MojiSectionDefinition(
                key: "diphthongs",
                title: "Сложные гласные",
                subtitle: "Склеены из двух простых",
                columns: 4,
                cells: [
                    .letter("ㅐ", "ae", id: "ae", name: "애", hint: "э", say: "애"),
                    .letter("ㅒ", "yae", id: "yae", name: "얘", hint: "йэ", say: "얘"),
                    .letter("ㅔ", "e", id: "e", name: "에", hint: "е", say: "에"),
                    .letter("ㅖ", "ye", id: "ye", name: "예", hint: "йе", say: "예"),
                    .letter("ㅘ", "wa", id: "wa", name: "와", hint: "ва", say: "와"),
                    .letter("ㅙ", "wae", id: "wae", name: "왜", hint: "вэ", say: "왜"),
                    .letter("ㅚ", "oe", id: "oe", name: "외", hint: "вэ мягче", say: "외"),
                    .letter("ㅝ", "wo", id: "wo", name: "워", hint: "во", say: "워"),
                    .letter("ㅞ", "we", id: "we", name: "웨", hint: "ве", say: "웨"),
                    .letter("ㅟ", "wi", id: "wi", name: "위", hint: "ви", say: "위"),
                    .letter("ㅢ", "ui", id: "ui", name: "의", hint: "ый", say: "의")
                ]
            ),
            MojiSectionDefinition(
                key: "syllables",
                title: "Слоги",
                subtitle: "Согласная и гласная в одном квадрате",
                columns: 5,
                cells: [
                    .letter("가", "ga", id: "s-ga"), .letter("나", "na", id: "s-na"), .letter("다", "da", id: "s-da"),
                    .letter("라", "ra", id: "s-ra"), .letter("마", "ma", id: "s-ma"), .letter("바", "ba", id: "s-ba"),
                    .letter("사", "sa", id: "s-sa"), .letter("아", "a", id: "s-a"), .letter("자", "ja", id: "s-ja"),
                    .letter("하", "ha", id: "s-ha"), .letter("고", "go", id: "s-go"), .letter("누", "nu", id: "s-nu"),
                    .letter("서", "seo", id: "s-seo"), .letter("미", "mi", id: "s-mi"), .letter("요", "yo", id: "s-yo"),
                    .letter("한", "han", id: "s-han"), .letter("국", "guk", id: "s-guk"), .letter("말", "mal", id: "s-mal"),
                    .letter("물", "mul", id: "s-mul"), .letter("밥", "bap", id: "s-bap")
                ]
            )
        ],
        lookAlikes: [
            ["ㅏ", "ㅓ"], ["ㅗ", "ㅜ"], ["ㅑ", "ㅕ"], ["ㅛ", "ㅠ"], ["ㅐ", "ㅔ"], ["ㅒ", "ㅖ"], ["ㅡ", "ㅣ"],
            ["ㄱ", "ㅋ", "ㄲ"], ["ㄷ", "ㅌ", "ㄸ"], ["ㅂ", "ㅍ", "ㅃ"], ["ㅈ", "ㅊ", "ㅉ"], ["ㅅ", "ㅆ"],
            ["ㄴ", "ㄷ", "ㄹ"], ["ㅇ", "ㅎ"], ["ㅙ", "ㅚ", "ㅞ"]
        ]
    )

    static let latin = MojiPageDefinition(
        page: .latin,
        idPrefix: "en",
        sections: [
            MojiSectionDefinition(
                key: "letters",
                title: nil,
                subtitle: "Под буквой её название, тап покажет звуки",
                columns: 5,
                cells: [
                    .letter("Aa", "эй", id: "a", name: "[æ] cat, [eɪ] name", say: "A"),
                    .letter("Bb", "би", id: "b", name: "[b] bed", say: "B"),
                    .letter("Cc", "си", id: "c", name: "[k] cat, [s] city", say: "C"),
                    .letter("Dd", "ди", id: "d", name: "[d] dog", say: "D"),
                    .letter("Ee", "и", id: "e", name: "[ɛ] bed, [i] me", say: "E"),
                    .letter("Ff", "эф", id: "f", name: "[f] fish", say: "F"),
                    .letter("Gg", "джи", id: "g", name: "[ɡ] go, [dʒ] gym", say: "G"),
                    .letter("Hh", "эйч", id: "h", name: "[h] hat", say: "H"),
                    .letter("Ii", "ай", id: "i", name: "[ɪ] sit, [aɪ] time", say: "I"),
                    .letter("Jj", "джей", id: "j", name: "[dʒ] jump", say: "J"),
                    .letter("Kk", "кей", id: "k", name: "[k] kite", say: "K"),
                    .letter("Ll", "эл", id: "l", name: "[l] leg", say: "L"),
                    .letter("Mm", "эм", id: "m", name: "[m] man", say: "M"),
                    .letter("Nn", "эн", id: "n", name: "[n] nose", say: "N"),
                    .letter("Oo", "оу", id: "o", name: "[ɑ] hot, [oʊ] go", say: "O"),
                    .letter("Pp", "пи", id: "p", name: "[p] pen", say: "P"),
                    .letter("Qq", "кью", id: "q", name: "[kw] queen", say: "Q"),
                    .letter("Rr", "ар", id: "r", name: "[r] red", say: "R"),
                    .letter("Ss", "эс", id: "s", name: "[s] sun, [z] is", say: "S"),
                    .letter("Tt", "ти", id: "t", name: "[t] top", say: "T"),
                    .letter("Uu", "ю", id: "u", name: "[ʌ] cup, [u] rule", say: "U"),
                    .letter("Vv", "ви", id: "v", name: "[v] van", say: "V"),
                    .letter("Ww", "дабл ю", id: "w", name: "[w] we", say: "W"),
                    .letter("Xx", "экс", id: "x", name: "[ks] box", say: "X"),
                    .letter("Yy", "уай", id: "y", name: "[j] yes, [aɪ] my", say: "Y"),
                    .letter("Zz", "зи", id: "z", name: "[z] zoo", say: "Z")
                ]
            )
        ],
        lookAlikes: [["Bb", "Dd"], ["Pp", "Qq"], ["Mm", "Nn"], ["Uu", "Vv", "Ww"], ["Ii", "Jj", "Ll"]]
    )

    static let ipa = MojiPageDefinition(
        page: .ipa,
        idPrefix: "ipa",
        sections: [
            MojiSectionDefinition(
                key: "vowels",
                title: "Гласные",
                subtitle: "Значки транскрипции над словами в видео",
                columns: 4,
                cells: [
                    .letter("i", "ии", id: "i", hint: "see, долгое и", say: "see"),
                    .letter("ɪ", "и", id: "ih", hint: "sit, короткое и", say: "sit"),
                    .letter("ɛ", "е", id: "eh", hint: "bed, как э", say: "bed"),
                    .letter("æ", "э", id: "ae", hint: "cat, широкое э", say: "cat"),
                    .letter("ɑ", "аа", id: "aa", hint: "father, глубокое а", say: "father"),
                    .letter("ɔ", "оо", id: "ao", hint: "law, открытое о", say: "law"),
                    .letter("ʊ", "у", id: "uh", hint: "book, короткое у", say: "book"),
                    .letter("u", "уу", id: "uu", hint: "food, долгое у", say: "food"),
                    .letter("ʌ", "а", id: "ah", hint: "cup, короткое а", say: "cup"),
                    .letter("ə", "ы", id: "schwa", hint: "about, безударный", say: "about"),
                    .letter("ɝ", "ёр", id: "er", hint: "bird, ё с р", say: "bird")
                ]
            ),
            MojiSectionDefinition(
                key: "diphthongs",
                title: "Двойные гласные",
                subtitle: nil,
                columns: 5,
                cells: [
                    .letter("eɪ", "эй", id: "ei", hint: "day", say: "day"),
                    .letter("aɪ", "ай", id: "ai", hint: "my", say: "my"),
                    .letter("ɔɪ", "ой", id: "oi", hint: "boy", say: "boy"),
                    .letter("aʊ", "ау", id: "au", hint: "now", say: "now"),
                    .letter("oʊ", "оу", id: "ou", hint: "go", say: "go")
                ]
            ),
            MojiSectionDefinition(
                key: "consonants",
                title: "Согласные, которых нет в русском",
                subtitle: nil,
                columns: 5,
                cells: [
                    .letter("θ", "с межзубное", id: "th", hint: "think, язык между зубами", say: "think"),
                    .letter("ð", "з межзубное", id: "dh", hint: "this, звонкое θ", say: "this"),
                    .letter("w", "у губами", id: "w", hint: "we, губы трубочкой", say: "we"),
                    .letter("ŋ", "нг", id: "ng", hint: "sing, н задней частью языка", say: "sing"),
                    .letter("r", "р без вибрации", id: "r", hint: "red, кончик не дрожит", say: "red"),
                    .letter("h", "х лёгкое", id: "h", hint: "hat, просто выдох", say: "hat"),
                    .letter("ʃ", "ш", id: "sh", hint: "she, мягкое ш", say: "she"),
                    .letter("ʒ", "ж", id: "zh", hint: "vision, мягкое ж", say: "vision"),
                    .letter("tʃ", "ч", id: "ch", hint: "chair", say: "chair"),
                    .letter("dʒ", "дж", id: "j", hint: "jump", say: "jump"),
                    .letter("j", "й", id: "y", hint: "yes", say: "yes")
                ]
            )
        ],
        lookAlikes: [["i", "ɪ"], ["u", "ʊ"], ["æ", "ɛ"], ["ʌ", "ɑ", "ə"], ["θ", "ð"], ["ʃ", "ʒ"], ["tʃ", "dʒ"]]
    )
}
