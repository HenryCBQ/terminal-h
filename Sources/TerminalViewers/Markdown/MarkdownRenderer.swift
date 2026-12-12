import AppKit
import TerminalCore

struct MarkdownRenderer {
    private struct Block {
        let intent: PresentationIntent?
        let range: Range<AttributedString.Index>
    }

    private struct BlockContext {
        var listDepth = 0
        var quoteDepth = 0
        var listItem: (identity: Int, ordinal: Int, ordered: Bool)?

        var leadingIndent: CGFloat {
            CGFloat(quoteDepth) * MarkdownStyle.quoteIndent + CGFloat(max(0, listDepth - 1)) * MarkdownStyle.listIndent
        }

        var contentIndent: CGFloat {
            leadingIndent + (listDepth > 0 ? MarkdownStyle.listIndent : 0)
        }
    }

    private static let fenceAliases: [String: SyntaxLanguage] = [
        "sh": .shell, "bash": .shell, "zsh": .shell, "console": .shell, "shell": .shell, "js": .javascript,
        "ts": .typescript, "py": .python, "rb": .ruby, "rs": .rust, "golang": .go, "c++": .cpp, "objc": .c,
        "docker": .dockerfile, "make": .makefile, "yml": .yaml, "env": .dotenv, "md": .markdown, "patch": .diff,
        "jsonc": .json, "html": .html, "xml": .xml,
    ]

    let style: MarkdownStyle

    static func language(forFence info: String?) -> SyntaxLanguage {
        guard let info else { return .plain }
        let word = info.split(whereSeparator: { $0 == " " || $0 == "{" || $0 == "," }).first.map(String.init) ?? ""
        let lowered = word.lowercased()
        guard !lowered.isEmpty else { return .plain }
        if let alias = fenceAliases[lowered] { return alias }
        if let direct = SyntaxLanguage(rawValue: lowered) { return direct }
        return SyntaxLanguage.detect(fileName: "fence.\(lowered)", firstLine: nil)
    }

    func render(_ source: String) -> NSAttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)
        guard let parsed = try? AttributedString(markdown: source, options: options) else {
            return NSAttributedString(
                string: source, attributes: [.font: style.bodyFont, .foregroundColor: style.text])
        }
        let blocks = parsed.runs[\.presentationIntent].map { Block(intent: $0.0, range: $0.1) }
        let output = NSMutableAttributedString()
        var seenListItems = Set<Int>()
        var index = 0
        while index < blocks.count {
            let block = blocks[index]
            if let table = Self.tableIdentity(block.intent) {
                var end = index
                while end < blocks.count, Self.tableIdentity(blocks[end].intent) == table { end += 1 }
                appendTable(blocks[index..<end], in: parsed, to: output)
                index = end
                continue
            }
            var context = Self.context(of: block.intent)
            if let item = context.listItem, seenListItems.contains(item.identity) {
                context.listItem = nil
            } else if let item = context.listItem {
                seenListItems.insert(item.identity)
            }
            switch block.intent?.components.first?.kind {
            case .header(let level):
                appendHeading(parsed[block.range], level: level, context: context, to: output)
            case .codeBlock(let hint):
                appendCode(
                    String(parsed[block.range].characters), language: Self.language(forFence: hint), context: context,
                    to: output)
            case .thematicBreak:
                appendRule(context: context, to: output)
            default:
                appendParagraph(parsed[block.range], context: context, to: output)
            }
            index += 1
        }
        if output.string.hasSuffix("\n") {
            output.deleteCharacters(in: NSRange(location: output.length - 1, length: 1))
        }
        return output
    }

    private static func tableIdentity(_ intent: PresentationIntent?) -> Int? {
        intent?.components.first { if case .table = $0.kind { return true } else { return false } }?.identity
    }

    private static func context(of intent: PresentationIntent?) -> BlockContext {
        var context = BlockContext()
        guard let components = intent?.components else { return context }
        for (position, component) in components.enumerated() {
            switch component.kind {
            case .orderedList, .unorderedList:
                context.listDepth += 1
            case .blockQuote:
                context.quoteDepth += 1
            case .listItem(let ordinal) where context.listItem == nil:
                let parent = components.dropFirst(position + 1).first?.kind
                let ordered: Bool
                if case .orderedList = parent { ordered = true } else { ordered = false }
                context.listItem = (component.identity, ordinal, ordered)
            default:
                break
            }
        }
        return context
    }

    private func paragraphStyle(context: BlockContext, marker: Bool) -> NSMutableParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = MarkdownStyle.lineHeightMultiple
        paragraph.paragraphSpacing = MarkdownStyle.blockSpacing
        paragraph.headIndent = context.contentIndent
        paragraph.firstLineHeadIndent = marker ? context.leadingIndent : context.contentIndent
        paragraph.tabStops = [NSTextTab(textAlignment: .left, location: context.contentIndent)]
        return paragraph
    }

    private func appendParagraph(
        _ content: AttributedSubstring, context: BlockContext, to output: NSMutableAttributedString
    ) {
        let paragraph = paragraphStyle(context: context, marker: context.listItem != nil)
        if context.listDepth > 0 {
            paragraph.paragraphSpacing = MarkdownStyle.blockSpacing / 2
        }
        let color = context.quoteDepth > 0 ? style.muted : style.text
        let start = output.length
        if let item = context.listItem {
            let marker =
                item.ordered
                ? "\(item.ordinal)." : MarkdownStyle.bullets[(context.listDepth - 1) % MarkdownStyle.bullets.count]
            output.append(
                NSAttributedString(
                    string: marker + "\t",
                    attributes: [.font: style.bodyFont, .foregroundColor: item.ordered ? style.text : style.muted]))
        }
        output.append(inline(content, font: style.bodyFont, color: color))
        output.append(NSAttributedString(string: "\n", attributes: [.font: style.bodyFont]))
        let range = NSRange(location: start, length: output.length - start)
        output.addAttribute(.paragraphStyle, value: paragraph, range: range)
        if context.quoteDepth > 0 {
            output.addAttribute(.markdownQuote, value: context.quoteDepth, range: range)
        }
    }

    private func appendHeading(
        _ content: AttributedSubstring, level: Int, context: BlockContext, to output: NSMutableAttributedString
    ) {
        let font = style.headingFont(level: level)
        let paragraph = paragraphStyle(context: context, marker: false)
        paragraph.paragraphSpacingBefore = output.length == 0 ? 0 : MarkdownStyle.headingSpacingBefore
        paragraph.paragraphSpacing = MarkdownStyle.headingSpacingAfter
        paragraph.lineHeightMultiple = 1.1
        let start = output.length
        output.append(inline(content, font: font, color: style.text))
        output.append(NSAttributedString(string: "\n", attributes: [.font: font]))
        output.addAttribute(
            .paragraphStyle, value: paragraph, range: NSRange(location: start, length: output.length - start))
    }

    private func appendCode(
        _ code: String, language: SyntaxLanguage, context: BlockContext, to output: NSMutableAttributedString
    ) {
        let body = code.hasSuffix("\n") ? String(code.dropLast()) : code
        let block = NSMutableAttributedString(
            string: body, attributes: [.font: style.codeFont, .foregroundColor: style.text])
        for token in SyntaxHighlighter.tokens(in: body, language: language) {
            let range = NSRange(location: token.range.lowerBound, length: token.range.count)
            guard NSMaxRange(range) <= block.length else { continue }
            block.addAttribute(.foregroundColor, value: style.tokenColor(token.kind), range: range)
        }
        block.append(NSAttributedString(string: "\n", attributes: [.font: style.codeFont]))
        let indent = context.contentIndent + MarkdownStyle.codePadding
        let lines = (block.string as NSString)
        var location = 0
        let lastLine = lines.lineRange(for: NSRange(location: max(0, block.length - 1), length: 0)).location
        while location < block.length {
            let lineRange = lines.lineRange(for: NSRange(location: location, length: 0))
            let paragraph = NSMutableParagraphStyle()
            paragraph.headIndent = indent
            paragraph.firstLineHeadIndent = indent
            paragraph.tailIndent = -MarkdownStyle.codePadding
            paragraph.lineBreakMode = .byCharWrapping
            paragraph.lineHeightMultiple = 1.1
            paragraph.paragraphSpacingBefore = location == 0 ? MarkdownStyle.codePadding + 4 : 0
            paragraph.paragraphSpacing =
                lineRange.location == lastLine ? MarkdownStyle.codePadding + MarkdownStyle.blockSpacing : 0
            block.addAttribute(.paragraphStyle, value: paragraph, range: lineRange)
            location = NSMaxRange(lineRange)
        }
        block.addAttribute(.markdownCodeBlock, value: true, range: NSRange(location: 0, length: block.length))
        output.append(block)
    }

    private func appendRule(context: BlockContext, to output: NSMutableAttributedString) {
        let paragraph = paragraphStyle(context: context, marker: false)
        paragraph.paragraphSpacingBefore = MarkdownStyle.blockSpacing
        paragraph.paragraphSpacing = MarkdownStyle.blockSpacing * 2
        output.append(
            NSAttributedString(
                string: "\u{00A0}\n",
                attributes: [.font: style.bodyFont, .paragraphStyle: paragraph, .markdownRule: true]))
    }

    private func appendTable(
        _ blocks: ArraySlice<Block>, in parsed: AttributedString, to output: NSMutableAttributedString
    ) {
        var rows: [[String]] = []
        var rowIdentity: Int?
        var alignments: [MarkdownTableAlignment] = []
        for block in blocks {
            guard let components = block.intent?.components else { continue }
            for component in components {
                if case .table(let columns) = component.kind {
                    alignments = columns.map { column in
                        switch column.alignment {
                        case .center: return .center
                        case .right: return .right
                        default: return .left
                        }
                    }
                }
            }
            let row = components.first { component in
                switch component.kind {
                case .tableHeaderRow, .tableRow: return true
                default: return false
                }
            }?.identity
            if row != rowIdentity || rows.isEmpty {
                rows.append([])
                rowIdentity = row
            }
            let text = String(parsed[block.range].characters).replacingOccurrences(of: "\n", with: " ")
            rows[rows.count - 1].append(text)
        }
        let lines = MarkdownTableLayout.lines(rows: rows, alignments: alignments)
        guard !lines.isEmpty else { return }
        let start = output.length
        appendCode(lines.joined(separator: "\n"), language: .plain, context: BlockContext(), to: output)
        let headerLength = (lines[0] as NSString).length
        let bold = NSFontManager.shared.convert(style.codeFont, toHaveTrait: .boldFontMask)
        output.addAttribute(.font, value: bold, range: NSRange(location: start, length: headerLength))
        let ruleRange = NSRange(location: start + headerLength + 1, length: (lines[1] as NSString).length)
        output.addAttribute(.foregroundColor, value: style.muted, range: ruleRange)
    }

    private func inline(_ content: AttributedSubstring, font: NSFont, color: NSColor) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for run in content.runs {
            var text = String(content[run.range].characters)
            var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
            let intent = run.inlinePresentationIntent ?? []
            if intent.contains(.lineBreak) {
                text = "\u{2028}"
            }
            var runFont = font
            if intent.contains(.stronglyEmphasized) {
                runFont = NSFontManager.shared.convert(runFont, toHaveTrait: .boldFontMask)
            }
            if intent.contains(.emphasized) {
                runFont = NSFontManager.shared.convert(runFont, toHaveTrait: .italicFontMask)
            }
            if intent.contains(.code) {
                runFont =
                    NSFont(descriptor: style.codeFont.fontDescriptor, size: font.pointSize * MarkdownStyle.codeScale)
                    ?? style.codeFont
                attributes[.backgroundColor] = style.codeBackground
            }
            if intent.contains(.strikethrough) {
                attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            }
            attributes[.font] = runFont
            if let link = run.link {
                attributes[.link] = link
                attributes[.foregroundColor] = style.link
            }
            if run.imageURL != nil {
                text = ViewerCopy.imageAlt(text)
                attributes[.foregroundColor] = style.muted
            }
            result.append(NSAttributedString(string: text, attributes: attributes))
        }
        return result
    }
}
