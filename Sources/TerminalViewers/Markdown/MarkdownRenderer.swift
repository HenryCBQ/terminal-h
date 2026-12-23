import AppKit
import InterfaceKit
import TerminalCore

struct MarkdownRenderer {
    struct Block {
        let intent: PresentationIntent?
        let range: Range<AttributedString.Index>
    }

    private struct BlockContext {
        let style: MarkdownStyle
        var listDepth = 0
        var quoteDepth = 0
        var listItem: (identity: Int, ordinal: Int, ordered: Bool)?

        var leadingIndent: CGFloat {
            CGFloat(quoteDepth) * style.quoteIndent + CGFloat(max(0, listDepth - 1)) * style.listIndent
        }

        var contentIndent: CGFloat {
            leadingIndent + (listDepth > 0 ? style.listIndent : 0)
        }
    }

    private static let fenceAliases: [String: SyntaxLanguage] = [
        "sh": .shell, "bash": .shell, "zsh": .shell, "console": .shell, "shell": .shell, "js": .javascript,
        "ts": .typescript, "py": .python, "rb": .ruby, "rs": .rust, "golang": .go, "c++": .cpp, "objc": .c,
        "docker": .dockerfile, "make": .makefile, "yml": .yaml, "env": .dotenv, "md": .markdown, "patch": .diff,
        "jsonc": .json, "html": .html, "xml": .xml,
    ]

    let style: MarkdownStyle
    var documentURL: URL?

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
        var previousRoot: PresentationIntent.IntentType?
        var index = 0
        while index < blocks.count {
            let block = blocks[index]
            let root = block.intent?.components.last
            if let previous = previousRoot, previous.identity != root?.identity, Self.isList(previous) {
                closeList(before: output.length, in: output)
            }
            previousRoot = root
            if let table = Self.tableIdentity(block.intent) {
                var end = index
                while end < blocks.count, Self.tableIdentity(blocks[end].intent) == table { end += 1 }
                appendTable(blocks[index..<end], in: parsed, to: output)
                index = end
                continue
            }
            var context = context(of: block.intent)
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
        assignAnchors(in: output)
        return output
    }

    private func assignAnchors(in output: NSMutableAttributedString) {
        var headings: [(range: NSRange, text: String)] = []
        output.enumerateAttribute(.markdownAnchor, in: NSRange(location: 0, length: output.length)) { value, range, _ in
            if let mark = value as? MarkdownHeadingMark { headings.append((range, mark.text)) }
        }
        for (heading, slug) in zip(headings, MarkdownLink.uniqueSlugs(headings.map(\.text))) {
            output.addAttribute(.markdownAnchor, value: slug, range: heading.range)
        }
    }

    static func anchorLocation(_ anchor: String, in text: NSAttributedString) -> Int? {
        let wanted = anchor.lowercased()
        var found: Int?
        text.enumerateAttribute(.markdownAnchor, in: NSRange(location: 0, length: text.length)) { value, range, stop in
            guard let slug = value as? String, slug == wanted || slug == MarkdownLink.slug(anchor) else { return }
            found = range.location
            stop.pointee = true
        }
        return found
    }

    private static func isList(_ component: PresentationIntent.IntentType) -> Bool {
        switch component.kind {
        case .orderedList, .unorderedList: return true
        default: return false
        }
    }

    private func closeList(before location: Int, in output: NSMutableAttributedString) {
        guard location > 0,
            let current = output.attribute(.paragraphStyle, at: location - 1, effectiveRange: nil) as? NSParagraphStyle,
            let widened = current.mutableCopy() as? NSMutableParagraphStyle
        else { return }
        widened.paragraphSpacing = max(current.paragraphSpacing, style.blockSpacing * 1.5)
        let paragraph = output.mutableString.paragraphRange(for: NSRange(location: location - 1, length: 0))
        output.addAttribute(.paragraphStyle, value: widened, range: paragraph)
    }

    private func context(of intent: PresentationIntent?) -> BlockContext {
        var context = BlockContext(style: style)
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
        paragraph.paragraphSpacing = style.blockSpacing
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
            paragraph.paragraphSpacing = style.blockSpacing / 2
        }
        let color = context.quoteDepth > 0 ? style.muted : style.text
        let start = output.length
        let body = NSMutableAttributedString(attributedString: inline(content, font: style.bodyFont, color: color))
        guard body.length > 0 || content.characters.isEmpty else { return }
        if let item = context.listItem {
            var marker =
                item.ordered
                ? "\(item.ordinal)." : MarkdownStyle.bullets[(context.listDepth - 1) % MarkdownStyle.bullets.count]
            var markerColor = item.ordered ? style.text : style.muted
            var isTask = false
            if !item.ordered, let task = MarkdownTaskMarker(prefixOf: body.string) {
                body.deleteCharacters(in: NSRange(location: 0, length: MarkdownTaskMarker.prefixLength))
                marker = task.isChecked ? MarkdownStyle.checkedBox : MarkdownStyle.uncheckedBox
                markerColor = task.isChecked ? style.link : style.muted
                isTask = true
            }
            let markerStart = output.length
            output.append(
                NSAttributedString(
                    string: marker + "\t", attributes: [.font: style.bodyFont, .foregroundColor: markerColor]))
            if isTask {
                output.addAttribute(
                    .markdownTask, value: true,
                    range: NSRange(location: markerStart, length: (marker as NSString).length))
            }
        }
        output.append(body)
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
        paragraph.paragraphSpacingBefore = output.length == 0 ? 0 : style.headingSpacingBefore
        paragraph.paragraphSpacing = style.headingSpacingAfter
        paragraph.lineHeightMultiple = 1.1
        let start = output.length
        output.append(inline(content, font: font, color: style.text))
        output.append(NSAttributedString(string: "\n", attributes: [.font: font]))
        let range = NSRange(location: start, length: output.length - start)
        output.addAttribute(.paragraphStyle, value: paragraph, range: range)
        output.addAttribute(.markdownAnchor, value: MarkdownHeadingMark(String(content.characters)), range: range)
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
        let indent = context.contentIndent + style.codePadding
        let lines = (block.string as NSString)
        var location = 0
        let lastLine = lines.lineRange(for: NSRange(location: max(0, block.length - 1), length: 0)).location
        while location < block.length {
            let lineRange = lines.lineRange(for: NSRange(location: location, length: 0))
            let paragraph = NSMutableParagraphStyle()
            paragraph.headIndent = indent
            paragraph.firstLineHeadIndent = indent
            paragraph.tailIndent = -style.codePadding
            paragraph.lineBreakMode = .byWordWrapping
            paragraph.lineHeightMultiple = 1.1
            paragraph.paragraphSpacingBefore = location == 0 ? style.codePadding + 4 : 0
            paragraph.paragraphSpacing =
                lineRange.location == lastLine ? style.codePadding + style.blockSpacing : 0
            block.addAttribute(.paragraphStyle, value: paragraph, range: lineRange)
            location = NSMaxRange(lineRange)
        }
        block.addAttribute(.markdownCodeBlock, value: true, range: NSRange(location: 0, length: block.length))
        output.append(block)
    }

    private func appendRule(context: BlockContext, to output: NSMutableAttributedString) {
        let paragraph = paragraphStyle(context: context, marker: false)
        paragraph.paragraphSpacingBefore = style.blockSpacing
        paragraph.paragraphSpacing = style.blockSpacing * 2
        output.append(
            NSAttributedString(
                string: "\u{00A0}\n",
                attributes: [.font: style.bodyFont, .paragraphStyle: paragraph, .markdownRule: true]))
    }

    static func withoutTags(_ html: String) -> String {
        guard html.contains("<") else { return html }
        return html.replacingOccurrences(of: "(?i)<br\\s*/?>", with: "\u{2028}", options: .regularExpression)
            .replacingOccurrences(of: "(?s)<!--.*?-->", with: "", options: .regularExpression)
            .replacingOccurrences(of: "</?[A-Za-z][^>]*>", with: "", options: .regularExpression)
            .trimmingCharacters(in: .newlines)
    }

    func inline(_ content: AttributedSubstring, font: NSFont, color: NSColor) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for run in content.runs {
            var text = String(content[run.range].characters)
            var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
            let intent = run.inlinePresentationIntent ?? []
            if intent.contains(.lineBreak) {
                text = "\u{2028}"
            }
            if intent.contains(.inlineHTML) || intent.contains(.blockHTML) {
                text = Self.withoutTags(text)
                if text.isEmpty { continue }
            }
            var runFont = font
            if intent.contains(.stronglyEmphasized) {
                runFont = runFont.bold
            }
            if intent.contains(.emphasized) {
                runFont = runFont.italic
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
            if let imageURL = run.imageURL {
                if let image = localImage(imageURL) {
                    result.append(image)
                    continue
                }
                text = ViewerCopy.imageAlt(text)
                attributes[.foregroundColor] = style.muted
            }
            result.append(NSAttributedString(string: text, attributes: attributes))
        }
        return result
    }
}
