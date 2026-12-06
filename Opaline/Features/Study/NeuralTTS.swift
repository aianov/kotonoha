import Foundation

/// Neural voices of Microsoft Edge "Read aloud": free, natural prosody, returns MP3.
/// Speaks the same websocket protocol as the browser.
actor NeuralTTS {
    static let shared = NeuralTTS()

    struct VoiceInfo: Identifiable, Hashable {
        var id: String
        var title: String
        var lang: String
    }

    static let russianVoices: [VoiceInfo] = [
        VoiceInfo(id: "ru-RU-SvetlanaNeural", title: "Светлана", lang: "ru-RU"),
        VoiceInfo(id: "ru-RU-DmitryNeural", title: "Дмитрий", lang: "ru-RU"),
        VoiceInfo(id: "en-US-EmmaMultilingualNeural", title: "Эмма, мультиязычная", lang: "ru-RU"),
        VoiceInfo(id: "en-US-AvaMultilingualNeural", title: "Ава, мультиязычная", lang: "ru-RU"),
        VoiceInfo(id: "en-US-AndrewMultilingualNeural", title: "Эндрю, мультиязычный", lang: "ru-RU"),
        VoiceInfo(id: "en-US-BrianMultilingualNeural", title: "Брайан, мультиязычный", lang: "ru-RU"),
    ]

    /// Neural voices that read many languages, Russian included. Since December 2026 the service drops or stalls
    /// whole voices for hours (the Russian ones among them), so a phrase goes to the next healthy voice instead
    /// of falling back to the robotic on device one.
    static let multilingual = ["en-US-EmmaMultilingualNeural", "en-US-AvaMultilingualNeural", "en-US-AndrewMultilingualNeural", "en-US-BrianMultilingualNeural"]

    private static let female: Set<String> = [
        "ru-RU-SvetlanaNeural", "en-US-EmmaMultilingualNeural", "en-US-AvaMultilingualNeural", "ja-JP-NanamiNeural",
        "ko-KR-SunHiNeural", "en-US-AriaNeural", "en-GB-SoniaNeural",
    ]

    /// Language of the text a voice reads: a multilingual voice picked for the dub reads Russian.
    static func textLanguage(of voice: String) -> String {
        voice == auto || multilingual.contains(voice) ? "ru-RU" : String(voice.prefix(5))
    }

    /// Voices to try for a phrase, the chosen one first: other voices of the text's language, then multilingual
    /// ones, a voice of the same gender before the others so a stand in sounds close.
    static func chain(for voice: String, lang: String) -> [String] {
        var known = russianVoices.map(\.id).filter { !multilingual.contains($0) }
        for l in StudyLanguages.all { known += l.voices.map(\.id) }
        let others = (known.filter { $0.hasPrefix(lang) } + multilingual).filter { $0 != voice }
        var unique: [String] = []
        for v in others where !unique.contains(v) { unique.append(v) }
        let wantsFemale = female.contains(voice)
        let sorted = unique.enumerated().sorted { a, b in
            let fa = female.contains(a.element) == wantsFemale, fb = female.contains(b.element) == wantsFemale
            return fa != fb ? fa : a.offset < b.offset
        }.map(\.element)
        return [voice] + sorted
    }

    /// «Авто»: the dub takes whichever voice is answering best right now, female ones first.
    static let auto = "auto"
    static let autoOrder = [
        "ru-RU-SvetlanaNeural", "en-US-EmmaMultilingualNeural", "en-US-AvaMultilingualNeural",
        "ru-RU-DmitryNeural", "en-US-AndrewMultilingualNeural", "en-US-BrianMultilingualNeural",
    ]

    static func title(of voice: String) -> String {
        if voice == auto { return "Авто" }
        var all = russianVoices
        for l in StudyLanguages.all { all += l.voices }
        return all.first { $0.id == voice }?.title.components(separatedBy: ",").first ?? voice
    }

    /// What the app knows about a voice: how often it failed lately, until when it rests, how fast it reads.
    /// Kept across launches, so a voice the service broke for the day is not the first one tried after a restart.
    private struct Health: Codable {
        var strikes = 0
        var restUntil: TimeInterval = 0
        /// Seconds per ten characters, smoothed.
        var pace: Double?
        var lastProbe: TimeInterval = 0
    }

    private static let healthKey = "voiceHealth"
    private var health: [String: Health] = NeuralTTS.loadHealth()

    private static func loadHealth() -> [String: Health] {
        guard let data = UserDefaults.standard.data(forKey: healthKey),
              var stored = try? JSONDecoder().decode([String: Health].self, from: data) else { return [:] }
        // Failures older than half an hour are forgiven: the service changes its mind often.
        let now = Date().timeIntervalSince1970
        for (k, h) in stored where h.strikes > 0 && h.restUntil < now - 1800 { stored[k]?.strikes = 0 }
        return stored
    }

    private func saveHealth() {
        if let data = try? JSONEncoder().encode(health) { UserDefaults.standard.set(data, forKey: Self.healthKey) }
    }

    private func isHealthy(_ voice: String) -> Bool { (health[voice]?.strikes ?? 0) == 0 }

    private func strike(_ voice: String) {
        var h = health[voice] ?? Health()
        // Both connections often see the same outage at once; that is one failure, not two.
        let now = Date().timeIntervalSince1970
        if h.strikes > 0, h.restUntil - now > min(600.0, 60 * pow(2, Double(h.strikes - 1))) - 10 { return }
        h.strikes += 1
        let seconds = min(600.0, 60 * pow(2, Double(h.strikes - 1)))
        h.restUntil = Date().timeIntervalSince1970 + seconds
        health[voice] = h
        saveHealth()
        VoiceLog.write("voice rest \(voice) \(Int(seconds))s")
    }

    /// A good answer: the voice is healthy again and its reading pace is remembered.
    private func record(_ voice: String, seconds: Double, chars: Int) {
        var h = health[voice] ?? Health()
        let pace = seconds / Double(max(chars, 10)) * 10
        h.pace = h.pace.map { $0 * 0.7 + pace * 0.3 } ?? pace
        let wasSick = h.strikes > 0
        h.strikes = 0
        h.restUntil = 0
        health[voice] = h
        if wasSick { VoiceLog.write("voice back \(voice)") }
        saveHealth()
    }

    /// Order to try voices for a phrase. Healthy ones first (in «Авто» the quickest of them leads), then ones whose
    /// rest is over, and resting ones only when nothing else is left.
    private func plan(for voice: String, lang: String) -> [String] {
        let chain = voice == Self.auto ? Self.autoOrder : Self.chain(for: voice, lang: lang)
        let now = Date().timeIntervalSince1970
        var good = chain.filter(isHealthy)
        if voice == Self.auto {
            let rank = Dictionary(uniqueKeysWithValues: chain.enumerated().map { ($1, $0) })
            // Pace decides, with a small nudge towards the usual order so equal voices do not swap every phrase.
            // A voice never heard from yet ranks behind one known to work.
            func score(_ v: String) -> Double { (health[v]?.pace ?? 2.5) + Double(rank[v] ?? 0) * 0.08 }
            good.sort { score($0) < score($1) }
        }
        let rested = chain.filter { !isHealthy($0) && (health[$0]?.restUntil ?? 0) <= now }
        let resting = chain.filter { !isHealthy($0) && (health[$0]?.restUntil ?? 0) > now }
        return good + rested + resting
    }

    private static func probeText(_ lang: String) -> String {
        switch lang.prefix(2) {
        case "ja": return "はい。"
        case "ko": return "네."
        case "en": return "Okay."
        default: return "Хорошо."
        }
    }

    /// When a better voice of the plan is out of its rest, it gets a quiet check on an idle connection, so a live
    /// phrase never pays for finding out whether it is back.
    private func probeIfIdle(plan: [String], used: String, lang: String) async {
        guard busy == 0, waiters.isEmpty else { return }
        let now = Date().timeIntervalSince1970
        guard let candidate = plan.prefix(while: { $0 != used }).first(where: { v in
            guard let h = health[v], h.strikes > 0 else { return false }
            return h.restUntil <= now && now - h.lastProbe > 45
        }) else { return }
        health[candidate]?.lastProbe = now
        guard busy < allowed, let lane = freeLanes.popLast() else { return }
        busy += 1
        defer { releaseLane(lane) }
        VoiceLog.write("voice probe \(candidate)")
        if case .failure = await attempt(Self.probeText(lang), voice: candidate, lang: lang, rate: 0, pitch: 0, lane: lane, due: .infinity, epoch: nil) {
            strike(candidate)
        }
    }

    private static let token = "6A5AA1D4EAFF4E9FB37E23D68491D6F4"
    private static let chromium = "143.0.3650.75"
    private var cache: [String: Data] = [:]
    private var order: [String] = []
    private var inflight: [String: Task<Data?, Never>] = [:]

    /// Three persistent connections plus the backup slot. Each phrase takes the service anywhere from 1.5 to 9 s,
    /// so throughput comes from lanes, and a kept connection skips the handshake. Four at once from one address
    /// held fine in December 2026; after a reset the dub drops to two for a minute.
    private static let laneCount = 3
    /// One more slot past the regular lanes serves only the backup request of an urgent phrase.
    private static var hedgeLane: Int { laneCount }
    private var hedging = false
    private var sockets: [URLSessionWebSocketTask?] = Array(repeating: nil, count: laneCount + 1)
    private var lastUse: [Date] = Array(repeating: .distantPast, count: laneCount + 1)
    private var freeLanes: [Int] = Array(0..<laneCount)

    /// A phrase waiting for a connection. Dub phrases carry the video time they are due and an epoch; a seek
    /// or a new video starts a new epoch, and phrases already behind the playhead are useless.
    private struct Waiter {
        var due: Double
        var epoch: Int?
        var continuation: CheckedContinuation<Int?, Never>
    }
    private var waiters: [Waiter] = []
    private var epoch = 0
    private var playhead = -Double.infinity

    /// Called by the dub on every new chunk: queued phrases of an older epoch or already behind are dropped.
    func dubPosition(epoch: Int, time: Double) {
        self.epoch = max(self.epoch, epoch)
        playhead = time
        dropStale()
    }

    private func stale(due: Double, epoch tag: Int?) -> Bool {
        guard let tag else { return false }
        return tag < epoch || due < playhead - 0.5
    }

    private func dropStale() {
        var kept: [Waiter] = []
        for w in waiters {
            if stale(due: w.due, epoch: w.epoch) { w.continuation.resume(returning: nil) } else { kept.append(w) }
        }
        waiters = kept
    }

    /// The service allows only a few connections per address and resets the rest; another device on the same
    /// network counts too. After a reset the dub works with two connections for a minute.
    private var busy = 0
    private var narrowUntil = Date.distantPast
    private var allowed: Int { Date() < narrowUntil ? 2 : Self.laneCount }

    private func acquireLane(due: Double, epoch tag: Int?) async -> Int? {
        if let tag { epoch = max(epoch, tag) }
        if stale(due: due, epoch: tag) { return nil }
        if busy < allowed, let lane = freeLanes.popLast() {
            busy += 1
            return lane
        }
        return await withCheckedContinuation { waiters.append(Waiter(due: due, epoch: tag, continuation: $0)) }
    }

    private func releaseLane(_ lane: Int) {
        busy -= 1
        freeLanes.append(lane)
        serveWaiters()
    }

    /// Free connections go to the most urgent phrases still worth saying.
    private func serveWaiters() {
        dropStale()
        while busy < allowed, !waiters.isEmpty, let lane = freeLanes.popLast() {
            let i = waiters.indices.min { waiters[$0].due < waiters[$1].due }!
            busy += 1
            waiters.remove(at: i).continuation.resume(returning: lane)
        }
    }

    /// Opens the free connections ahead of the first phrase, so it does not pay for the handshake.
    func warmUp() async {
        await withTaskGroup(of: (Int, URLSessionWebSocketTask?).self) { group in
            for lane in freeLanes where sockets[lane] == nil {
                group.addTask { (lane, await Self.connect()) }
            }
            for await (lane, socket) in group {
                if sockets[lane] == nil, let socket {
                    sockets[lane] = socket
                    lastUse[lane] = Date()
                } else {
                    socket?.cancel(with: .normalClosure, reason: nil)
                }
            }
        }
    }

    /// The service closes a connection that sat idle for a while; past this it is cheaper to open a new one
    /// than to find out by a reset.
    private static let maxIdle: TimeInterval = 8

    /// Tries the voices of the plan in turn on one connection slot until one reads the phrase.
    private func synthesizeLimited(_ text: String, voice: String, rate: Int, pitch: Int, due: Double, epoch tag: Int?) async -> Data? {
        guard let lane = await acquireLane(due: due, epoch: tag) else { return nil }
        let lang = Self.textLanguage(of: voice)
        let order = plan(for: voice, lang: lang)
        var reason = "нет ответа"
        var result: Data?
        var used: String?
        loop: for candidate in order {
            if stale(due: due, epoch: tag) { break }
            switch await attempt(text, voice: candidate, lang: lang, rate: rate, pitch: pitch, lane: lane, due: due, epoch: tag) {
            case .success(let data):
                if candidate != order.first { VoiceLog.write("voice stand in \(candidate) for \(voice)") }
                result = data
                used = candidate
                break loop
            case .failure(let why):
                reason = why
                strike(candidate)
            case .stale:
                break loop
            }
        }
        releaseLane(lane)
        if let used {
            let title = Self.title(of: used)
            await MainActor.run { VoiceHealth.shared.voice = title }
            await probeIfIdle(plan: order, used: used, lang: lang)
        } else if !stale(due: due, epoch: tag) {
            let why = reason
            await MainActor.run { VoiceHealth.shared.failed(why) }
        }
        return result
    }

    /// The service answers the same phrase in 1.5 s one time and 9 s the next. An urgent dub phrase that has not
    /// arrived after a moment gets a second request on the spare slot, and whichever comes first is used.
    private func hedged(_ text: String, voice: String, rate: Int, pitch: Int, due: Double, epoch tag: Int?) async -> Data? {
        guard due >= 0, tag != nil else {
            return await synthesizeLimited(text, voice: voice, rate: rate, pitch: pitch, due: due, epoch: tag)
        }
        return await withCheckedContinuation { (continuation: CheckedContinuation<Data?, Never>) in
            let race = FirstAnswer(continuation, expected: 2)
            Task { race.offer(await self.synthesizeLimited(text, voice: voice, rate: rate, pitch: pitch, due: due, epoch: tag)) }
            Task {
                try? await Task.sleep(for: .milliseconds(2500))
                guard !race.isDone, await self.claimHedge(due: due, epoch: tag) else { race.offer(nil); return }
                let data = await self.synthesizeHedge(text, voice: voice, rate: rate, pitch: pitch, due: due, epoch: tag)
                if data != nil { VoiceLog.write("tts backup won chars=\(text.count)") }
                race.offer(data)
            }
        }
    }

    /// Only a phrase due within a few seconds earns a backup, one at a time.
    private func claimHedge(due: Double, epoch tag: Int?) -> Bool {
        guard !hedging, !stale(due: due, epoch: tag), due - playhead < 8 else { return false }
        hedging = true
        return true
    }

    private func synthesizeHedge(_ text: String, voice: String, rate: Int, pitch: Int, due: Double, epoch tag: Int?) async -> Data? {
        defer { hedging = false }
        let lang = Self.textLanguage(of: voice)
        for candidate in plan(for: voice, lang: lang).prefix(2) {
            if stale(due: due, epoch: tag) { return nil }
            switch await attempt(text, voice: candidate, lang: lang, rate: rate, pitch: pitch, lane: Self.hedgeLane, due: due, epoch: tag) {
            case .success(let data): return data
            case .failure: strike(candidate)
            case .stale: return nil
            }
        }
        return nil
    }

    private enum Attempt { case success(Data), failure(String), stale }

    /// One voice on one lane: a kept connection that was reset gets one fresh retry; a fresh one that fails means
    /// the voice is unwell right now.
    private func attempt(_ text: String, voice: String, lang: String, rate: Int, pitch: Int, lane: Int, due: Double, epoch tag: Int?) async -> Attempt {
        let started = Date()
        var reason = "нет ответа"
        var fresh = 0
        while fresh < 1 {
            if stale(due: due, epoch: tag) { return .stale }
            let reused = sockets[lane] != nil && Date().timeIntervalSince(lastUse[lane]) <= Self.maxIdle
            if !reused {
                sockets[lane]?.cancel(with: .normalClosure, reason: nil)
                sockets[lane] = await Self.connect()
                fresh += 1
            }
            guard let socket = sockets[lane] else { reason = "не открылось соединение"; continue }
            switch await Self.request(text, voice: voice, lang: lang, rate: rate, pitch: pitch, on: socket) {
            case .success(let data):
                lastUse[lane] = Date()
                let seconds = Date().timeIntervalSince(started)
                VoiceLog.write("tts ok lane=\(lane) \(String(format: "%.1f", seconds))s chars=\(text.count) fresh=\(fresh) voice=\(voice)")
                // A stalled voice never gets here: it is cut off by the audio start timeout in request.
                record(voice, seconds: seconds, chars: text.count)
                await MainActor.run { VoiceHealth.shared.synthesized(seconds: seconds) }
                return .success(data)
            case .failure(let error):
                reason = error.localizedDescription
                if (error as NSError).code == 54 || (error as? URLError)?.code == .networkConnectionLost {
                    narrowUntil = Date().addingTimeInterval(60)
                }
                sockets[lane]?.cancel(with: .normalClosure, reason: nil)
                sockets[lane] = nil
                VoiceLog.write("tts fail lane=\(lane) reused=\(reused) voice=\(voice) \(reason)")
            }
        }
        return .failure(reason)
    }

    /// Speech for the text. `due` orders the queue (sooner first) and `epoch` lets the dub drop phrases that
    /// stopped mattering after a seek; word pronunciations pass neither and are served first.
    func audio(_ text: String, voice: String, rate: Int, pitch: Int, due: Double = -1, epoch: Int? = nil) async -> Data? {
        let key = "\(voice)|\(rate)|\(pitch)|\(text)"
        if let hit = cache[key] { return hit }
        if let running = inflight[key] { return await running.value }
        let task = Task<Data?, Never> { await self.hedged(text, voice: voice, rate: rate, pitch: pitch, due: due, epoch: epoch) }
        inflight[key] = task
        let data = await task.value
        inflight[key] = nil
        if let data {
            cache[key] = data
            order.append(key)
            if order.count > 120 { cache[order.removeFirst()] = nil }
        }
        return data
    }

    private static func secMSGEC() -> String {
        EdgeToken.make(unixTime: Date().timeIntervalSince1970, clientToken: token)
    }

    private static func timestamp() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "EEE MMM dd yyyy HH:mm:ss 'GMT+0000 (Coordinated Universal Time)'"
        return f.string(from: Date())
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "'", with: "&apos;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// Opens a connection and sends the audio format once; phrases then go over it one after another.
    private static func connect() async -> URLSessionWebSocketTask? {
        let connection = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        var comps = URLComponents(string: "wss://speech.platform.bing.com/consumer/speech/synthesize/readaloud/edge/v1")!
        comps.queryItems = [
            URLQueryItem(name: "TrustedClientToken", value: token),
            URLQueryItem(name: "Sec-MS-GEC", value: secMSGEC()),
            URLQueryItem(name: "Sec-MS-GEC-Version", value: "2-\(chromium)"),
            URLQueryItem(name: "ConnectionId", value: connection),
        ]
        guard let url = comps.url else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        let major = chromium.split(separator: ".").first ?? "143"
        request.setValue("chrome-extension://jdiccldimpdaibmpdkjnbmckianbfold", forHTTPHeaderField: "Origin")
        request.setValue("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/\(major).0.0.0 Safari/537.36 Edg/\(major).0.0.0", forHTTPHeaderField: "User-Agent")
        request.setValue("no-cache", forHTTPHeaderField: "Pragma")
        let muid = (0..<16).map { _ in String(format: "%02X", UInt8.random(in: 0...255)) }.joined()
        request.setValue("muid=\(muid);", forHTTPHeaderField: "Cookie")
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        let socket = URLSession.shared.webSocketTask(with: request)
        socket.resume()
        let config = "X-Timestamp:\(timestamp())\r\nContent-Type:application/json; charset=utf-8\r\nPath:speech.config\r\n\r\n"
            + "{\"context\":{\"synthesis\":{\"audio\":{\"metadataoptions\":{\"sentenceBoundaryEnabled\":\"false\",\"wordBoundaryEnabled\":\"false\"},\"outputFormat\":\"audio-24khz-48kbitrate-mono-mp3\"}}}}\r\n"
        do {
            try await socket.send(.string(config))
            return socket
        } catch {
            socket.cancel(with: .normalClosure, reason: nil)
            return nil
        }
    }

    /// One phrase over an open connection, read until the service says the turn ended.
    /// `lang` is the language of the text, which a multilingual stand in voice reads instead of its own.
    private static func request(_ text: String, voice: String, lang: String, rate: Int, pitch: Int, on socket: URLSessionWebSocketTask) async -> Result<Data, Error> {
        let id = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let ssml = "<speak version='1.0' xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='\(lang)'><voice name='\(voice)'>"
            + "<prosody pitch='\(pitch >= 0 ? "+" : "")\(pitch)Hz' rate='\(rate >= 0 ? "+" : "")\(rate)%' volume='+0%'>\(escape(text))</prosody></voice></speak>"
        let message = "X-RequestId:\(id)\r\nContent-Type:application/ssml+xml\r\nX-Timestamp:\(timestamp())Z\r\nPath:ssml\r\n\r\n" + ssml
        do {
            try await socket.send(.string(message))
            var audio = Data()
            var first = true
            while true {
                // A healthy service answers within a fraction of a second; waiting long on a dead one only
                // delays the retry.
                // A stalled voice sends turn.start and then nothing: audio has to start within a few seconds.
                let incoming = try await withTimeout(first ? 5 : (audio.isEmpty ? 4 : 7)) { try await socket.receive() }
                first = false
                switch incoming {
                case .string(let s):
                    if s.contains("Path:turn.end") {
                        if audio.isEmpty { return .failure(URLError(.zeroByteResource)) }
                        return .success(audio)
                    }
                case .data(let d):
                    guard d.count > 2 else { continue }
                    let headerLength = Int(d[0]) << 8 | Int(d[1])
                    guard d.count >= 2 + headerLength else { continue }
                    let header = String(decoding: d[2..<(2 + headerLength)], as: UTF8.self)
                    if header.contains("Path:audio") { audio.append(d[(2 + headerLength)...]) }
                @unknown default:
                    break
                }
            }
        } catch {
            return .failure(error)
        }
    }

    private static func withTimeout<T: Sendable>(_ seconds: Double, _ op: @escaping @Sendable () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await op() }
            group.addTask {
                try await Task.sleep(for: .seconds(seconds))
                throw URLError(.timedOut)
            }
            let result = try await group.next()!
            group.cancelAll()
            return result
        }
    }
}

/// Resumes with the first audio that arrives, or with nothing once every runner has given up.
private final class FirstAnswer: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Data?, Never>?
    private var remaining: Int

    init(_ continuation: CheckedContinuation<Data?, Never>, expected: Int) {
        self.continuation = continuation
        remaining = expected
    }

    var isDone: Bool {
        lock.lock()
        defer { lock.unlock() }
        return continuation == nil
    }

    func offer(_ data: Data?) {
        lock.lock()
        remaining -= 1
        var resume: CheckedContinuation<Data?, Never>?
        if continuation != nil, data != nil || remaining == 0 {
            resume = continuation
            continuation = nil
        }
        lock.unlock()
        resume?.resume(returning: data)
    }
}
