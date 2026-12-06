import Foundation

/// Characters are read by the app's own Japanese voice (Edge neural, Apple voices offline), the same one
/// the video layer uses, so no recordings ship with the app and nothing fights over the audio session.
@MainActor
final class MojiSpeech {
    static let shared = MojiSpeech()

    private init() {}

    func speak(_ character: MojiCharacter) {
        Speech.shared.speakOriginal(character.speech, language: JapaneseLanguage())
    }

    func speak(sequence characters: [MojiCharacter]) {
        Speech.shared.speakOriginal(characters.map(\.speech).joined(separator: "、"), language: JapaneseLanguage())
    }

    func stop() {
        Speech.shared.stop()
    }
}
