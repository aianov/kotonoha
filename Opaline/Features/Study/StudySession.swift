import AVFoundation
import SwiftUI

struct Cue: Identifiable, Hashable {
    var id: Int
    var start: Double
    var end: Double
    var text: String
}

struct CaptionTrack: Hashable, Identifiable {
    var info: JPInnerTube.CaptionTrackInfo
    var id: String { info.lang + info.kind + info.name }
    var kind: String { info.kind }
    var language: any StudyLanguage { StudyLanguages.language(String(info.lang.prefix(2))) }
    var title: String {
        let lang = language.title
        let name = info.name.isEmpty ? lang : info.name
        return info.kind == "asr" ? "\(name), авто" : name
    }
}

enum CaptionStatus: Equatable {
    case idle
    case loading
    case ready
    case none(String)
}

@MainActor
protocol StudyPlayback: AnyObject {
    var time: Double { get }
    var paused: Bool { get }
    var rate: Double { get }
    var pauseAt: Double? { get set }
    func play()
    func pause()
    func seek(_ t: Double)
    func setRate(_ r: Double)
}

/// The study side of the video on screen: captions, the active line, line translations, auto pause and voice over.
@MainActor
final class WatchSession: ObservableObject {
    weak var player: StudyPlayback?

    @Published var videoID: String?
    @Published var title = ""
    @Published var status: CaptionStatus = .idle
    @Published var cues: [Cue] = []
    @Published var tracks: [CaptionTrack] = []
    @Published var trackKind = ""
    @Published var trackID = ""
    /// Language of the captions on screen: the one chosen in settings, or another study language when the
    /// video only has captions in that one.
    @Published private(set) var language: any StudyLanguage = StudyLanguages.selected
    @Published var activeIndex: Int? {
        didSet {
            guard activeIndex != oldValue, activeIndex != nil, UserDefaults.standard.bool(forKey: Settings.lineHaptic) else { return }
            UISelectionFeedbackGenerator().selectionChanged()
        }
    }
    @Published var translations: [Int: String] = [:]

    private var youtubeRu: [Cue] = []
    private var translating: Set<Int> = []
    private var loadTask: Task<Void, Never>?

    var isWatching: Bool { videoID != nil }
    var activeCue: Cue? { activeIndex.flatMap { cues.indices.contains($0) ? cues[$0] : nil } }
    var isAutoCaptions: Bool { trackKind == "asr" }
    var time: Double { player?.time ?? 0 }
    var paused: Bool { player?.paused ?? true }
    var rate: Double { player?.rate ?? 1 }

    private var autoPause: Bool { UserDefaults.standard.bool(forKey: Settings.autoPause) }
    private var dub: Bool { UserDefaults.standard.bool(forKey: Settings.dub) }
    private var dubOver: Bool { dub && UserDefaults.standard.string(forKey: Settings.dubMode) == "over" }
    private var stopsAtLineEnd: Bool { autoPause || (dub && !dubOver) }
    private var spokenIndex: Int?

    func open(_ id: String, title: String) {
        DubEngine.shared.stop()
        resetDub()
        loadTask?.cancel()
        Speech.shared.stop()
        videoID = id
        self.title = title
        cues = []
        tracks = []
        trackKind = ""
        trackID = ""
        language = StudyLanguages.selected
        youtubeRu = []
        translations = [:]
        translating = []
        activeIndex = nil
        status = .loading
        loadTask = Task { await loadCaptions(id, prefer: nil) }
        if dubOver, (UserDefaults.standard.string(forKey: Settings.voiceEngine) ?? "neural") == "neural" {
            Task { await NeuralTTS.shared.warmUp() }
        }
    }

    func close() {
        DubEngine.shared.stop()
        resetDub()
        loadTask?.cancel()
        Speech.shared.stop()
        videoID = nil
        status = .idle
        cues = []
        activeIndex = nil
    }

    private func loadCaptions(_ id: String, prefer: JPInnerTube.CaptionTrackInfo?) async {
        do {
            let chosen = StudyLanguages.selected
            let all = try await JPInnerTube.captionTracks(id, hl: chosen.id, gl: chosen.region)
            guard id == videoID else { return }
            let supported = all.filter { t in StudyLanguages.all.contains { t.lang.hasPrefix($0.id) } }
            tracks = supported.map { CaptionTrack(info: $0) }
            var pick = prefer
            if pick == nil {
                // The chosen language first; a video with captions only in another study language switches to it.
                // A Latin script language takes over only when it is spoken in the video (YouTube made automatic
                // captions for it): English subtitles of a Japanese video are a translation, not the original.
                for l in [chosen] + StudyLanguages.all.filter({ $0.id != chosen.id }) {
                    let mine = supported.filter { $0.lang.hasPrefix(l.id) }
                    if l.id != chosen.id, !l.distinctScript, !mine.contains(where: { $0.kind == "asr" }) { continue }
                    if let p = mine.first(where: { $0.kind != "asr" }) ?? mine.first {
                        pick = p
                        break
                    }
                }
            }
            guard let pick else {
                status = .none(all.isEmpty ? "У этого видео нет субтитров" : "У этого видео нет субтитров на изучаемых языках")
                return
            }
            language = CaptionTrack(info: pick).language
            trackID = CaptionTrack(info: pick).id
            let parsed = try await JPInnerTube.captionCues(pick)
            guard id == videoID else { return }
            trackKind = pick.kind
            cues = parsed
            translations = [:]
            translating = []
            status = parsed.isEmpty ? .none("Субтитры пустые") : .ready
            updateActive(force: true)
            buildSegments()
            warmUp()
            if UserDefaults.standard.string(forKey: Settings.captionSource) != "engine",
               let ru = try? await JPInnerTube.captionCues(pick, translateTo: "ru"), id == videoID, !ru.isEmpty {
                youtubeRu = ru
                mapYouTubeTranslation()
            }
        } catch {
            guard id == videoID else { return }
            status = .none("Не удалось загрузить субтитры")
        }
    }

    // MARK: Player callbacks

    func timeChanged() {
        updateActive(force: false)
        dubTick()
    }
    func playbackChanged() { objectWillChange.send() }

    func lineFinished() {
        objectWillChange.send()
        guard dub, !dubOver, let i = activeIndex else { return }
        let wasAuto = autoPause
        Task {
            var text = translations[i]
            if text == nil {
                text = await Translator.shared.translate(cues[i].text, from: language.id)
                if let text { translations[i] = text }
            }
            if let text, case let said = Self.speakable(text), !said.isEmpty { await Speech.shared.speakRussian(said) }
            if !wasAuto, activeIndex == i, paused { play() }
        }
    }

    // MARK: Active line

    private func index(at t: Double) -> Int? {
        guard !cues.isEmpty else { return nil }
        var lo = 0, hi = cues.count - 1, found = -1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if cues[mid].start <= t + 0.08 { found = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        guard found >= 0 else { return nil }
        let cue = cues[found]
        let next = found + 1 < cues.count ? cues[found + 1].start : .infinity
        if t > cue.end + 2.5, t < next { return nil }
        return found
    }

    private func updateActive(force: Bool) {
        let i = index(at: time)
        guard force || i != activeIndex else { return }
        activeIndex = i
        if let i {
            prefetchTranslations(around: i)
            if stopsAtLineEnd { player?.pauseAt = lineEnd(i) }
            if dub, !dubOver { prefetchVoice(after: i) }
        }
    }

    private func lineEnd(_ i: Int) -> Double {
        var end = cues[i].end
        if i + 1 < cues.count { end = min(end, cues[i + 1].start) }
        return max(cues[i].start + 0.2, end - 0.05)
    }

    /// Translations of the first lines and the voice for the next few, so playback starts without gaps.
    func warmUp() {
        let from = activeIndex ?? 0
        ensureTranslations(Array(from..<min(cues.count, from + 16)))
        guard dub else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(900))
            prefetchVoice(after: from)
        }
    }

    func settingsChanged() {
        if !dubOver { DubEngine.shared.stop() }
        lastDubbed = nil
        warmUp()
        if let i = activeIndex, stopsAtLineEnd { player?.pauseAt = lineEnd(i) } else { player?.pauseAt = nil }
    }

    /// Dub mode: the voice reads the line's translation while the video keeps playing, ducked.
    private var queuedLine: Int?
    private var dubLoopRunning = false

    private func speakOver(_ i: Int) {
        spokenIndex = i
        queuedLine = i
        guard !dubLoopRunning else { return }
        dubLoopRunning = true
        Task {
            while let next = queuedLine {
                queuedLine = nil
                guard cues.indices.contains(next), let active = activeIndex, abs(active - next) <= 1 else { continue }
                var text = translations[next]
                if text == nil {
                    text = await Translator.shared.translate(cues[next].text, from: language.id)
                    if let text { translations[next] = text }
                }
                guard let text, !text.isEmpty, dub else { continue }
                let window = max(0.8, lineEnd(next) - max(time, cues[next].start) + 0.4)
                await Speech.shared.speakRussian(text, fitting: window)
            }
            dubLoopRunning = false
        }
    }

    private func prefetchVoice(after i: Int) {
        guard !cues.isEmpty, i < cues.count else { return }
        let next = (i...min(cues.count - 1, i + 3)).compactMap { translations[$0] }
        if !next.isEmpty { Speech.shared.prefetchRussian(next) }
    }

    // MARK: Translation

    private func mapYouTubeTranslation() {
        guard !cues.isEmpty, !youtubeRu.isEmpty else { return }
        var j = 0
        var map: [Int: String] = [:]
        for cue in cues {
            while j < youtubeRu.count, youtubeRu[j].end <= cue.start { j += 1 }
            var best: (Int, Double)?
            var k = j
            while k < youtubeRu.count, youtubeRu[k].start < cue.end {
                let overlap = min(cue.end, youtubeRu[k].end) - max(cue.start, youtubeRu[k].start)
                if overlap > (best?.1 ?? 0) { best = (k, overlap) }
                k += 1
            }
            if let best, best.1 >= min(0.25, (cue.end - cue.start) * 0.3), Translator.isRussian(youtubeRu[best.0].text) {
                map[cue.id] = youtubeRu[best.0].text
            }
        }
        if isAutoCaptions {
            var seen: [String: Int] = [:]
            for i in map.keys.sorted() {
                guard let t = map[i] else { continue }
                if let first = seen[t], i - first <= 3 { map[i] = nil } else { seen[t] = i }
            }
        }
        for (k, v) in map { translations[k] = Interjections.russian(for: cues[k].text, lang: language.id) ?? v }
    }

    private func prefetchTranslations(around i: Int) {
        ensureTranslations(Array(max(0, i - 1)..<min(cues.count, i + 12)))
    }

    func translation(for i: Int) -> String? { translations[i] }

    func ensureTranslations(_ indices: [Int]) {
        let missing = indices.filter { cues.indices.contains($0) && translations[$0] == nil && !translating.contains($0) }
        guard !missing.isEmpty else { return }
        translating.formUnion(missing)
        let texts = missing.map { cues[$0].text }
        let video = videoID
        Task {
            let result = await Translator.shared.translateBatch(texts, from: language.id)
            guard video == videoID else { return }
            for (idx, t) in zip(missing, result) {
                translating.remove(idx)
                if let t, translations[idx] == nil { translations[idx] = t }
            }
            // The voice can start as soon as its text exists, without waiting for the next player tick.
            if dubOver, !dubSegments.isEmpty { prepareSegments(from: segmentIndex(at: time + 0.12) ?? 0) }
        }
    }

    // MARK: Controls

    func play() {
        Speech.shared.stop()
        if let i = activeIndex, stopsAtLineEnd, time >= lineEnd(i) - 0.1, i + 1 < cues.count {
            player?.pauseAt = lineEnd(i + 1)
        }
        player?.play()
    }

    func pause() { player?.pause() }
    func togglePlay() { paused ? play() : pause() }

    func seek(to cueIndex: Int, andPlay: Bool = true) {
        guard cues.indices.contains(cueIndex) else { return }
        DubEngine.shared.stop()
        lastDubbed = nil
        restartDubQueue(at: cues[cueIndex].start)
        Speech.shared.stop()
        player?.seek(max(0, cues[cueIndex].start - 0.05))
        activeIndex = cueIndex
        prefetchTranslations(around: cueIndex)
        spokenIndex = nil
        if stopsAtLineEnd { player?.pauseAt = lineEnd(cueIndex) }
        if andPlay { player?.play() }
    }

    func previousLine() {
        guard let i = activeIndex else { if !cues.isEmpty { seek(to: 0) }; return }
        seek(to: time - cues[i].start > 1.2 ? i : max(0, i - 1))
    }

    func replayLine() {
        if let i = activeIndex { seek(to: i) }
    }

    func nextLine() {
        guard !cues.isEmpty else { return }
        if let i = activeIndex { seek(to: min(cues.count - 1, i + 1)) } else {
            seek(to: cues.firstIndex { $0.start > time } ?? 0)
        }
    }

    func setRate(_ r: Double) {
        player?.setRate(r)
        objectWillChange.send()
    }

    func selectTrack(_ track: CaptionTrack) {
        guard let id = videoID else { return }
        status = .loading
        cues = []
        youtubeRu = []
        translations = [:]
        loadTask?.cancel()
        loadTask = Task { await loadCaptions(id, prefer: track.info) }
    }

    func retry() {
        guard let id = videoID else { return }
        status = .loading
        loadTask = Task { await loadCaptions(id, prefer: nil) }
    }

    /// The study language was switched in settings: load the captions again in the new one.
    func languageChanged() {
        guard let id = videoID else { return }
        open(id, title: title)
    }

    // MARK: Dub over the video

    private var dubSegments: [DubSegment] = []
    private var segmentText: [Int: String] = [:]
    private var segmentAudio: [Int: AVAudioPCMBuffer] = [:]
    /// Speed-up baked in at synthesis per chunk; the live engine only adds what is left of the limit.
    private var segmentBoost: [Int: Int] = [:]
    /// A chunk whose voice failed is tried again after this moment, if it is still ahead.
    private var segmentRetryAt: [Int: Date] = [:]
    private var synthesizing: Set<Int> = []
    /// Bumped on every jump in the video, so voice requests queued for the old place are dropped.
    private var dubEpoch = 0
    private var lastDubbed: Int?
    /// Letters per second the chosen voice really speaks at its base speed, learned from every chunk.
    private var lettersPerSecond = 14.5

    private func resetDub() {
        VoiceHealth.shared.reset()
        dubSegments = []
        segmentText = [:]
        segmentAudio = [:]; segmentBoost = [:]
        segmentRetryAt = [:]
        synthesizing = []
        lastDubbed = nil
        dubEpoch += 1
    }

    /// After a jump: voice for the new place goes to the front of the queue, the old place is forgotten.
    private func restartDubQueue(at t: Double) {
        dubEpoch += 1
        synthesizing = []
        let epoch = dubEpoch
        Task { await NeuralTTS.shared.dubPosition(epoch: epoch, time: t) }
        if dubOver, let k = segmentIndex(at: t + 0.12) { prepareSegments(from: k) }
    }

    /// Glues caption lines into chunks of a sentence or a few seconds: auto captions come as short
    /// fragments, and translating and voicing them one by one is both slower and worse.
    private func buildSegments() {
        resetDub()
        var out: [DubSegment] = []
        var cur: (start: Double, end: Double, text: String, ids: [Int])?
        for (k, c) in cues.enumerated() {
            let end = k + 1 < cues.count ? max(c.start + 0.3, min(c.end, cues[k + 1].start)) : c.end
            if var s = cur {
                let gap = c.start - s.end
                let length = s.end - s.start
                let sentenceEnd = s.text.last.map { "。！？!?".contains($0) } ?? false
                if gap > 0.7 || length >= 3.5 || s.text.count >= 36 || (sentenceEnd && length >= 1.2) {
                    out.append(DubSegment(id: out.count, start: s.start, end: s.end, text: s.text, cues: s.ids))
                    cur = (c.start, end, c.text, [c.id])
                } else {
                    s.end = end
                    s.text += c.text
                    s.ids.append(c.id)
                    cur = s
                }
            } else {
                cur = (c.start, end, c.text, [c.id])
            }
        }
        if let s = cur { out.append(DubSegment(id: out.count, start: s.start, end: s.end, text: s.text, cues: s.ids)) }
        dubSegments = out
        if dubOver { prepareSegments(from: segmentIndex(at: time) ?? 0) }
    }

    private func segmentIndex(at t: Double) -> Int? {
        var lo = 0, hi = dubSegments.count - 1, found = -1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if dubSegments[mid].start <= t { found = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        return found >= 0 ? found : nil
    }

    /// Called on every player tick: starts the chunk that is due and keeps the pipeline full ahead of it.
    private func dubTick() {
        guard dubOver, !dubSegments.isEmpty else { return }
        let t = time
        let probe = segmentIndex(at: t + 0.12) ?? 0
        prepareSegments(from: probe)
        guard !paused, let k = segmentIndex(at: t + 0.12), lastDubbed != k else { return }
        let seg = dubSegments[k]
        // A jump of more than a couple of chunks is a seek from the scrubber.
        if let last = lastDubbed, abs(k - last) > 2 { restartDubQueue(at: seg.start) }
        let epoch = dubEpoch
        Task { await NeuralTTS.shared.dubPosition(epoch: epoch, time: seg.start) }
        guard t < seg.end + 0.2 else { lastDubbed = k; return }
        lastDubbed = k
        // Only a sound caption like [музыка]: nothing to say.
        if segmentText[k] == "" { return }
        if let buffer = segmentAudio[k] {
            VoiceHealth.shared.spoke(live: true)
            VoiceLog.write("dub live k=\(k)")
            DubEngine.shared.play(buffer, window: dubWindow(k) - t, boost: segmentBoost[k] ?? 0)
            return
        }
        VoiceHealth.shared.spoke(live: false)
        VoiceLog.write("dub fallback k=\(k) text=\(segmentText[k] != nil) synth=\(synthesizing.contains(k)) retry=\(segmentRetryAt[k] != nil)")
        // The neural voice is late for this chunk: say it right now with the on device voice instead,
        // translating on the spot if even the translation has not arrived.
        let video = videoID
        #if DEBUG
        NSLog("KTDUB fallback k=%d hasText=%d", k, segmentText[k] == nil ? 0 : 1)
        #endif
        Task {
            // The live voice is being made right now: a second of patience usually beats switching voices, and
            // the engine speeds it up to catch the lost time.
            if synthesizing.contains(k) {
                for _ in 0..<12 {
                    try? await Task.sleep(for: .milliseconds(100))
                    if segmentAudio[k] != nil || video != videoID || lastDubbed != k { break }
                }
                if video == videoID, lastDubbed == k, time < seg.end - 0.3, let live = segmentAudio[k] {
                    VoiceHealth.shared.spoke(live: true)
                    VoiceLog.write("dub live late k=\(k)")
                    DubEngine.shared.play(live, window: max(0.6, dubWindow(k) - time), boost: segmentBoost[k] ?? 0)
                    return
                }
            }
            var text = segmentText[k]
            if text == nil {
                let missing = seg.cues.filter { translations[$0] == nil && cues.indices.contains($0) }
                if !missing.isEmpty {
                    let result = await Translator.shared.translateBatch(missing.map { cues[$0].text }, from: language.id)
                    for (id, tr) in zip(missing, result) { if let tr, translations[id] == nil { translations[id] = tr } }
                }
                text = composeText(k, force: true)
                if let text { segmentText[k] = text }
            }
            guard let text, !text.isEmpty, video == videoID, dubOver,
                  let buffer = await Speech.shared.renderRussian(text), video == videoID else { return }
            // The video moved on while this was being prepared: a stale chunk is dropped, the next one
            // starts fresh on its own time.
            guard lastDubbed == k, time < seg.end - 0.3 else { return }
            DubEngine.shared.play(segmentAudio[k] ?? buffer, window: max(0.6, dubWindow(k) - time), boost: segmentAudio[k] == nil ? 0 : segmentBoost[k] ?? 0)
        }
    }

    /// Video time by which chunk `k` should be done: the start of the next chunk, a second past its own end
    /// at most.
    private func dubWindow(_ k: Int) -> Double {
        let seg = dubSegments[k]
        let next = k + 1 < dubSegments.count ? dubSegments[k + 1].start : seg.end + 1
        return min(max(next, seg.end), seg.end + 1)
    }

    /// The voice text of a chunk: the plate's translations of its lines, repeats dropped. Nil until all
    /// lines have one, unless `force` takes whatever is there.
    /// Text the voice reads for a chunk. Sound captions like [смех], (аплодисменты) or ♪ stay on the plate but
    /// are not read; a chunk made only of them reads as "" and stays silent.
    private func composeText(_ j: Int, force: Bool = false) -> String? {
        let seg = dubSegments[j]
        var parts: [String] = []
        var missing = false
        for id in seg.cues {
            guard let tr = translations[id] else {
                if force { missing = true; continue }
                return nil
            }
            let said = Self.speakable(tr)
            if !said.isEmpty, parts.last != said { parts.append(said) }
        }
        let text = parts.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        if text.isEmpty { return missing ? nil : "" }
        return text
    }

    private static let soundCaptions = try! NSRegularExpression(
        pattern: "\\[[^\\]]*\\]|\\([^)]*\\)|（[^）]*）|【[^】]*】|［[^］]*］|[♪♫♬♩～〜]+"
    )

    static func speakable(_ text: String) -> String {
        let range = NSRange(text.startIndex..., in: text)
        let stripped = soundCaptions.stringByReplacingMatches(in: text, range: range, withTemplate: " ")
        let words = stripped.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        // Only punctuation left means only a caption was there.
        return words.contains(where: \.isLetter) || words.contains(where: \.isNumber) ? words : ""
    }

    /// Plate translations for the next 40 seconds and voice for the next 30, each requested once.
    private func prepareSegments(from k: Int) {
        guard k < dubSegments.count else { return }
        let video = videoID
        let now = dubSegments[k].start
        let ahead = Array(k..<dubSegments.count).prefix { dubSegments[$0].start < now + 40 }
        ensureTranslations(ahead.flatMap { dubSegments[$0].cues })
        for j in ahead where segmentText[j] == nil {
            if let t = composeText(j) { segmentText[j] = t }
        }
        let defaults = UserDefaults.standard
        let base = Int((((defaults.object(forKey: Settings.ruRateKey) as? Double) ?? 0.52) - 0.5) * 180)
        let voice = defaults.string(forKey: Settings.voiceName) ?? NeuralTTS.auto
        let pitch = Int(defaults.double(forKey: Settings.voicePitch))
        let neural = (defaults.string(forKey: Settings.voiceEngine) ?? "neural") == "neural"
        let epoch = dubEpoch
        for j in ahead.prefix(while: { dubSegments[$0].start < now + 30 }).prefix(12)
            where segmentAudio[j] == nil && !synthesizing.contains(j) && (segmentRetryAt[j] ?? .distantPast) < Date() {
            guard neural, let text = segmentText[j], !text.isEmpty else { continue }
            synthesizing.insert(j)
            let seg = dubSegments[j]
            // Talk a bit faster already at synthesis when the text is long for its window, it sounds more natural
            // than stretching; the engine does the rest live.
            let needed = Double(text.count) / lettersPerSecond
            let window = max(0.8, dubWindow(j) - seg.start) * 0.95
            let boost = needed > window ? min(DubEngine.maxSynthesisBoost, Int(((needed / window) - 1) * 100) + 4) : 0
            Task {
                let data = await NeuralTTS.shared.audio(text, voice: voice, rate: base + boost, pitch: pitch,
                                                        due: seg.start, epoch: epoch)
                guard video == videoID else { return }
                synthesizing.remove(j)
                defer {
                    // Keep the pipeline full even while the video is paused and no ticks come.
                    if dubOver { prepareSegments(from: segmentIndex(at: time + 0.12) ?? 0) }
                }
                if let data, let buffer = DubEngine.buffer(from: data) {
                    segmentAudio[j] = buffer
                    segmentBoost[j] = boost
                    let seconds = Double(buffer.frameLength) / buffer.format.sampleRate
                    if seconds > 0.8, text.count > 8 {
                        let measured = Double(text.count) / (seconds * (1 + Double(boost) / 100))
                        lettersPerSecond = min(24, max(9, lettersPerSecond * 0.7 + measured * 0.3))
                    }
                } else {
                    segmentRetryAt[j] = Date().addingTimeInterval(3)
                }
                if segmentAudio.count > 40, let oldest = segmentAudio.keys.min(), oldest < (segmentIndex(at: time) ?? 0) - 2 {
                    segmentAudio[oldest] = nil
                }
            }
        }
    }
}

