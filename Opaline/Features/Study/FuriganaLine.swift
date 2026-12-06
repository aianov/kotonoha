import SwiftUI

struct FlowLayout: Layout {
    var spacing: CGFloat = 4
    var lineSpacing: CGFloat = 6
    var center = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + CGFloat(max(0, rows.count - 1)) * lineSpacing
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(width: bounds.width, subviews: subviews)
        var y = bounds.minY
        for row in rows {
            var x = center ? bounds.minX + (bounds.width - row.width) / 2 : bounds.minX
            for i in row.items {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y + row.height - size.height), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row {
        var items: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for (i, view) in subviews.enumerated() {
            let size = view.sizeThatFits(.unspecified)
            let needed = row.items.isEmpty ? size.width : row.width + spacing + size.width
            if needed > width, !row.items.isEmpty {
                rows.append(row)
                row = Row()
            }
            row.width = row.items.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.items.append(i)
        }
        if !row.items.isEmpty { rows.append(row) }
        return rows
    }
}

/// One subtitle or sentence rendered word by word: furigana on top, the text, romaji below.
struct FuriganaLine: View {
    let line: AnalyzedLine
    var size: CGFloat = 24
    var furigana = true
    var romaji = true
    var center = false
    var color: Color = .primary
    var onTap: ((WordGroup) -> Void)?
    /// Same as onTap, with the word's frame in the "studyLine" coordinate space.
    var onTapFrame: ((WordGroup, CGRect) -> Void)?
    @AppStorage(Settings.wordGloss) private var glossOn = false
    @ObservedObject private var glosses = GlossStore.shared

    private var cells: [WordGroup] { line.groups.filter { !$0.isSpace } }

    /// Words with furigana carry their meaning under the line, the rest use the free space on top.
    private var glossBelow: Bool {
        guard glossOn else { return false }
        if !furigana { return true }
        return cells.contains { g in g.parts.contains { $0.ruby != nil } && glosses.gloss(for: g, lang: line.lang) != nil }
    }

    var body: some View {
        FlowLayout(spacing: size * 0.16, lineSpacing: size * 0.25, center: center) {
            ForEach(cells) { g in
                GroupCell(group: g, size: size, furigana: furigana, romaji: romaji, color: color,
                          gloss: glossOn ? glosses.gloss(for: g, lang: line.lang) : nil, reserveBottom: glossBelow)
                    .contentShape(Rectangle())
                    .overlay {
                        GeometryReader { proxy in
                            Color.clear
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    guard g.isWord else { return }
                                    if let onTapFrame { onTapFrame(g, proxy.frame(in: .named("studyLine"))) } else { onTap?(g) }
                                }
                        }
                    }
            }
        }
        .onAppear { if glossOn { glosses.request(cells, lang: line.lang) } }
        .onChange(of: line) { _, _ in if glossOn { glosses.request(cells, lang: line.lang) } }
        .onChange(of: glossOn) { _, on in if on { glosses.request(cells, lang: line.lang) } }
    }
}

private struct GroupCell: View {
    let group: WordGroup
    let size: CGFloat
    let furigana: Bool
    let romaji: Bool
    let color: Color
    var gloss: String?
    var reserveBottom = false

    private var hasRuby: Bool { group.parts.contains { $0.ruby != nil } }
    private var glossOnTop: Bool { furigana && !hasRuby && gloss != nil }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(Array(group.parts.enumerated()), id: \.offset) { _, p in
                    VStack(spacing: -size * 0.05) {
                        if furigana {
                            Text(p.ruby ?? " ")
                                .font(.system(size: size * Settings.furiganaRatio, weight: .regular))
                                .foregroundStyle(color.opacity(0.7))
                                .opacity(p.ruby == nil ? 0 : 1)
                                .lineLimit(1)
                                .fixedSize()
                        }
                        Text(p.text)
                            .font(.system(size: size, weight: .semibold))
                            .foregroundStyle(color)
                            .fixedSize()
                    }
                }
            }
            .overlay(alignment: .top) {
                if glossOnTop, let gloss { glossText(gloss) }
            }
            if romaji {
                Text(group.romaji.isEmpty ? " " : group.romaji)
                    .font(.system(size: size * Settings.romajiRatio, weight: .regular, design: .rounded))
                    .foregroundStyle(color.opacity(0.55))
                    .lineLimit(1)
                    .fixedSize()
            }
            if reserveBottom {
                Color.clear
                    .frame(height: size * 0.36)
                    .overlay {
                        if !glossOnTop, let gloss { glossText(gloss) }
                    }
            }
        }
    }

    /// Never wider than the word itself: the font shrinks into the space the word leaves.
    private func glossText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: size * 0.34, weight: .medium))
            .foregroundStyle(Color(red: 1, green: 0.78, blue: 0.35).opacity(0.95))
            .lineLimit(1)
            .minimumScaleFactor(0.66)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, -size * 0.08)
            .frame(height: size * Settings.furiganaRatio * 1.05)
            .allowsHitTesting(false)
    }
}

/// Short Russian meanings of words for the line under the text, from the language's dictionary, with Google for the rest.
@MainActor
final class GlossStore: ObservableObject {
    static let shared = GlossStore()
    @Published private var values: [String: String] = [:]
    private var pending: Set<String> = []
    private var missing: Set<String> = []

    private static func skips(_ w: String, _ lang: String) -> Bool {
        !StudyLanguages.language(lang).wantsGloss(w)
    }

    func gloss(for g: WordGroup, lang: String) -> String? {
        guard !Self.skips(g.surface, lang) else { return nil }
        return values[g.surface]
    }

    func request(_ groups: [WordGroup], lang: String) {
        let need = groups.filter { $0.isWord && !Self.skips($0.surface, lang) }.map(\.surface)
            .filter { values[$0] == nil && !pending.contains($0) && !missing.contains($0) }
        guard !need.isEmpty else { return }
        pending.formUnion(need)
        Task {
            let language = StudyLanguages.language(lang)
            let found = await Task.detached(priority: .userInitiated) { () -> [String: (ru: String?, en: String?, form: String)] in
                var out: [String: (ru: String?, en: String?, form: String)] = [:]
                for w in need {
                    guard let r = language.lookup(w, limit: 1).first else { continue }
                    let ru = r.entry.ru.first(where: { !$0.glosses.isEmpty }).map { Self.clean($0.glosses) }
                    let en = r.entry.en.first.map { Self.clean($0.glosses) }
                    out[w] = (ru?.isEmpty == false && Translator.isRussian(ru ?? "") ? ru : nil, en, r.form)
                }
                return out
            }.value
            var fromEnglish: [(String, String)] = []
            var viaGoogle: [(String, String)] = []
            for w in need {
                if let ru = found[w]?.ru { values[w] = ru }
                else if let en = found[w]?.en, !en.isEmpty { fromEnglish.append((w, en)) }
                else { viaGoogle.append((w, found[w]?.form ?? w)) }
            }
            if !fromEnglish.isEmpty {
                let tr = await Translator.shared.translateFromEnglish(fromEnglish.map(\.1))
                for ((w, _), t) in zip(fromEnglish, tr) {
                    if let t, !t.isEmpty { values[w] = Self.clean(t) } else { viaGoogle.append((w, found[w]?.form ?? w)) }
                }
            }
            if !viaGoogle.isEmpty {
                let tr = await Translator.shared.translateBatch(viaGoogle.map(\.1), from: lang)
                for ((w, _), t) in zip(viaGoogle, tr) {
                    if let t, !t.isEmpty, Translator.isRussian(t) { values[w] = Self.clean(t) } else { missing.insert(w) }
                }
            }
            pending.subtract(need)
        }
    }

    /// One short meaning: the first variant that fits a small label, else the shortest one.
    nonisolated static func clean(_ s: String) -> String {
        func tidy(_ v: String) -> String {
            var t = v.replacingOccurrences(of: #"\(\([^)]*\)\)|\([^)]*\)|\{[^}]*\}"#, with: "", options: .regularExpression)
            t = t.replacingOccurrences(of: #"^\s*\d+[).]\s*"#, with: "", options: .regularExpression)
            t = t.replacingOccurrences(of: "[", with: "").replacingOccurrences(of: "]", with: "")
            return t.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        }
        let variants = s.components(separatedBy: CharacterSet(charactersIn: ";,"))
            .map(tidy)
            .filter { $0.count >= 2 }
        guard !variants.isEmpty else { return tidy(s) }
        return variants.first { $0.count <= 12 } ?? variants.min { $0.count < $1.count } ?? variants[0]
    }
}
