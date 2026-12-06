import Foundation
import Translation

enum TranslationEngine: String, CaseIterable, Identifiable {
    case google
    case apple
    var id: String { rawValue }
    var title: String {
        switch self {
        case .google: return "Google, онлайн"
        case .apple: return "Apple, на устройстве"
        }
    }
}

/// Translation of the study language into Russian through free sources only: the public Google Translate web
/// endpoint and Apple's on-device Translation framework, with an in-memory cache. The source language is
/// taken from the script of the text unless the caller names it.
@MainActor
final class Translator {
    static let shared = Translator()

    private var cache: [String: String] = [:]
    private var inflight: [String: Task<String?, Never>] = [:]
    private var appleSessions: [String: TranslationSession] = [:]

    var engine: TranslationEngine {
        TranslationEngine(rawValue: UserDefaults.standard.string(forKey: Settings.engineKey) ?? "") ?? .google
    }

    func cached(_ text: String) -> String? { cache[key(text)] }

    func translate(_ text: String, from source: String? = nil) async -> String? {
        let k = key(text)
        guard !k.isEmpty else { return nil }
        if let hit = cache[k] { return hit }
        if let running = inflight[k] { return await running.value }
        let task = Task<String?, Never> { [weak self] in
            guard let self else { return nil }
            let result = await self.translateBatch([k], from: source).first ?? nil
            return result
        }
        inflight[k] = task
        let result = await task.value
        inflight[k] = nil
        return result
    }

    /// Letters of a study language script (kana, kanji, Hangul) left in a text.
    nonisolated static func isForeignScript(_ u: Unicode.Scalar) -> Bool {
        switch u.value {
        case 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xAC00...0xD7A3, 0x1100...0x11FF, 0x3130...0x318F: return true
        default: return false
        }
    }

    /// True when the text reads as Russian: more Cyrillic than Latin and nothing of the original script left.
    nonisolated static func isRussian(_ s: String) -> Bool {
        var cyr = 0, lat = 0, jp = 0
        for u in s.unicodeScalars {
            if isForeignScript(u) {
                jp += 1
                continue
            }
            switch u.value {
            case 0x0400...0x04FF: cyr += 1
            case 0x41...0x5A, 0x61...0x7A: lat += 1
            default: break
            }
        }
        if jp > 0 { return false }
        if cyr == 0 { return lat == 0 }
        return lat <= cyr / 2
    }

    /// English to Russian, used to repair answers that came back in English and for dictionary glosses.
    func translateFromEnglish(_ texts: [String]) async -> [String?] {
        let keys = texts.map(key)
        var result: [String?] = keys.map { cache["en|" + $0] }
        let missing = Array(Set(keys.enumerated().filter { result[$0.offset] == nil && !$0.element.isEmpty }.map(\.element)))
        if !missing.isEmpty {
            let got = await google(missing, source: "en")
            for (k, v) in got where Self.isRussian(v) { cache["en|" + k] = v }
        }
        for (i, k) in keys.enumerated() where result[i] == nil { result[i] = cache["en|" + k] }
        return result
    }

    func translateBatch(_ texts: [String], from source: String? = nil) async -> [String?] {
        let keys = texts.map(key)
        var result: [String?] = keys.map { cache[$0] }
        let missing = Array(Set(keys.enumerated().filter { result[$0.offset] == nil && !$0.element.isEmpty }.map(\.element)))
        guard !missing.isEmpty else { return result }
        let source = source ?? missing.lazy.compactMap { StudyLanguages.detect($0)?.id }.first ?? StudyLanguages.selected.id
        var translated: [String: String] = [:]
        var rejected: [String: String] = [:]
        for k in missing { if let local = Interjections.russian(for: k, lang: source) { translated[k] = local } }
        let first: TranslationEngine = engine
        let order: [TranslationEngine] = first == .google ? [.google, .apple] : [.apple, .google]
        var left = missing.filter { translated[$0] == nil }
        for e in order where !left.isEmpty {
            let got: [String: String]
            switch e {
            case .google: got = await google(left, source: source)
            case .apple: got = await apple(left, source: source)
            }
            for (k, v) in got {
                if Self.isRussian(v) { translated[k] = v } else if rejected[k] == nil { rejected[k] = v }
            }
            left = left.filter { translated[$0] == nil }
        }
        // Answers that came back in English get one more pass English to Russian; leftovers with
        // Japanese in them try Google with automatic source detection.
        if !left.isEmpty {
            let english = left.filter { k in rejected[k].map { !$0.unicodeScalars.contains(where: Self.isForeignScript) } ?? false }
            if !english.isEmpty {
                let fixed = await translateFromEnglish(english.compactMap { rejected[$0] })
                for (k, v) in zip(english, fixed) { if let v { translated[k] = v } }
            }
            left = left.filter { translated[$0] == nil }
            if !left.isEmpty {
                let auto = await google(left, source: "auto")
                for (k, v) in auto where Self.isRussian(v) { translated[k] = v }
            }
        }
        for (k, v) in translated { cache[k] = v }
        if cache.count > 20000 { cache.removeAll() }
        for (i, k) in keys.enumerated() where result[i] == nil { result[i] = translated[k] }
        return result
    }

    private func key(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Google

    private func google(_ texts: [String], source: String) async -> [String: String] {
        var out: [String: String] = [:]
        var chunk: [String] = []
        var size = 0
        func flush() async {
            guard !chunk.isEmpty else { return }
            let got = await googleChunk(chunk, source: source)
            out.merge(got) { a, _ in a }
            chunk.removeAll()
            size = 0
        }
        for t in texts {
            if size + t.count > 3500 || chunk.count >= 40 { await flush() }
            chunk.append(t)
            size += t.count
        }
        await flush()
        return out
    }

    private func googleChunk(_ texts: [String], source: String) async -> [String: String] {
        guard let url = URL(string: "https://translate.googleapis.com/translate_a/t?client=gtx&sl=\(source)&tl=ru&format=text") else { return [:] }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/x-www-form-urlencoded;charset=utf-8", forHTTPHeaderField: "Content-Type")
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        request.httpBody = texts.map { "q=" + ($0.addingPercentEncoding(withAllowedCharacters: allowed) ?? "") }
            .joined(separator: "&").data(using: .utf8)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) else { return [:] }
        var values: [String] = []
        if let arr = json as? [Any] {
            for item in arr {
                if let s = item as? String { values.append(s) }
                else if let pair = item as? [Any], let s = pair.first as? String { values.append(s) }
            }
        } else if let s = json as? String {
            values = [s]
        }
        guard values.count == texts.count else { return [:] }
        var out: [String: String] = [:]
        for (t, v) in zip(texts, values) where !v.isEmpty { out[t] = v }
        return out
    }

    // MARK: Apple

    static func appleLanguagesInstalled(_ source: String) async -> Bool {
        let status = await LanguageAvailability().status(from: Locale.Language(identifier: source), to: Locale.Language(identifier: "ru"))
        return status == .installed
    }

    private func apple(_ texts: [String], source: String) async -> [String: String] {
        guard source != "auto", await Self.appleLanguagesInstalled(source) else { return [:] }
        if appleSessions[source] == nil {
            appleSessions[source] = TranslationSession(installedSource: Locale.Language(identifier: source), target: Locale.Language(identifier: "ru"))
        }
        guard let session = appleSessions[source] else { return [:] }
        let requests = texts.enumerated().map { TranslationSession.Request(sourceText: $0.element, clientIdentifier: String($0.offset)) }
        guard let responses = try? await session.translations(from: requests) else { return [:] }
        var out: [String: String] = [:]
        for r in responses {
            if let id = r.clientIdentifier, let i = Int(id), i < texts.count { out[texts[i]] = r.targetText }
        }
        return out
    }
}
