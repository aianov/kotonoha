import SwiftUI

struct WordQuery: Hashable, Identifiable {
    var text: String
    var reading: String?
    var context: String?
    var contextTranslation: String?
    var videoID: String?
    var time: Double?
    /// Study language of the word; taken from its script when not given.
    var lang: String?
    var id: String { text + (context ?? "") }

    var language: any StudyLanguage {
        if let lang { return StudyLanguages.language(lang) }
        return StudyLanguages.detect(text) ?? StudyLanguages.selected
    }
}

enum SheetRoute: Identifiable {
    case word(WordQuery)
    case breakdown(String)
    case transcript
    case words
    case settings

    var id: String {
        switch self {
        case .word(let q): return "word" + q.id
        case .breakdown(let t): return "breakdown" + t
        case .transcript: return "transcript"
        case .words: return "words"
        case .settings: return "settings"
        }
    }

    var isTranscript: Bool {
        if case .transcript = self { return true }
        return false
    }
}

@MainActor
final class Router: ObservableObject {
    @Published var sheet: SheetRoute?
    var resumeOnDismiss = false
}

struct SheetHost: View {
    let route: SheetRoute
    @EnvironmentObject private var router: Router

    var body: some View {
        Group {
            switch route {
            case .word(let q): NavigationStack { WordDetailView(query: q).closeButton() }
            case .breakdown(let text): NavigationStack { BreakdownView(text: text).closeButton() }
            case .transcript: NavigationStack { TranscriptView().closeButton() }
            case .words: NavigationStack { WordsView().closeButton() }
            case .settings: NavigationStack { JPSettingsView() }
            }
        }
        .onDisappear { router.sheet = nil }
    }
}

private struct CloseButton: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { dismiss() } label: { Image(systemName: "xmark") }
            }
        }
    }
}

extension View {
    func closeButton() -> some View { modifier(CloseButton()) }
}

extension Notification.Name {
    static let studyDismissBubble = Notification.Name("studyDismissBubble")
}

/// The small card above a tapped word: dictionary form, reading and a short meaning.
/// Tapping it opens the full word page.
struct WordBubble: View {
    let group: WordGroup
    var language: any StudyLanguage = JapaneseLanguage()
    let onOpen: () -> Void
    @State private var head = ""
    @State private var reading = ""
    @State private var meaning: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(head.isEmpty ? group.surface : head).font(.system(size: 17, weight: .bold))
                Text(reading.isEmpty ? group.reading : reading).font(.system(size: 12)).foregroundStyle(.white.opacity(0.7))
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(.white.opacity(0.6))
            }
            Text(meaning ?? "…")
                .font(.system(size: 14))
                .lineLimit(2)
                .foregroundStyle(Color(red: 0.7, green: 0.87, blue: 1))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(width: 240, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(white: 0.1).opacity(0.96)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(.white.opacity(0.15), lineWidth: 0.5))
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .task(id: group.surface) {
            let surface = group.surface
            let language = self.language
            let found = await Task.detached(priority: .userInitiated) { language.lookup(surface, limit: 1).first }.value
            if let found {
                head = found.entry.headword
                reading = language.readingAbove(headword: found.entry.headword, entry: found.entry, hint: nil)
                    ?? language.roman(headword: found.entry.headword, entry: found.entry, hint: nil)
                if let ru = found.entry.ru.first(where: { !$0.glosses.isEmpty })?.glosses { meaning = ru; return }
            }
            meaning = await Translator.shared.translate(found?.form ?? surface, from: language.id) ?? found?.entry.shortMeaning ?? "нет в словаре"
        }
    }
}

/// The study line over the video in fullscreen. Drag it anywhere, pull the corner stroke to resize,
/// tap the stroke for background opacity, centering and the full breakdown. A tapped word shows a
/// small card above itself first.
struct SubtitleOverlay: View {
    @ObservedObject var session: WatchSession
    let onWord: (WordGroup, Cue) -> Void
    var onMove: ((CGSize, CGSize, Bool) -> Void)?
    var onCenter: (() -> Void)?
    var onBreakdown: ((String) -> Void)?
    var onOpenWord: ((WordGroup, Cue, Bool) -> Void)?
    @AppStorage(Settings.showFurigana) private var furigana = true
    @AppStorage(Settings.showRomaji) private var romaji = true
    @AppStorage(Settings.showTranslation) private var translation = true
    @AppStorage(Settings.overlaySize) private var size = 26.0
    @AppStorage(Settings.overlayOpacity) private var opacity = 0.55
    @AppStorage(Settings.lineAnimation) private var lineAnimation = true
    @State private var editing = false
    @State private var resizeStart: Double?
    @State private var pop: (group: WordGroup, x: CGFloat, cue: Cue)?
    @State private var popWasPlaying = false
    @State private var lineWidth: CGFloat = 300

    private var line: (Int, Cue)? {
        guard let i = session.activeIndex, session.cues.indices.contains(i) else { return nil }
        return (i, session.cues[i])
    }

    var body: some View {
        if let (i, cue) = line {
            VStack(spacing: 6) {
                if pop != nil { Color.clear.frame(height: 66) }
                plate(i, cue)
            }
            .coordinateSpace(name: "studyLine")
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { lineWidth = $0 }
            .overlay(alignment: .topLeading) {
                if let pop {
                    WordBubble(group: pop.group, language: session.language) {
                        let p = pop
                        self.pop = nil
                        if let onOpenWord { onOpenWord(p.group, p.cue, popWasPlaying) } else { onWord(p.group, p.cue) }
                    }
                    .position(x: min(max(130, pop.x), max(130, lineWidth - 130)), y: 33)
                    .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .bottom)))
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .studyDismissBubble)) { _ in closePop(resume: true) }
            .onChange(of: session.activeIndex) { _, _ in closePop(resume: false) }
        }
    }

    private func closePop(resume: Bool) {
        guard pop != nil else { return }
        withAnimation(.snappy(duration: 0.2)) { pop = nil }
        if resume, popWasPlaying { session.play() }
    }

    @ViewBuilder
    private func plate(_ i: Int, _ cue: Cue) -> some View {
        let fitted = cue.text.count > 28 ? max(16, size * 28 / CGFloat(cue.text.count)) : size
        HStack(spacing: 2) {
            sideButton("chevron.left") { session.previousLine() }
            VStack(spacing: 6) {
                if editing { editBar(cue) }
                ZStack {
                    VStack(spacing: 6) {
                        FuriganaLine(line: session.language.analyze(cue.text), size: fitted, furigana: furigana, romaji: romaji, center: true, color: .white,
                                     onTapFrame: { g, frame in
                                         if pop == nil { popWasPlaying = !session.paused }
                                         session.pause()
                                         withAnimation(.snappy(duration: 0.2)) { pop = (g, frame.midX, cue) }
                                     })
                        if translation, let tr = session.translation(for: i) {
                            Text(tr)
                                .font(.system(size: max(13, size * Settings.translationRatio), weight: .medium))
                                .foregroundStyle(Color(red: 0.66, green: 0.85, blue: 1))
                                .multilineTextAlignment(.center)
                                .shadow(color: .black.opacity(0.6), radius: 2)
                                .transition(.opacity)
                        }
                    }
                    .id(i)
                    .transition(lineAnimation ? AnyTransition(.blurReplace) : .identity)
                }
                .animation(lineAnimation ? .smooth(duration: 0.26) : nil, value: i)
                .animation(.easeOut(duration: 0.2), value: session.translation(for: i) != nil)
            }
            VStack(spacing: 2) {
                sideButton("chevron.right") { session.nextLine() }
                playButton
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.black.opacity(opacity)))
        .overlay(alignment: .topLeading) { grip }
        .frame(maxWidth: 820)
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 6, coordinateSpace: .global)
                .onChanged { v in onMove?(v.translation, v.velocity, false) }
                .onEnded { v in onMove?(v.translation, v.velocity, true) }
        )
        .onTapGesture { closePop(resume: true) }
        .onLongPressGesture { onBreakdown?(cue.text) }
        .padding(10)
    }

    /// Thin edge buttons: the whole height of the plate is the tap target, the text stays free.
    private func sideButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: max(11, size * 0.45), weight: .bold))
                .foregroundStyle(.white.opacity(0.55))
                .frame(width: 30)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Play and pause in the bottom right corner, under the next line chevron and apart from it.
    private var playButton: some View {
        Button {
            if session.paused {
                pop = nil
                session.play()
            } else {
                session.pause()
            }
        } label: {
            Image(systemName: session.paused ? "play.fill" : "pause.fill")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: 34, height: 34)
                .background(Circle().fill(.white.opacity(0.16)))
                .frame(width: 40, height: 42)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .light), trigger: session.paused)
    }

    /// A thin curved stroke inside the top left corner, following the plate's own corner. Drag it to resize,
    /// tap it for the background opacity.
    private var grip: some View {
        CornerStroke()
            .stroke(.white.opacity(editing ? 0.9 : 0.55), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            .frame(width: 16, height: 16)
            .padding(6)
            .frame(width: 40, height: 40, alignment: .topLeading)
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.snappy) { editing.toggle() } }
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .global)
                    .onChanged { v in
                        if resizeStart == nil { resizeStart = size }
                        let pull = Double(-(v.translation.width + v.translation.height) / 2)
                        size = min(48, max(14, (resizeStart ?? size) + pull * 0.12))
                    }
                    .onEnded { _ in resizeStart = nil }
            )
    }

    private func editBar(_ cue: Cue) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "circle.lefthalf.filled").foregroundStyle(.white.opacity(0.8))
            Slider(value: $opacity, in: 0...0.95).frame(width: 150).tint(.white)
            Button { onCenter?() } label: { Image(systemName: "align.horizontal.center") }
            Button { onBreakdown?(cue.text) } label: { Image(systemName: "character.book.closed.ja") }
            Button { withAnimation(.snappy) { editing = false } } label: { Image(systemName: "checkmark.circle.fill") }
        }
        .font(.system(size: 17, weight: .semibold))
        .foregroundStyle(.white)
        .padding(.bottom, 2)
    }
}

/// Quarter arc hugging a rounded corner, drawn from the left edge up and over to the top edge.
struct CornerStroke: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        return p
    }
}
