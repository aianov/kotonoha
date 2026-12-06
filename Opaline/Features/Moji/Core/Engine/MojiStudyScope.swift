import Foundation

/// The study language picked in Kotonoha settings decides which word decks the study pages show.
/// Japanese keeps the original storage names, so its progress carries over; other languages get their own.
enum MojiStudyScope {
    static var languageID: String {
        UserDefaults.standard.string(forKey: Settings.studyLanguage) ?? "ja"
    }

    static var isJapanese: Bool { languageID == "ja" }

    static func namespaced(_ base: String) -> String {
        isJapanese ? base : base + "-" + languageID
    }
}
