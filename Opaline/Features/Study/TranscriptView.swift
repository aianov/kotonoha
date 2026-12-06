import SwiftUI

/// Every line of the video with furigana and translation; tap to jump, hold to break down.
struct TranscriptView: View {
    @EnvironmentObject private var session: WatchSession
    @EnvironmentObject private var router: Router
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Settings.showRomaji) private var romaji = true
    @AppStorage(Settings.showFurigana) private var furigana = true
    @State private var follow = true
    @State private var breakdown: String?

    var body: some View {
        ScrollViewReader { proxy in
            List {
                ForEach(session.cues) { cue in
                    let active = cue.id == session.activeIndex
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .top, spacing: 10) {
                            Text(timeString(cue.start))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(active ? Color.accentColor : .secondary)
                                .frame(width: 44, alignment: .leading)
                                .padding(.top, 4)
                            VStack(alignment: .leading, spacing: 4) {
                                FuriganaLine(line: session.language.analyze(cue.text), size: 19, furigana: furigana, romaji: romaji)
                                Text(session.translation(for: cue.id) ?? " ")
                                    .font(.subheadline)
                                    .foregroundStyle(Color.accentColor.opacity(0.9))
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(active ? Color.accentColor.opacity(0.12) : Color.clear)
                    .contentShape(Rectangle())
                    .onTapGesture { session.seek(to: cue.id) }
                    .onLongPressGesture { breakdown = cue.text }
                    .onAppear { session.ensureTranslations([cue.id]) }
                    .id(cue.id)
                }
            }
            .listStyle(.plain)
            .onAppear {
                if let i = session.activeIndex { proxy.scrollTo(i, anchor: .center) }
            }
            .onChange(of: session.activeIndex) { _, i in
                guard follow, let i else { return }
                withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(i, anchor: .center) }
            }
        }
        .navigationTitle(session.title.isEmpty ? "Все фразы" : session.title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $breakdown) { BreakdownView(text: $0) }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { follow.toggle() } label: {
                    Image(systemName: follow ? "location.fill" : "location")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { session.togglePlay() } label: {
                    Image(systemName: session.paused ? "play.fill" : "pause.fill")
                }
            }
        }
    }

    private func timeString(_ t: Double) -> String {
        let s = Int(t)
        return s >= 3600 ? String(format: "%d.%02d.%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d.%02d", s / 60, s % 60)
    }
}
