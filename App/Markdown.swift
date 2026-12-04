import SwiftUI

/// Kleiner Markdown-Leser für die Briefings: Überschriften, Aufzählungen, Absätze, Fett und Links im Fließtext
struct MarkdownText: View {
    @Environment(\.colorScheme) private var schema
    let text: String

    enum Block {
        case h1(String), h2(String), h3(String), punkt(String), absatz(String), linie
    }

    static func zerlegen(_ text: String) -> [Block] {
        var blocks: [Block] = []
        var absatz: [String] = []
        func abschliessen() {
            if !absatz.isEmpty { blocks.append(.absatz(absatz.joined(separator: " "))); absatz = [] }
        }
        for roh in text.components(separatedBy: "\n") {
            let z = roh.trimmingCharacters(in: .whitespaces)
            if z.isEmpty { abschliessen(); continue }
            if z.hasPrefix("### ") { abschliessen(); blocks.append(.h3(String(z.dropFirst(4)))) }
            else if z.hasPrefix("## ") { abschliessen(); blocks.append(.h2(String(z.dropFirst(3)))) }
            else if z.hasPrefix("# ") { abschliessen(); blocks.append(.h1(String(z.dropFirst(2)))) }
            else if z == "---" || z == "***" { abschliessen(); blocks.append(.linie) }
            else if z.hasPrefix("- ") || z.hasPrefix("* ") || z.hasPrefix("• ") { abschliessen(); blocks.append(.punkt(String(z.dropFirst(2)))) }
            else { absatz.append(z) }
        }
        abschliessen()
        return blocks
    }

    private func inline(_ s: String) -> Text {
        let opt = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        if let a = try? AttributedString(markdown: s, options: opt) { return Text(a) }
        return Text(s)
    }

    var body: some View {
        let t = Thema.fuer(schema)
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(Self.zerlegen(text).enumerated()), id: \.offset) { _, b in
                switch b {
                case .h1(let s): inline(s).font(.system(size: 18, weight: .semibold)).foregroundStyle(t.text).padding(.top, 4)
                case .h2(let s): inline(s).font(.system(size: 16, weight: .semibold)).foregroundStyle(t.text).padding(.top, 4)
                case .h3(let s): inline(s).font(.system(size: 14, weight: .semibold)).foregroundStyle(t.akzent2).padding(.top, 6)
                case .absatz(let s): inline(s).font(.system(size: 13.5)).foregroundStyle(t.text2).lineSpacing(3)
                case .punkt(let s):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").foregroundStyle(t.text3)
                        inline(s).foregroundStyle(t.text2).lineSpacing(3)
                    }
                    .font(.system(size: 13.5))
                case .linie: Trenner()
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }
}
