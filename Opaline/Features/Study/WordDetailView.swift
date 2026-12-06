import SwiftUI

/// Dictionary card for a word: dictionary form, readings, Russian and English meanings, kanji, context.
struct WordDetailView: View {
    let query: WordQuery
    @EnvironmentObject private var words: WordStore
    @EnvironmentObject private var router: Router
    @State private var results: [LookupResult] = []
    @State private var kanji: [KanjiInfo] = []
    @State private var quick: String?
    @State private var loaded = false
    @State private var showAppleDictionary = false

    private var language: any StudyLanguage { query.language }
    private var best: LookupResult? { results.first }
    private var headword: String { best?.entry.headword ?? query.text }
    private var readingAbove: String? { language.readingAbove(headword: headword, entry: best?.entry, hint: query.reading) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                if let best, best.matched != best.form || !best.reasons.isEmpty {
                    formNote(best)
                }
                if let quick {
                    InfoBlock(title: "Перевод Google") {
                        Text(quick).font(.title3.weight(.medium))
                    }
                }
                if !results.isEmpty {
                    ForEach(results) { r in EntryView(result: r, language: language) }
                } else if loaded {
                    Text("В словаре не нашлось, смотри перевод выше")
                        .foregroundStyle(.secondary)
                }
                if !kanji.isEmpty {
                    InfoBlock(title: language.charactersTitle) {
                        VStack(spacing: 10) {
                            ForEach(kanji) { KanjiRow(info: $0) }
                        }
                    }
                }
                if let context = query.context {
                    InfoBlock(title: "Где встретилось") {
                        VStack(alignment: .leading, spacing: 6) {
                            FuriganaLine(line: language.analyze(context), size: 18, furigana: true, romaji: false)
                            if let tr = query.contextTranslation {
                                Text(tr).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Button {
                    showAppleDictionary = true
                } label: {
                    Label("Словари Apple", systemImage: "book")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .controlSize(.large)
            }
            .padding(20)
        }
        .navigationTitle(headword)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    words.toggle(savedWord)
                } label: {
                    Image(systemName: words.contains(headword) ? "star.fill" : "star")
                }
            }
        }
        .sheet(isPresented: $showAppleDictionary) {
            ReferenceLibrary(term: headword).ignoresSafeArea()
        }
        .task { await load() }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                if let readingAbove {
                    Text(readingAbove).font(.system(size: 17)).foregroundStyle(.secondary)
                }
                Text(headword)
                    .font(.system(size: 44, weight: .bold))
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                Text(language.roman(headword: headword, entry: best?.entry, hint: query.reading))
                    .font(.system(size: 17, design: .rounded))
                    .foregroundStyle(.tertiary)
            }
            Spacer()
            VStack(spacing: 8) {
                Button { Speech.shared.speakOriginal(headword, language: language) } label: {
                    Image(systemName: "speaker.wave.2.fill").frame(width: 44, height: 36)
                }
                .buttonStyle(.glass)
                Button { Speech.shared.speakOriginal(headword, slow: true, language: language) } label: {
                    Image(systemName: "tortoise.fill").frame(width: 44, height: 36)
                }
                .buttonStyle(.glass)
            }
        }
    }

    private func formNote(_ r: LookupResult) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "arrow.turn.down.right").foregroundStyle(.secondary)
            Text("\(query.text) это форма слова \(r.form)") + Text(r.reasons.isEmpty ? "" : ", " + r.reasons.joined(separator: ", ")).foregroundColor(.secondary)
        }
        .font(.subheadline)
    }

    private var savedWord: SavedWord {
        SavedWord(word: headword, reading: readingAbove ?? "", meaning: best?.entry.shortMeaning ?? quick ?? "",
                  context: query.context, contextTranslation: query.contextTranslation, videoID: query.videoID, time: query.time,
                  lang: language.id)
    }

    private func load() async {
        let text = query.text
        let language = self.language
        let found = await Task.detached(priority: .userInitiated) { language.lookup(text, limit: 8) }.value
        results = found
        let head = found.first?.entry.headword ?? text
        let entry = found.first?.entry
        kanji = await Task.detached { language.characters(headword: head, entry: entry) }.value
        loaded = true
        let needsQuick = found.first.map { $0.entry.ru.isEmpty && $0.form.count >= 2 } ?? true
        if needsQuick { quick = await Translator.shared.translate(found.first.map { $0.form } ?? text, from: language.id) }
    }
}

struct InfoBlock<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct EntryView: View {
    let result: LookupResult
    var language: any StudyLanguage = JapaneseLanguage()

    var body: some View {
        let e = result.entry
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(e.headword).font(.title3.weight(.semibold))
                if let sub = language.entrySubtitle(e) { Text(sub).foregroundStyle(.secondary).lineLimit(2) }
                if e.common {
                    Text("частое")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Color.green.opacity(0.18)))
                        .foregroundStyle(.green)
                }
            }
            if !e.ru.isEmpty {
                SenseList(senses: e.ru, large: true)
            }
            if !e.ja.isEmpty {
                Text("По-японски  " + e.ja.prefix(2).joined(separator: "  "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if !e.en.isEmpty {
                DisclosureGroup {
                    SenseList(senses: e.en, large: false)
                } label: {
                    Text(e.ru.isEmpty ? "English" : "English, подробнее")
                        .font(.subheadline.weight(.medium))
                }
                .tint(.secondary)
                .onAppear {}
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(.secondarySystemBackground)))
    }
}

struct SenseList: View {
    let senses: [Sense]
    let large: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(senses.prefix(large ? 8 : 12).enumerated()), id: \.offset) { i, s in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(i + 1)").font(.caption.weight(.bold)).foregroundStyle(.secondary).frame(width: 16, alignment: .trailing)
                    VStack(alignment: .leading, spacing: 2) {
                        let labels = s.tags.compactMap(JDict.label)
                        if !labels.isEmpty {
                            Text(labels.joined(separator: ", ")).font(.caption).foregroundStyle(.orange)
                        }
                        if !s.glosses.isEmpty { Text(s.glosses).font(large ? .body : .subheadline) }
                        if !s.note.isEmpty {
                            Text(s.note).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
    }
}

struct KanjiRow: View {
    let info: KanjiInfo

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(info.ch)
                .font(.system(size: 38, weight: .regular))
                .frame(width: 56, height: 56)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(.tertiarySystemFill)))
            VStack(alignment: .leading, spacing: 3) {
                Text(info.meaning).font(.subheadline.weight(.medium))
                if !info.onyomi.isEmpty { Text("Он  " + info.onyomi).font(.caption) }
                if !info.kunyomi.isEmpty { Text("Кун  " + info.kunyomi).font(.caption) }
                HStack(spacing: 10) {
                    if let s = info.strokes { Text("\(s) черт") }
                    if let j = info.jlpt { Text("JLPT N\(j)") }
                    if let g = info.grade { Text(g <= 6 ? "\(g) класс" : "дзёё") }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }
}

struct ReferenceLibrary: UIViewControllerRepresentable {
    let term: String
    func makeUIViewController(context: Context) -> UIReferenceLibraryViewController { UIReferenceLibraryViewController(term: term) }
    func updateUIViewController(_ vc: UIReferenceLibraryViewController, context: Context) {}
}
