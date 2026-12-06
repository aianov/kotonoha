import SwiftUI

/// Full breakdown of any text in a study language: reading aids, translation and every word with its meaning.
struct BreakdownView: View {
    let text: String
    @EnvironmentObject private var words: WordStore
    @EnvironmentObject private var session: WatchSession
    @State private var translation: String?
    @State private var meanings: [String: String] = [:]
    @AppStorage(Settings.showRomaji) private var romaji = true

    private var language: any StudyLanguage { StudyLanguages.detect(text) ?? StudyLanguages.selected }

    private var paragraphs: [AnalyzedLine] {
        text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .map { language.analyze($0) }
    }

    private var wordGroups: [WordGroup] {
        var seen: Set<String> = []
        var out: [WordGroup] = []
        for line in paragraphs {
            for g in line.groups where g.isWord && !seen.contains(g.surface) {
                seen.insert(g.surface)
                out.append(g)
            }
        }
        return out
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, line in
                        FuriganaLine(line: line, size: 24, furigana: true, romaji: romaji)
                    }
                }
                HStack(spacing: 10) {
                    Button { Speech.shared.speakOriginal(text, language: language) } label: { Label(language.title, systemImage: "speaker.wave.2.fill") }
                    Button { Speech.shared.speakOriginal(text, slow: true, language: language) } label: { Label("Медленно", systemImage: "tortoise.fill") }
                    Button {
                        if let translation { Task { await Speech.shared.speakRussian(translation) } }
                    } label: { Label("Русский", systemImage: "speaker.wave.2") }
                }
                .buttonStyle(.glass)
                .font(.subheadline)
                .labelStyle(.iconOnly)

                InfoBlock(title: "Перевод") {
                    Text(translation ?? "Перевожу")
                        .font(.title3)
                        .foregroundStyle(translation == nil ? .secondary : .primary)
                        .textSelection(.enabled)
                }

                InfoBlock(title: "Слова") {
                    VStack(spacing: 0) {
                        ForEach(wordGroups) { g in
                            NavigationLink {
                                WordDetailView(query: WordQuery(text: g.surface, reading: g.reading, context: text,
                                                                contextTranslation: translation, videoID: session.videoID, time: nil,
                                                                lang: language.id))
                            } label: {
                                WordRow(group: g, meaning: meanings[g.surface])
                            }
                            .buttonStyle(.plain)
                            Divider()
                        }
                    }
                }
            }
            .padding(20)
        }
        .navigationTitle("Разбор")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    words.toggle(SavedWord(word: text, reading: paragraphs.map(\.reading).joined(separator: " "),
                                           meaning: translation ?? "", context: nil, contextTranslation: nil,
                                           videoID: session.videoID, time: nil, isPhrase: true, lang: language.id))
                } label: {
                    Image(systemName: words.contains(text) ? "star.fill" : "star")
                }
            }
            ToolbarItem(placement: .topBarLeading) {
                Button { UIPasteboard.general.string = text } label: { Image(systemName: "doc.on.doc") }
            }
        }
        .task {
            translation = await Translator.shared.translate(text, from: language.id)
        }
        .task {
            let groups = wordGroups.map(\.surface)
            let language = self.language
            let found = await Task.detached(priority: .userInitiated) { () -> [String: String] in
                var out: [String: String] = [:]
                for g in groups {
                    if let r = language.lookup(g, limit: 1).first { out[g] = r.entry.shortMeaning }
                }
                return out
            }.value
            meanings = found
        }
    }
}

struct WordRow: View {
    let group: WordGroup
    let meaning: String?

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(group.surface).font(.title3.weight(.semibold))
                Text(Kana.hasKanji(group.surface) && !group.reading.isEmpty ? "\(group.reading)  \(group.romaji)" : group.romaji)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(minWidth: 90, alignment: .leading)
            Text(meaning ?? "")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}
