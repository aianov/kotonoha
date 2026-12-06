import Foundation

enum J {
    static func dict(_ v: Any?) -> [String: Any]? { v as? [String: Any] }
    static func array(_ v: Any?) -> [Any] { v as? [Any] ?? [] }

    static func at(_ v: Any?, _ path: String...) -> Any? {
        var cur = v
        for key in path { cur = dict(cur)?[key] }
        return cur
    }

    static func str(_ v: Any?, _ key: String) -> String? { dict(v)?[key] as? String }

    static func text(_ v: Any?) -> String? {
        guard let d = dict(v) else { return v as? String }
        if let s = d["simpleText"] as? String { return s }
        if let runs = d["runs"] as? [[String: Any]] { return runs.compactMap { $0["text"] as? String }.joined() }
        return nil
    }
}

/// Caption tracks through the YouTube iOS app client, whose caption URLs work without browser tokens.
enum JPInnerTube {
    struct CaptionTrackInfo: Hashable {
        var lang: String
        var kind: String
        var name: String
        var url: String
    }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 20
        return URLSession(configuration: c)
    }()

    static func captionTracks(_ videoID: String, hl: String = "ja", gl: String = "JP") async throws -> [CaptionTrackInfo] {
        let ua = "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)"
        let body: [String: Any] = [
            "videoId": videoID, "contentCheckOk": true, "racyCheckOk": true,
            "context": ["client": ["clientName": "IOS", "clientVersion": "20.10.4", "deviceMake": "Apple", "deviceModel": "iPhone16,2",
                                   "osName": "iPhone", "osVersion": "18.3.2.22D82", "hl": hl, "gl": gl]],
        ]
        var request = URLRequest(url: URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false")!)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(ua, forHTTPHeaderField: "User-Agent")
        request.setValue("5", forHTTPHeaderField: "X-Youtube-Client-Name")
        request.setValue("20.10.4", forHTTPHeaderField: "X-Youtube-Client-Version")
        let (data, _) = try await session.data(for: request)
        let json = try JSONSerialization.jsonObject(with: data)
        let tracks = J.array(J.at(json, "captions", "playerCaptionsTracklistRenderer", "captionTracks"))
        return tracks.compactMap { t in
            guard let url = J.str(t, "baseUrl"), let lang = J.str(t, "languageCode") else { return nil }
            return CaptionTrackInfo(lang: lang, kind: J.str(t, "kind") ?? "", name: J.text(J.dict(t)?["name"]) ?? "", url: url)
        }
    }

    struct Details {
        var title: String
        var views: String?
    }

    private static var detailsCache: [String: Details] = [:]

    /// Title and view count of a video through the same iOS client call, for screens whose own parser missed them.
    static func details(_ videoID: String) async -> Details? {
        if let hit = detailsCache[videoID] { return hit }
        let lang = await MainActor.run { StudyLanguages.selected }
        let body: [String: Any] = [
            "videoId": videoID,
            "context": ["client": ["clientName": "IOS", "clientVersion": "20.10.4", "deviceMake": "Apple", "deviceModel": "iPhone16,2",
                                   "osName": "iPhone", "osVersion": "18.3.2.22D82", "hl": lang.id, "gl": lang.region]],
        ]
        var request = URLRequest(url: URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false")!)
        request.httpMethod = "POST"
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await session.data(for: request),
              let json = try? JSONSerialization.jsonObject(with: data),
              let details = J.dict(J.at(json, "videoDetails")),
              let title = details["title"] as? String, !title.isEmpty else { return nil }
        var views: String?
        if let raw = details["viewCount"] as? String, let n = Int(raw) {
            let f = NumberFormatter()
            f.numberStyle = .decimal
            f.locale = Locale(identifier: "ru_RU")
            views = (f.string(from: NSNumber(value: n)) ?? raw) + " просмотров"
        }
        let d = Details(title: title, views: views)
        detailsCache[videoID] = d
        return d
    }

    static func captionCues(_ track: CaptionTrackInfo, translateTo: String? = nil) async throws -> [Cue] {
        guard var comps = URLComponents(string: track.url) else { return [] }
        var items = (comps.queryItems ?? []).filter { $0.name != "fmt" && $0.name != "tlang" }
        items.append(URLQueryItem(name: "fmt", value: "json3"))
        if let translateTo { items.append(URLQueryItem(name: "tlang", value: translateTo)) }
        comps.queryItems = items
        guard let url = comps.url else { return [] }
        let (data, _) = try await session.data(from: url)
        guard let json = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var cues: [Cue] = []
        for ev in J.array(J.dict(json)?["events"]) {
            guard let segs = J.dict(ev)?["segs"] as? [[String: Any]] else { continue }
            let text = segs.compactMap { $0["utf8"] as? String }.joined()
                .replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            let start = (J.dict(ev)?["tStartMs"] as? NSNumber)?.doubleValue ?? 0
            let dur = (J.dict(ev)?["dDurationMs"] as? NSNumber)?.doubleValue ?? 0
            cues.append(Cue(id: cues.count, start: start / 1000, end: max(start + dur, start + 300) / 1000, text: text))
        }
        return cues
    }
}
