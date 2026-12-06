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
        VoiceInfo(id: "ru-RU-DariyaNeural", title: "Дарья", lang: "ru-RU"),
    ]

    private static let token = "6A5AA1D4EAFF4E9FB37E23D68491D6F4"
    private static let chromium = "143.0.3650.75"
    private var cache: [String: Data] = [:]
    private var order: [String] = []
    private var inflight: [String: Task<Data?, Never>] = [:]

    /// Three persistent connections. The service streams audio at about real time per connection, so
    /// throughput comes from lanes, and a kept connection skips the handshake on every phrase. More than three
    /// at once gets connections reset.
    private static let laneCount = 3
    private var sockets: [URLSessionWebSocketTask?] = Array(repeating: nil, count: laneCount)
    private var lastUse: [Date] = Array(repeating: .distantPast, count: laneCount)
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

    private func synthesizeLimited(_ text: String, voice: String, rate: Int, pitch: Int, due: Double, epoch tag: Int?) async -> Data? {
        guard let lane = await acquireLane(due: due, epoch: tag) else { return nil }
        defer { releaseLane(lane) }
        let started = Date()
        var reason = "нет ответа"
        var fresh = 0
        while fresh < 2 {
            if stale(due: due, epoch: tag) { return nil }
            let reused = sockets[lane] != nil && Date().timeIntervalSince(lastUse[lane]) <= Self.maxIdle
            if !reused {
                sockets[lane]?.cancel(with: .normalClosure, reason: nil)
                sockets[lane] = await Self.connect()
                fresh += 1
            }
            guard let socket = sockets[lane] else { reason = "не открылось соединение"; continue }
            switch await Self.request(text, voice: voice, rate: rate, pitch: pitch, on: socket) {
            case .success(let data):
                lastUse[lane] = Date()
                let seconds = Date().timeIntervalSince(started)
                VoiceLog.write("tts ok lane=\(lane) \(String(format: "%.1f", seconds))s chars=\(text.count) fresh=\(fresh)")
                await MainActor.run { VoiceHealth.shared.synthesized(seconds: seconds) }
                return data
            case .failure(let error):
                reason = error.localizedDescription
                if (error as NSError).code == 54 || (error as? URLError)?.code == .networkConnectionLost {
                    narrowUntil = Date().addingTimeInterval(60)
                }
                sockets[lane]?.cancel(with: .normalClosure, reason: nil)
                sockets[lane] = nil
                VoiceLog.write("tts fail lane=\(lane) reused=\(reused) \(reason)")
                // A reused connection that was reset costs nothing to replace; a fresh one that failed gets a breath.
                if !reused { try? await Task.sleep(for: .milliseconds(250)) }
            }
        }
        let why = reason
        await MainActor.run { VoiceHealth.shared.failed(why) }
        return nil
    }

    /// Speech for the text. `due` orders the queue (sooner first) and `epoch` lets the dub drop phrases that
    /// stopped mattering after a seek; word pronunciations pass neither and are served first.
    func audio(_ text: String, voice: String, rate: Int, pitch: Int, due: Double = -1, epoch: Int? = nil) async -> Data? {
        let key = "\(voice)|\(rate)|\(pitch)|\(text)"
        if let hit = cache[key] { return hit }
        if let running = inflight[key] { return await running.value }
        let task = Task<Data?, Never> { await self.synthesizeLimited(text, voice: voice, rate: rate, pitch: pitch, due: due, epoch: epoch) }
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
    private static func request(_ text: String, voice: String, rate: Int, pitch: Int, on socket: URLSessionWebSocketTask) async -> Result<Data, Error> {
        let id = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let lang = String(voice.prefix(5))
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
                let incoming = try await withTimeout(first ? 5 : 7) { try await socket.receive() }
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
