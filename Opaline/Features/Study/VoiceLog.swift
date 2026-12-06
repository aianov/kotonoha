import Foundation

/// A short rolling log of the voice pipeline in Caches, readable from a development Mac with devicectl, so
/// a phone that falls back to the Apple voice can be diagnosed without a debugger.
enum VoiceLog {
    private static let queue = DispatchQueue(label: "voice.log")
    private static let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("voice-log.txt")
    private static var lines: [String] = []

    static func write(_ line: String) {
        let stamp = Date().formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).second(.twoDigits))
        queue.async {
            if lines.isEmpty, let old = try? String(contentsOf: url, encoding: .utf8) {
                lines = old.split(separator: "\n").suffix(300).map(String.init)
            }
            lines.append("\(stamp) \(line)")
            if lines.count > 400 { lines.removeFirst(lines.count - 300) }
            try? lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        }
        #if DEBUG
        NSLog("KTVOICE %@", line)
        #endif
    }
}

/// What the dub is speaking with right now, for the status line in the voice panel.
@MainActor
final class VoiceHealth: ObservableObject {
    static let shared = VoiceHealth()

    enum Source: Equatable {
        case idle
        case live
        case fallback
        case offline(String)
    }

    @Published private(set) var source: Source = .idle
    @Published private(set) var lastLatency: Double?
    /// Name of the live voice that read the last phrase; a stand in shows up here when the chosen one is down.
    @Published var voice: String?
    private var failures = 0

    func spoke(live: Bool) {
        if live {
            source = .live
        } else if case .offline = source {
        } else {
            source = .fallback
        }
    }

    func synthesized(seconds: Double) {
        failures = 0
        lastLatency = seconds
        if case .offline = source { source = .fallback }
    }

    func failed(_ reason: String) {
        failures += 1
        if failures >= 3 { source = .offline(reason) }
    }

    func reset() {
        source = .idle
    }
}
