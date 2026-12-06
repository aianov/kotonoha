import SwiftUI

/// The study panel under the video: the current line with furigana, romaji and translation, plus line controls.
struct LearnPanel: View {
    @ObservedObject var session: WatchSession
    @EnvironmentObject private var router: Router
    @AppStorage(Settings.showFurigana) private var furigana = true
    @AppStorage(Settings.showRomaji) private var romaji = true
    @AppStorage(Settings.showTranslation) private var translation = true
    @AppStorage(Settings.subtitleSize) private var size = 24.0
    @AppStorage(Settings.autoPause) private var autoPause = false
    @AppStorage(Settings.dub) private var dub = false
    @AppStorage(Settings.panelCollapsed) private var collapsed = false
    @AppStorage(Settings.wordGloss) private var wordGloss = false
    @State private var voicePanel = false
    @State private var panelWidth: CGFloat = 360

    private var translationBlock: CGFloat { translation ? max(14, size * Settings.translationRatio) * 1.3 * 2 + 6 : 0 }

    private var lineBlockHeight: CGFloat {
        let row = size * 1.22 + (furigana ? size * Settings.furiganaRatio * 1.2 : 0) + (romaji ? size * Settings.romajiRatio * 1.25 : 0)
            + (wordGloss ? size * 0.36 : 0)
        let tr = translation ? max(14, size * Settings.translationRatio) * 1.3 * 2 + 8 : 0
        return row * 2 + size * 0.25 + tr + 4
    }

    var body: some View {
        VStack(spacing: 10) {
            header
            if !collapsed {
                content
                controls
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .padding(.horizontal, 6)
        .padding(.bottom, 2)
        .onChange(of: autoPause) { _, _ in session.settingsChanged() }
        .onChange(of: dub) { _, _ in session.settingsChanged() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            statusLabel
            Spacer(minLength: 4)
            if !collapsed {
                Chip(title: session.language.rubyChip, on: $furigana)
                Chip(title: "ro", on: $romaji)
                Chip(title: "Я", on: $translation)
                Button { router.sheet = .settings } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
            Button {
                withAnimation(.spring(duration: 0.3)) { collapsed.toggle() }
            } label: {
                Image(systemName: collapsed ? "chevron.up" : "chevron.down")
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var statusLabel: some View {
        switch session.status {
        case .ready:
            if collapsed, let i = session.activeIndex {
                Text(session.translation(for: i) ?? session.cues[i].text)
                    .font(.subheadline)
                    .lineLimit(1)
            } else {
                Menu {
                    ForEach(session.tracks) { t in
                        Button {
                            session.selectTrack(t)
                        } label: {
                            if t.id == session.trackID { Label(t.title, systemImage: "checkmark") } else { Text(t.title) }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Circle().fill(session.isAutoCaptions ? Color.orange : Color.green).frame(width: 7, height: 7)
                        Text(session.isAutoCaptions ? "Авто" : "Автор")
                        if let i = session.activeIndex {
                            Text("\(i + 1)/\(session.cues.count)").foregroundStyle(.tertiary).monospacedDigit()
                        }
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
                }
            }
        case .loading:
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("Ищу субтитры").font(.caption).foregroundStyle(.secondary)
            }
        case .none:
            Text("Без субтитров").font(.caption.weight(.medium)).foregroundStyle(.secondary)
        case .idle:
            EmptyView()
        }
    }

    @ViewBuilder
    private var content: some View {
        switch session.status {
        case .ready:
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .topLeading) {
                if let i = session.activeIndex {
                    let cue = session.cues[i]
                    VStack(alignment: .leading, spacing: 6) {
                    ScrollView {
                        FuriganaLine(line: session.language.analyze(cue.text), size: fittedSize(cue.text), furigana: furigana, romaji: romaji) { g in
                            openWord(g, cue: i)
                        }
                        .id(cue.id)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: lineBlockHeight - translationBlock)
                    if translation {
                        Text(session.translation(for: i) ?? " ")
                            .font(.system(size: max(14, size * Settings.translationRatio)))
                            .foregroundStyle(Color.accentColor)
                            .lineLimit(3)
                            .minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, minHeight: translationBlock, alignment: .topLeading)
                            .redacted(reason: session.translation(for: i) == nil ? .placeholder : [])
                            .animation(.easeOut(duration: 0.2), value: session.translation(for: i) != nil)
                    }
                    }
                    .id(i)
                    .transition(Settings.lineTransition)
                } else {
                    VStack(alignment: .leading) {
                        Text(session.cues.first.map { $0.start > session.time ? "Первая фраза скоро" : "Пауза между фразами" } ?? "")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Spacer(minLength: 0)
                    }
                    .transition(Settings.lineTransition)
                }
                }
                .animation(Settings.lineChange, value: session.activeIndex)
            }
            .frame(height: lineBlockHeight)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { panelWidth = $0 }
            .contentShape(Rectangle())
            .onLongPressGesture {
                if let cue = session.activeCue { router.sheet = .breakdown(cue.text) }
            }
        case .loading:
            HStack {
                Spacer()
                ProgressView()
                Spacer()
            }
            .frame(height: lineBlockHeight)
        case .none(let reason):
            VStack(spacing: 8) {
                Text(reason).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Text("Название, описание и комментарии ниже всё равно разбираются, нажми на любой текст")
                    .font(.caption).foregroundStyle(.tertiary).multilineTextAlignment(.center)
                Button("Попробовать ещё раз") { session.retry() }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.glass)
            }
            .frame(maxWidth: .infinity)
            .frame(height: lineBlockHeight)
        case .idle:
            EmptyView()
        }
    }

    private var controls: some View {
        HStack(spacing: 2) {
            IconButton(system: "backward.end.fill") { session.previousLine() }
            IconButton(system: "arrow.counterclockwise") { session.replayLine() }
            Button {
                session.togglePlay()
            } label: {
                Image(systemName: session.paused ? "play.fill" : "pause.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .frame(width: 40, height: 34)
            }
            .buttonStyle(.glassProminent)
            IconButton(system: "forward.end.fill") { session.nextLine() }
            Spacer(minLength: 2)
            Toggle2(system: "pause.circle", title: "Стоп", on: $autoPause)
            Button { voicePanel = true } label: {
                VStack(spacing: 1) {
                    Image(systemName: dub ? "speaker.wave.2.fill" : "speaker.wave.2")
                        .font(.system(size: 15, weight: .semibold))
                    Text("Голос").font(.system(size: 9, weight: .semibold))
                }
                .frame(width: 40, height: 38)
                .foregroundStyle(dub ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .popover(isPresented: $voicePanel, arrowEdge: .bottom) {
                VoiceQuickPanel(session: session)
                    .presentationCompactAdaptation(.popover)
            }
            IconButton(system: "list.bullet.rectangle") {
                router.sheet = .transcript
            }
        }
    }

    /// Long lines shrink so two rows still fit, the translation below never moves out of view.
    private func fittedSize(_ text: String) -> CGFloat {
        let width = max(200, panelWidth)
        var s = size
        func rows(_ s: CGFloat) -> CGFloat { (CGFloat(text.count) * s * 1.18 / width).rounded(.up) }
        while rows(s) > 2, s > size * 0.62 { s *= 0.93 }
        return s
    }

    private func rateTitle(_ r: Double) -> String {
        let s = r == r.rounded() ? String(Int(r)) : String(format: "%g", r)
        return s + "×"
    }

    private func openWord(_ g: WordGroup, cue i: Int) {
        router.resumeOnDismiss = !session.paused
        session.pause()
        router.sheet = .word(WordQuery(
            text: g.surface, reading: g.reading, context: session.cues[i].text,
            contextTranslation: session.translation(for: i), videoID: session.videoID, time: session.cues[i].start,
            lang: session.language.id))
    }
}

struct Chip: View {
    let title: String
    @Binding var on: Bool

    var body: some View {
        Button {
            on.toggle()
        } label: {
            Text(title)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .frame(minWidth: 30, minHeight: 26)
                .padding(.horizontal, 2)
                .foregroundStyle(on ? Color.white : Color.secondary)
                .background(Capsule().fill(on ? Color.accentColor : Color.secondary.opacity(0.15)))
        }
        .buttonStyle(.plain)
    }
}

struct IconButton: View {
    let system: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.system(size: 16, weight: .semibold))
                .frame(width: 34, height: 38)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
    }
}

struct Toggle2: View {
    let system: String
    let title: String
    @Binding var on: Bool

    var body: some View {
        Button {
            on.toggle()
        } label: {
            VStack(spacing: 1) {
                Image(systemName: on ? system + ".fill" : system)
                    .font(.system(size: 15, weight: .semibold))
                Text(title).font(.system(size: 9, weight: .semibold))
            }
            .frame(width: 40, height: 38)
            .foregroundStyle(on ? Color.accentColor : Color.secondary)
        }
        .buttonStyle(.plain)
    }
}

/// Quick voice settings right under the video: on and off, mode, both volumes, the voice.
struct VoiceQuickPanel: View {
    @ObservedObject var session: WatchSession
    @AppStorage(Settings.dub) private var dub = false
    @AppStorage(Settings.dubMode) private var dubMode = "over"
    @AppStorage(Settings.videoVolume) private var videoVolume = 1.0
    @AppStorage(Settings.voiceVolume) private var voiceVolume = 1.0
    @AppStorage(Settings.duckLevel) private var duckLevel = 0.25
    @AppStorage(Settings.voiceName) private var voiceName = "ru-RU-SvetlanaNeural"
    @AppStorage(Settings.ruRateKey) private var ruRate = 0.52
    @AppStorage(Settings.voiceMaxSpeed) private var maxSpeed = 1.3
    @ObservedObject private var health = VoiceHealth.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle(isOn: $dub) { Label("Русская озвучка", systemImage: "speaker.wave.2.fill").font(.headline) }
            if dub, dubMode == "over" { voiceStatus }
            Picker("Режим", selection: $dubMode) {
                Text("Без пауз").tag("over")
                Text("С паузой").tag("pause")
            }
            .pickerStyle(.segmented)
            volumeRow("Громкость видео", systemImage: "play.rectangle", value: $videoVolume)
            volumeRow("Громкость голоса", systemImage: "person.wave.2", value: $voiceVolume)
            if dubMode == "over" {
                volumeRow("Видео пока говорит голос", systemImage: "speaker.minus", value: $duckLevel)
            }
            HStack {
                Picker("Голос", selection: $voiceName) {
                    Text("Авто, самый стабильный").tag(NeuralTTS.auto)
                    ForEach(NeuralTTS.russianVoices) { Text($0.title).tag($0.id) }
                }
                .pickerStyle(.menu)
            }
            HStack {
                Image(systemName: "tortoise").foregroundStyle(.secondary)
                Slider(value: $ruRate, in: 0.35...0.65, step: 0.01)
                Image(systemName: "hare").foregroundStyle(.secondary)
            }
            if dubMode == "over" {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Label("Ускорение когда не успевает", systemImage: "gauge.with.dots.needle.67percent").font(.subheadline)
                        Spacer()
                        Text(maxSpeed <= 1.001 ? "нет" : "до +\(Int(((maxSpeed - 1) * 100).rounded()))%")
                            .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                    }
                    Slider(value: $maxSpeed, in: 1.0...1.6, step: 0.05)
                }
            }
        }
        .padding(18)
        .frame(width: 330)
        .onChange(of: dub) { _, _ in session.settingsChanged() }
        .onChange(of: dubMode) { _, _ in session.settingsChanged() }
        .onChange(of: videoVolume) { _, _ in NotificationCenter.default.post(name: .studyVolumeChanged, object: nil) }
    }

    @ViewBuilder
    private var voiceStatus: some View {
        let (color, text): (Color, String) = {
            switch health.source {
            case .idle: return (.secondary, "Голос включится на первой фразе")
            case .live: return (.green, health.voice.map { "Говорит живой голос, \($0)" } ?? "Говорит живой голос")
            case .fallback: return (.orange, "Живой голос не успел, говорит запасной")
            case .offline(let why): return (.red, "Живой голос не отвечает, \(why)")
            }
        }()
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let s = health.lastLatency {
                Text("\(String(format: "%.1f", s)) с").font(.footnote).foregroundStyle(.tertiary).monospacedDigit()
            }
        }
    }

    private func volumeRow(_ title: String, systemImage: String, value: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(title, systemImage: systemImage).font(.subheadline)
                Spacer()
                Text("\(Int((value.wrappedValue * 100).rounded()))%").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
            Slider(value: value, in: 0...1, step: 0.05)
        }
    }
}

