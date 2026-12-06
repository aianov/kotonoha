import AVFoundation

/// Voices for the study layer: neural Microsoft voices when online, Apple voices as the fallback.
/// Playback mixes with the video; the video can be ducked while the voice talks.
@MainActor
final class Speech: NSObject, ObservableObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    static let shared = Speech()

    @Published private(set) var speaking = false
    private let synth = AVSpeechSynthesizer()
    private var audioPlayer: AVAudioPlayer?
    private var continuation: CheckedContinuation<Void, Never>?
    private var token = 0
    /// Called with true when a voice starts and false when it ends, so the video can duck.
    var onSpeakingChanged: ((Bool) -> Void)?

    override init() {
        super.init()
        synth.delegate = self
    }

    private var defaults: UserDefaults { .standard }
    private var neural: Bool { (defaults.string(forKey: Settings.voiceEngine) ?? "neural") == "neural" }
    private var voiceVolume: Float { Float(defaults.object(forKey: Settings.voiceVolume) as? Double ?? 1) }

    /// Speed sliders store 0.25 to 0.65 like Apple's rate; neural voices take a percent around zero.
    private func neuralRate(_ appleRate: Double) -> Int { Int(((appleRate - 0.5) * 180).rounded()) }

    /// Says a word or a line in the language it is written in.
    func speakOriginal(_ text: String, slow: Bool = false, language: (any StudyLanguage)? = nil) {
        let lang = language ?? StudyLanguages.detect(text) ?? StudyLanguages.selected
        let rate = defaults.object(forKey: Settings.jaRateKey) as? Double ?? 0.45
        Task {
            if neural {
                let percent = neuralRate(rate) - (slow ? 30 : 0)
                if let data = await NeuralTTS.shared.audio(text, voice: lang.selectedVoice, rate: percent, pitch: 0) {
                    await play(data)
                    return
                }
            }
            await speakApple(text, language: lang.speechLocale, rate: Float(slow ? rate * 0.7 : rate))
        }
    }

    /// Speaks the Russian line. With `fitting` set, the voice speeds up a little when the text would
    /// not fit into that many seconds, so the dub keeps up with the video without stopping it.
    func speakRussian(_ text: String, fitting seconds: Double? = nil) async {
        let rate = defaults.object(forKey: Settings.ruRateKey) as? Double ?? 0.52
        var boost = 0
        if let seconds, seconds > 0.4 {
            let needed = Double(text.count) / 14.5
            if needed > seconds * 0.92 { boost = min(DubEngine.maxSynthesisBoost, Int(((needed / seconds) - 1) * 100) + 5) }
        }
        if neural {
            let voice = defaults.string(forKey: Settings.voiceName) ?? "ru-RU-SvetlanaNeural"
            let pitch = Int(defaults.double(forKey: Settings.voicePitch))
            if let data = await NeuralTTS.shared.audio(text, voice: voice, rate: neuralRate(rate) + boost, pitch: pitch) {
                await play(data)
                return
            }
        }
        await speakApple(text, language: "ru-RU", rate: Float(min(0.65, rate * (1 + Double(boost) / 200))))
    }

    /// Warms the cache so the next line starts without a network pause.
    func prefetchRussian(_ texts: [String]) {
        guard neural else { return }
        let rate = neuralRate(defaults.object(forKey: Settings.ruRateKey) as? Double ?? 0.52)
        let voice = defaults.string(forKey: Settings.voiceName) ?? "ru-RU-SvetlanaNeural"
        let pitch = Int(defaults.double(forKey: Settings.voicePitch))
        for t in texts { Task.detached { _ = await NeuralTTS.shared.audio(t, voice: voice, rate: rate, pitch: pitch) } }
    }

    private let renderer = AVSpeechSynthesizer()

    /// Renders Russian speech with the on device voice into one buffer, much faster than real time.
    /// Used when the neural voice is not ready in time, so no chunk goes unspoken.
    func renderRussian(_ text: String) async -> AVAudioPCMBuffer? {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Self.bestVoice("ru-RU")
        utterance.rate = 0.56
        let parts: [AVAudioPCMBuffer] = await withCheckedContinuation { (c: CheckedContinuation<[AVAudioPCMBuffer], Never>) in
            var collected: [AVAudioPCMBuffer] = []
            var done = false
            renderer.write(utterance) { buffer in
                guard !done else { return }
                guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 else {
                    done = true
                    c.resume(returning: collected)
                    return
                }
                collected.append(pcm)
            }
        }
        guard let first = parts.first else { return nil }
        let total = parts.reduce(0) { $0 + $1.frameLength }
        guard let joined = AVAudioPCMBuffer(pcmFormat: first.format, frameCapacity: total) else { return nil }
        for part in parts {
            let n = Int(part.frameLength)
            let channels = Int(first.format.channelCount)
            for ch in 0..<channels {
                if let dst = joined.floatChannelData?[ch], let src = part.floatChannelData?[ch] {
                    (dst + Int(joined.frameLength)).update(from: src, count: n)
                } else if let dst = joined.int16ChannelData?[ch], let src = part.int16ChannelData?[ch] {
                    (dst + Int(joined.frameLength)).update(from: src, count: n)
                }
            }
            joined.frameLength += part.frameLength
        }
        return DubEngine.normalize(joined)
    }

    func stop() {
        token += 1
        audioPlayer?.stop()
        audioPlayer = nil
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        finish()
    }

    private func play(_ data: Data) async {
        stop()
        guard let p = try? AVAudioPlayer(data: data) else { return }
        p.delegate = self
        p.volume = voiceVolume
        p.prepareToPlay()
        audioPlayer = p
        setSpeaking(true)
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            continuation = c
            if !p.play() { finish() }
        }
    }

    private func speakApple(_ text: String, language: String, rate: Float) async {
        stop()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Self.bestVoice(language)
        utterance.rate = rate
        utterance.volume = voiceVolume
        utterance.postUtteranceDelay = 0.05
        setSpeaking(true)
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            continuation = c
            synth.speak(utterance)
        }
    }

    private func setSpeaking(_ on: Bool) {
        guard speaking != on else { return }
        speaking = on
        onSpeakingChanged?(on)
    }

    private func finish() {
        setSpeaking(false)
        continuation?.resume()
        continuation = nil
    }

    private static var voiceCache: [String: AVSpeechSynthesisVoice] = [:]

    static func bestVoice(_ language: String) -> AVSpeechSynthesisVoice? {
        if let v = voiceCache[language] { return v }
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == language }
        let best = voices.max { a, b in a.quality.rawValue < b.quality.rawValue } ?? AVSpeechSynthesisVoice(language: language)
        voiceCache[language] = best
        return best
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finish() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finish() }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.finish() }
    }
}
