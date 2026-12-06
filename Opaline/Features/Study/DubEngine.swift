import AVFoundation

/// A piece of the video the voice reads as one: a few caption lines glued into a sentence sized chunk.
struct DubSegment: Hashable {
    var id: Int
    var start: Double
    var end: Double
    var text: String
    /// Caption lines inside the chunk; the voice reads exactly their translations from the plate.
    var cues: [Int]
}

/// Voice over that keeps up with the video. Every chunk is fitted into the time before the next one, never
/// faster than the speed cap. A chunk still talking when the next is due finishes its sentence a little faster
/// while the next waits. Only when the voice is two sentences behind does it catch up: the waiting chunk
/// that never started is skipped, and a long remainder of the current one fades out.
@MainActor
final class DubEngine {
    static let shared = DubEngine()

    var onSpeakingChanged: ((Bool) -> Void)?
    private(set) var speaking = false

    /// Two identical chains, so a dropped chunk fades out while the next one already talks.
    private final class Voice {
        let node = AVAudioPlayerNode()
        let pitch = AVAudioUnitTimePitch()
        var token = 0
    }

    private struct Waiting {
        var buffer: AVAudioPCMBuffer
        var window: Double
        var queued: Date
        var boost: Int
    }

    private let engine = AVAudioEngine()
    private let voices = [Voice(), Voice()]
    private var active = 0
    private var generation = 0
    private var currentFrames: AVAudioFramePosition = 0
    private var currentRate: Float = 1
    private var queue: [Waiting] = []
    private var paused = false
    private var rampToken = 0
    /// Wall clock moment the talking chunk should be done by: the start of the next sentence in the video.
    private var deadline = Date.distantFuture
    private var pausedAt: Date?
    /// Highest live rate for the talking chunk: what is left of the user's speed limit after the speed-up
    /// already baked in at synthesis.
    private var liveCap: Float = 1
    private var loggedFast = false

    /// Two behind and the current chunk still has more than this to say: it fades out instead of finishing.
    private static let longRemainder = 1.6

    private init() {
        for v in voices {
            engine.attach(v.node)
            engine.attach(v.pitch)
            engine.connect(v.node, to: v.pitch, format: Self.format)
            engine.connect(v.pitch, to: engine.mainMixerNode, format: Self.format)
        }
        // Headphones in or out, a call or Siri stop the engine behind our back. Without this the voice kept
        // thinking it was talking and queued every new phrase forever.
        let center = NotificationCenter.default
        center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.engineLost("route") }
        }
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            MainActor.assumeIsolated {
                if raw == AVAudioSession.InterruptionType.began.rawValue { self?.engineLost("interruption") }
            }
        }
        center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.engineLost("media reset") }
        }
    }

    /// The engine stopped on its own: forget the phrase in flight, the next one starts the engine again.
    private func engineLost(_ reason: String) {
        generation += 1
        rampToken += 1
        queue.removeAll()
        for v in voices {
            v.token += 1
            v.node.stop()
        }
        if engine.isRunning { engine.stop() }
        setSpeaking(false)
        VoiceLog.write("dub engine lost \(reason)")
    }

    /// True when the voice really sounds, not only believes it does.
    private var reallySpeaking: Bool {
        speaking && engine.isRunning && (paused || voices[active].node.isPlaying)
    }

    /// Every chunk is converted to this format, so neural and Apple voices share one engine graph.
    static let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 24000, channels: 1, interleaved: false)!

    /// Total speed the voice may reach, synthesis and playback together. Half of the extra speed is
    /// spent at synthesis, which sounds more natural, the other half live.
    static var maxSpeed: Double {
        let v = UserDefaults.standard.object(forKey: Settings.voiceMaxSpeed) as? Double ?? 1.3
        return min(1.6, max(1.0, v))
    }

    /// Fastest live playback rate.
    static var maxRate: Float { Float(1 + (maxSpeed - 1) / 2) }

    /// Largest speed up asked from the neural voice, in its percent units.
    static var maxSynthesisBoost: Int { Int(((maxSpeed - 1) / 2 * 100).rounded()) }

    static func normalize(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if buffer.format == format { return buffer }
        guard let converter = AVAudioConverter(from: buffer.format, to: format) else { return nil }
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio + 1024)
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        var fed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if fed { status.pointee = .endOfStream; return nil }
            fed = true
            status.pointee = .haveData
            return buffer
        }
        return error == nil ? out : nil
    }

    static func buffer(from data: Data) -> AVAudioPCMBuffer? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("dub-\(UUID().uuidString).mp3")
        defer { try? FileManager.default.removeItem(at: url) }
        guard (try? data.write(to: url)) != nil, let file = try? AVAudioFile(forReading: url),
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil else { return nil }
        return normalize(buffer)
    }

    /// Seconds of speech still to come at the current speed.
    private var remaining: Double {
        let node = voices[active].node
        guard speaking, let nodeTime = node.lastRenderTime, let playerTime = node.playerTime(forNodeTime: nodeTime) else { return 0 }
        let played = Double(playerTime.sampleTime)
        let left = max(0, Double(currentFrames) - played) / Self.format.sampleRate
        return left / Double(max(currentRate, 0.1))
    }

    /// Queues the chunk behind the one talking, or starts it at once when the voice is free.
    func play(_ buffer: AVAudioPCMBuffer, window: Double, boost: Int = 0) {
        guard let buffer = Self.normalize(buffer) else { return }
        if speaking, !reallySpeaking { engineLost("silent") }
        guard speaking else {
            start(buffer, window: window, boost: boost)
            return
        }
        queue.append(Waiting(buffer: buffer, window: window, queued: Date(), boost: boost))
        let left = remaining
        if queue.count >= 2 {
            // Two sentences behind. Chunks that never started are skipped, only the newest stays.
            let skipped = queue.count - 1
            queue = [queue[queue.count - 1]]
            VoiceLog.write("dub skip=\(skipped) left=\(String(format: "%.2f", left))")
            if left > Self.longRemainder {
                let next = queue.removeFirst()
                start(next.buffer, window: next.window, boost: next.boost)
                return
            }
        }
        // The next sentence is already waiting: finish this one as fast as allowed, smoothly.
        ramp(to: liveCap)
        #if DEBUG
        NSLog("KTDUB queued left=%.2f waiting=%d", left, queue.count)
        #endif
    }

    private func start(_ buffer: AVAudioPCMBuffer, window: Double, boost: Int = 0) {
        generation += 1
        rampToken += 1
        let gen = generation
        queue.removeAll()
        let old = voices[active]
        if speaking { fadeOut(old) } else { old.node.stop() }
        active = 1 - active
        let v = voices[active]
        v.token += 1
        v.node.stop()
        if !engine.isRunning {
            do {
                try AVAudioSession.sharedInstance().setActive(true)
                try engine.start()
            } catch {
                VoiceLog.write("dub engine start failed \(error.localizedDescription)")
                setSpeaking(false)
                return
            }
        }
        currentFrames = AVAudioFramePosition(buffer.frameLength)
        let duration = Double(buffer.frameLength) / Self.format.sampleRate
        liveCap = Self.liveCap(boost: boost)
        deadline = Date().addingTimeInterval(window)
        pausedAt = paused ? Date() : nil
        loggedFast = false
        currentRate = Float(min(Double(liveCap), max(1.0, duration / max(0.6, window - 0.12))))
        v.pitch.rate = currentRate
        v.node.volume = Float(UserDefaults.standard.object(forKey: Settings.voiceVolume) as? Double ?? 1)
        v.node.scheduleBuffer(buffer, at: nil, options: [], completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in self?.finished(gen) }
        }
        v.node.play()
        if paused { v.node.pause() }
        setSpeaking(true)
        steerLoop(gen)
        #if DEBUG
        NSLog("KTDUB start dur=%.2f window=%.2f rate=%.2f", duration, window, currentRate)
        #endif
    }

    static func liveCap(boost: Int) -> Float {
        Float(max(1.0, maxSpeed / (1 + Double(boost) / 100)))
    }

    /// Ten times a second: how much is left to say against how long until the next sentence starts. The voice
    /// speeds up just enough to land on time and settles back to normal once it is ahead, never past the limit.
    private func steerLoop(_ gen: Int) {
        Task { @MainActor in
            while gen == generation, speaking {
                try? await Task.sleep(for: .milliseconds(100))
                guard gen == generation, speaking else { return }
                if !paused { steer() }
            }
        }
    }

    private func steer() {
        let v = voices[active]
        guard let nodeTime = v.node.lastRenderTime, let playerTime = v.node.playerTime(forNodeTime: nodeTime) else { return }
        let audioLeft = max(0, Double(currentFrames) - Double(playerTime.sampleTime)) / Self.format.sampleRate
        guard audioLeft > 0.15 else { return }
        // A short breath before the next sentence.
        let timeLeft = deadline.timeIntervalSinceNow - 0.12
        var wanted = Float(audioLeft / max(timeLeft, 0.3))
        if !queue.isEmpty { wanted = max(wanted, liveCap) }
        wanted = min(liveCap, max(1, wanted))
        // Up quickly, down gently: speeding up late sounds worse than staying a little fast.
        let step: Float = wanted > currentRate ? 0.05 : 0.02
        let next = abs(wanted - currentRate) <= step ? wanted : currentRate + (wanted > currentRate ? step : -step)
        guard abs(next - currentRate) > 0.001 else { return }
        rampToken += 1
        v.pitch.rate = next
        currentRate = next
        if next > 1.12, !loggedFast {
            loggedFast = true
            VoiceLog.write("dub speed up \(String(format: "%.2f", next)) left=\(String(format: "%.1f", audioLeft)) time=\(String(format: "%.1f", timeLeft))")
        }
    }

    /// Eases the playback rate of the talking chunk towards `target` over a quarter of a second.
    private func ramp(to target: Float) {
        guard target > currentRate + 0.01 else { return }
        rampToken += 1
        let token = rampToken
        let v = voices[active]
        let from = currentRate
        Task { @MainActor in
            for step in 1...5 {
                try? await Task.sleep(for: .milliseconds(50))
                guard rampToken == token else { return }
                let r = from + (target - from) * Float(step) / 5
                v.pitch.rate = r
                currentRate = r
            }
        }
    }

    /// Quick fade instead of a click when a chunk is dropped mid word.
    private func fadeOut(_ v: Voice) {
        v.token += 1
        let token = v.token
        let from = v.node.volume
        Task { @MainActor in
            for step in 1...6 {
                try? await Task.sleep(for: .milliseconds(25))
                guard v.token == token else { return }
                v.node.volume = from * Float(6 - step) / 6
            }
            guard v.token == token else { return }
            v.node.stop()
        }
    }

    private func finished(_ gen: Int) {
        guard gen == generation else { return }
        if !queue.isEmpty {
            let next = queue.removeFirst()
            let waited = Date().timeIntervalSince(next.queued)
            start(next.buffer, window: max(0.6, next.window - waited), boost: next.boost)
        } else {
            setSpeaking(false)
        }
    }

    func pause() {
        if !paused { pausedAt = Date() }
        paused = true
        if speaking, engine.isRunning { voices[active].node.pause() }
        voices[1 - active].node.stop()
    }

    func resume() {
        // The video stood still too, so the time to the next sentence is what it was.
        if let p = pausedAt { deadline = deadline.addingTimeInterval(Date().timeIntervalSince(p)) }
        pausedAt = nil
        paused = false
        guard speaking else { return }
        // Playing a node of a stopped engine throws; a lost engine drops the phrase and the next one restarts it.
        if engine.isRunning { voices[active].node.play() } else { engineLost("resume") }
    }

    func stop() {
        generation += 1
        rampToken += 1
        queue.removeAll()
        for v in voices {
            v.token += 1
            v.node.stop()
        }
        setSpeaking(false)
    }

    private func setSpeaking(_ on: Bool) {
        guard speaking != on else { return }
        speaking = on
        onSpeakingChanged?(on)
    }
}
