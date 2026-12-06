import Foundation

enum MojiWordVoice {
    static let fileExtension = "m4a"

    /// No recordings ship with the app; every item is read by the voice.
    static func url(for audioID: String, in bundle: Bundle = .main) -> URL? { nil }

    static func wordItems(_ word: MojiWord) -> [MojiWordSpeechItem] {
        if let url = url(for: word.id) {
            return [.clip(url)]
        }
        return [.text(word.hasKanji ? word.written : word.reading)]
    }

    static func sentenceItems(_ sentence: MojiWordSentence, allowSynthesis: Bool) -> [MojiWordSpeechItem] {
        if let audioID = sentence.audioID, let url = url(for: audioID) {
            return [.clip(url)]
        }
        return allowSynthesis ? [.text(sentence.text)] : []
    }

    static func hasRecording(_ sentence: MojiWordSentence) -> Bool {
        sentence.audioID.flatMap { url(for: $0) } != nil
    }
}

enum MojiWordSpeechItem: Equatable {
    case clip(URL)
    case text(String)
    case pause(Double)
}

/// Words and examples are read by the app's neural voice in the language of the deck. Items run as one
/// utterance with short pauses, which is what the recordings did one after another.
@MainActor
final class MojiWordSpeech: NSObject {
    static let shared = MojiWordSpeech()

    /// Language of the deck being studied; the app sets it from the study language.
    var language: any StudyLanguage = JapaneseLanguage()

    private override init() {
        super.init()
    }

    func play(_ items: [MojiWordSpeechItem]) {
        var parts: [String] = []
        for item in items {
            if case .text(let t) = item, !t.isEmpty { parts.append(t) }
        }
        guard !parts.isEmpty else { return }
        let joint = language.id == "ja" ? "。 " : ". "
        Speech.shared.speakOriginal(parts.joined(separator: joint), language: language)
    }

    func stop() {
        Speech.shared.stop()
    }
}
