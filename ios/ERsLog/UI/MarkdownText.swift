import SwiftUI

/// Small block Markdown renderer for Preview: headings, lists, quotes, code fences and paragraphs, with inline
/// emphasis/links from AttributedString. Raw HTML is shown as text, never rendered. Only http(s) links stay tappable.
struct MarkdownText: View {
    @Environment(\.palette) private var palette
    let text: String

    enum Block: Hashable { case heading(Int, String), bullet(String), numbered(String, String), quote(String), code(String), paragraph(String) }

    static func blocks(_ text: String) -> [Block] {
        var blocks: [Block] = [], paragraph: [String] = [], code: [String]? = nil
        func flush() { if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: "\n"))); paragraph = [] } }
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") {
                if let lines = code { blocks.append(.code(lines.joined(separator: "\n"))); code = nil } else { flush(); code = [] }
                continue
            }
            if code != nil { code!.append(raw); continue }
            if line.isEmpty { flush(); continue }
            if let match = line.firstMatch(of: /^(#{1,6})\s+(.*)$/) { flush(); blocks.append(.heading(match.1.count, String(match.2))); continue }
            if let match = line.firstMatch(of: /^[-*+]\s+(.*)$/) { flush(); blocks.append(.bullet(String(match.1))); continue }
            if let match = line.firstMatch(of: /^(\d+)[.)]\s+(.*)$/) { flush(); blocks.append(.numbered(String(match.1), String(match.2))); continue }
            if let match = line.firstMatch(of: /^>\s?(.*)$/) { flush(); blocks.append(.quote(String(match.1))); continue }
            paragraph.append(line)
        }
        if let lines = code { blocks.append(.code(lines.joined(separator: "\n"))) }
        flush()
        return blocks
    }

    private func inline(_ text: String) -> AttributedString {
        var value = (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
        for run in value.runs {
            if let link = run.link, !["http", "https"].contains(link.scheme?.lowercased() ?? "") { value[run.range].link = nil }
            if let intent = run.inlinePresentationIntent, intent.contains(.stronglyEmphasized) || intent.contains(.emphasized) { value[run.range].foregroundColor = palette.emphasis }
        }
        // Inline #tags read as tags, like in the editor.
        let plain = String(value.characters)
        for range in Domain.hashtagRanges(plain) {
            guard let swiftRange = Range(range, in: plain),
                  let lower = AttributedString.Index(swiftRange.lowerBound, within: value), let upper = AttributedString.Index(swiftRange.upperBound, within: value) else { continue }
            value[lower..<upper].foregroundColor = palette.accentInk
            value[lower..<upper].backgroundColor = palette.highlight
        }
        return value
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(MarkdownText.blocks(text).enumerated()), id: \.offset) { _, block in
                switch block {
                case .heading(let level, let value):
                    Text(inline(value)).font(Fonts.serif(level == 1 ? 26 : level == 2 ? 22 : 19, bold: true)).foregroundStyle(palette.emphasis).padding(.top, 6)
                case .bullet(let value):
                    HStack(alignment: .firstTextBaseline, spacing: 8) { Text("•").foregroundStyle(palette.emphasis); Text(inline(value)) }
                case .numbered(let number, let value):
                    HStack(alignment: .firstTextBaseline, spacing: 8) { Text("\(number).").foregroundStyle(palette.muted); Text(inline(value)) }
                case .quote(let value):
                    Text(inline(value)).italic().foregroundStyle(palette.muted).padding(.leading, 12)
                        .overlay(alignment: .leading) { Rectangle().fill(palette.highlightLine).frame(width: 3) }
                case .code(let value):
                    Text(value).font(Fonts.mono(13)).padding(10).frame(maxWidth: .infinity, alignment: .leading).background(palette.surface, in: RoundedRectangle(cornerRadius: 6))
                case .paragraph(let value):
                    Text(inline(value))
                }
            }
        }
        .font(Fonts.serif(18))
        .foregroundStyle(palette.ink)
        .tint(palette.accentInk)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
