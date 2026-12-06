import SwiftUI
import CoreGraphics

enum Settings {
    static let engineKey = "engine"
    static let showFurigana = "showFurigana"
    static let showRomaji = "showRomaji"
    static let showTranslation = "showTranslation"
    static let subtitleSize = "subtitleSize"
    static let autoPause = "autoPause"
    static let dub = "dub"
    static let pageFurigana = "pageFurigana"
    static let pageTranslate = "pageTranslate"
    static let hideNativeCaptions = "hideNativeCaptions"
    static let captionSource = "captionSource"
    static let jaRateKey = "jaRate"
    static let ruRateKey = "ruRate"
    static let panelCollapsed = "panelCollapsed"
    static let buttonY = "buttonY"
    static let ytLanguage = "ytLanguage"
    static let maxQuality = "maxQuality"
    static let reportHistory = "reportHistory"
    static let titleTranslate = "titleTranslate"
    static let titleFurigana = "titleFurigana"
    static let commentTranslate = "commentTranslate"
    static let commentFurigana = "commentFurigana"
    static let recentSearches = "recentSearches"
    static let studyEnabled = "studyEnabled"
    static let overlaySize = "overlaySize"
    static let overlayOpacity = "overlayOpacity"
    static let furiganaScale = "furiganaScale"
    static let romajiScale = "romajiScale"
    static let translationScale = "translationScale"
    static let panelOpacity = "panelOpacity"
    static let videoVolume = "videoVolume"
    static let voiceVolume = "voiceVolume"
    static let duckLevel = "duckLevel"
    static let dubMode = "dubMode"
    static let voiceName = "voiceName"
    static let voiceEngine = "voiceEngine"
    static let voicePitch = "voicePitch"
    static let jaVoiceName = "jaVoiceName"
    static let wordGloss = "wordGloss"
    static let voiceMaxSpeed = "voiceMaxSpeed"
    static let lineHaptic = "lineHaptic"
    static let studyLanguage = "studyLanguage"
    static let lineAnimation = "lineAnimation"

    /// How a new line replaces the old one: a short blur and fade, or instantly when turned off.
    static var lineTransition: AnyTransition {
        UserDefaults.standard.bool(forKey: lineAnimation) ? AnyTransition(.blurReplace) : .identity
    }

    static var lineChange: Animation? {
        UserDefaults.standard.bool(forKey: lineAnimation) ? .smooth(duration: 0.26) : nil
    }

    static var furiganaRatio: CGFloat { CGFloat(UserDefaults.standard.double(forKey: furiganaScale)) }
    static var romajiRatio: CGFloat { CGFloat(UserDefaults.standard.double(forKey: romajiScale)) }
    static var translationRatio: CGFloat { CGFloat(UserDefaults.standard.double(forKey: translationScale)) }

    static func register() {
        UserDefaults.standard.register(defaults: [
            engineKey: TranslationEngine.google.rawValue,
            showFurigana: true,
            showRomaji: true,
            showTranslation: true,
            subtitleSize: 24.0,
            autoPause: false,
            dub: false,
            pageFurigana: false,
            pageTranslate: false,
            hideNativeCaptions: true,
            captionSource: "youtube",
            jaRateKey: 0.45,
            ruRateKey: 0.52,
            panelCollapsed: false,
            buttonY: 0.62,
            ytLanguage: "ja",
            maxQuality: 1080,
            reportHistory: true,
            titleTranslate: true,
            titleFurigana: false,
            commentTranslate: true,
            commentFurigana: true,
            studyEnabled: true,
            overlaySize: 26.0,
            overlayOpacity: 0.55,
            furiganaScale: 0.46,
            romajiScale: 0.5,
            translationScale: 0.68,
            panelOpacity: 1.0,
            videoVolume: 1.0,
            voiceVolume: 1.0,
            duckLevel: 0.25,
            dubMode: "over",
            voiceName: NeuralTTS.auto,
            voiceEngine: "neural",
            voicePitch: 0.0,
            jaVoiceName: "ja-JP-NanamiNeural",
            wordGloss: false,
            voiceMaxSpeed: 1.3,
            lineHaptic: false,
            studyLanguage: "ja",
            lineAnimation: true,
        ])
        // December 2026: the Russian voices of the service stall for hours, so a voice picked before «Авто»
        // existed moves to it once; picking a voice again afterwards sticks.
        let d = UserDefaults.standard
        if !d.bool(forKey: "voiceAutoMigrated") {
            d.set(true, forKey: "voiceAutoMigrated")
            if let v = d.string(forKey: voiceName), v.hasPrefix("ru-RU") { d.set(NeuralTTS.auto, forKey: voiceName) }
        }
    }
}
