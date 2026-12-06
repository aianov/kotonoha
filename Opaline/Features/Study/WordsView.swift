import SwiftUI

struct WordsView: View {
    @EnvironmentObject private var store: WordStore
    @Environment(\.dismiss) private var dismiss
    @State private var mode = 0

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $mode) {
                Text("Список").tag(0)
                Text(store.dueCount > 0 ? "Повтор \(store.dueCount)" : "Повтор").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            if mode == 0 { list } else { FlashcardsView() }
        }
        .navigationTitle("Мои слова")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var list: some View {
        if store.words.isEmpty {
            ContentUnavailableView("Пока пусто", systemImage: "star",
                                   description: Text("Нажми на слово в субтитрах и отметь звёздочку, оно появится тут"))
        } else {
            List {
                ForEach(store.words) { w in
                    NavigationLink {
                        if w.isPhrase { BreakdownView(text: w.word) } else {
                            WordDetailView(query: WordQuery(text: w.word, reading: w.reading, context: w.context,
                                                            contextTranslation: w.contextTranslation, videoID: w.videoID, time: w.time,
                                                            lang: w.lang ?? "ja"))
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(w.word).font(w.isPhrase ? .body.weight(.medium) : .title3.weight(.semibold)).lineLimit(2)
                                if !w.isPhrase { Text(w.reading).foregroundStyle(.secondary) }
                            }
                            Text(w.meaning).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                }
                .onDelete { idx in store.remove(Set(idx.map { store.words[$0].id })) }
            }
            .listStyle(.plain)
        }
    }
}

struct FlashcardsView: View {
    @EnvironmentObject private var store: WordStore
    @State private var revealed = false
    @State private var current: SavedWord?

    var body: some View {
        VStack(spacing: 20) {
            if let w = current {
                Spacer()
                VStack(spacing: 14) {
                    if revealed, !w.isPhrase, !w.reading.isEmpty, w.reading != w.word {
                        Text(w.reading).font(.title3).foregroundStyle(.secondary)
                    }
                    Text(w.word)
                        .font(.system(size: w.isPhrase ? 26 : 52, weight: .bold))
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.4)
                    if revealed {
                        Text(StudyLanguages.language(w.lang ?? "ja").roman(headword: w.word, entry: nil, hint: w.reading.isEmpty ? nil : w.reading))
                            .font(.headline).foregroundStyle(.tertiary)
                        Text(w.meaning).font(.title3).multilineTextAlignment(.center)
                        if let c = w.context {
                            VStack(spacing: 4) {
                                Text(c).font(.subheadline)
                                if let t = w.contextTranslation { Text(t).font(.caption).foregroundStyle(.secondary) }
                            }
                            .multilineTextAlignment(.center)
                            .padding(.top, 6)
                        }
                    }
                }
                .padding(28)
                .frame(maxWidth: .infinity, minHeight: 280)
                .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Color(.secondarySystemBackground)))
                .padding(.horizontal, 20)
                .onTapGesture {
                    withAnimation(.spring(duration: 0.3)) { revealed = true }
                    if !w.isPhrase { Speech.shared.speakOriginal(w.word, language: StudyLanguages.language(w.lang ?? "ja")) }
                }
                Spacer()
                if revealed {
                    HStack(spacing: 14) {
                        Button { answer(false) } label: { Text("Не помню").frame(maxWidth: .infinity) }
                            .buttonStyle(.glass)
                        Button { answer(true) } label: { Text("Помню").frame(maxWidth: .infinity) }
                            .buttonStyle(.glassProminent)
                    }
                    .controlSize(.large)
                    .padding(.horizontal, 20)
                } else {
                    Text("Нажми на карточку, чтобы открыть").font(.footnote).foregroundStyle(.secondary)
                }
            } else {
                ContentUnavailableView("Всё повторено", systemImage: "checkmark.seal",
                                       description: Text("Новые карточки появятся, когда подойдёт срок"))
            }
        }
        .padding(.bottom, 20)
        .onAppear(perform: next)
    }

    private func answer(_ knew: Bool) {
        guard let w = current else { return }
        store.review(w.id, knew: knew)
        next()
    }

    private func next() {
        revealed = false
        current = store.words.filter { $0.due <= Date() }.sorted { $0.due < $1.due }.first
    }
}
