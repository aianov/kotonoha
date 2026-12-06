import Foundation

/// Characters are read by the app's own Japanese voice (Edge neural, Apple voices offline), the same one
/// the video layer uses, so no recordings ship with the app and nothing fights over the audio session.
@MainActor
final class MojiSpeech {
    static let shared = MojiSpeech()

    private init() {}

    func speak(_ character: MojiCharacter) {
        Speech.shared.speakOriginal(character.speech, language: character.script.language)
    }

    func speak(sequence characters: [MojiCharacter]) {
        let language = characters.first?.script.language ?? JapaneseLanguage()
        let joint = language.id == "ja" ? "、" : ", "
        Speech.shared.speakOriginal(characters.map(\.speech).joined(separator: joint), language: language)
    }

    func stop() {
        Speech.shared.stop()
    }
}
