import Foundation
import Markdown

/// Converts Markdown text into a styled, self-contained HTML document using
/// Apple's swift-markdown parser (supports GFM tables & strikethrough).
enum MarkdownRenderer {
    static func html(from markdown: String) -> String {
        let document = Document(parsing: markdown, options: [.parseBlockDirectives])
        var formatter = HTMLFormatter()
        let body = formatter.render(document)
        return HTMLSupport.page(bodyClass: "markdown", body: body)
    }
}

private struct HTMLFormatter: MarkupVisitor {
    typealias Result = String

    mutating func render(_ markup: Markup) -> String { visit(markup) }

    mutating func defaultVisit(_ markup: Markup) -> String {
        markup.children.map { visit($0) }.joined()
    }

    private mutating func renderChildren(_ markup: Markup) -> String {
        markup.children.map { visit($0) }.joined()
    }

    mutating func visitDocument(_ document: Document) -> String { renderChildren(document) }

    mutating func visitText(_ text: Text) -> String { HTMLSupport.escape(text.string) }

    mutating func visitSoftBreak(_ softBreak: SoftBreak) -> String { "\n" }
    mutating func visitLineBreak(_ lineBreak: LineBreak) -> String { "<br>\n" }
    mutating func visitThematicBreak(_ thematicBreak: ThematicBreak) -> String { "<hr>\n" }

    mutating func visitParagraph(_ paragraph: Paragraph) -> String {
        "<p>\(renderChildren(paragraph))</p>\n"
    }

    mutating func visitHeading(_ heading: Heading) -> String {
        let level = min(max(heading.level, 1), 6)
        return "<h\(level)>\(renderChildren(heading))</h\(level)>\n"
    }

    mutating func visitEmphasis(_ emphasis: Emphasis) -> String {
        "<em>\(renderChildren(emphasis))</em>"
    }

    mutating func visitStrong(_ strong: Strong) -> String {
        "<strong>\(renderChildren(strong))</strong>"
    }

    mutating func visitStrikethrough(_ strikethrough: Strikethrough) -> String {
        "<del>\(renderChildren(strikethrough))</del>"
    }

    mutating func visitInlineCode(_ inlineCode: InlineCode) -> String {
        "<code>\(HTMLSupport.escape(inlineCode.code))</code>"
    }

    mutating func visitCodeBlock(_ codeBlock: CodeBlock) -> String {
        let lang = codeBlock.language.map { " class=\"language-\(HTMLSupport.escape($0))\"" } ?? ""
        return "<pre><code\(lang)>\(HTMLSupport.escape(codeBlock.code))</code></pre>\n"
    }

    mutating func visitBlockQuote(_ blockQuote: BlockQuote) -> String {
        "<blockquote>\n\(renderChildren(blockQuote))</blockquote>\n"
    }

    mutating func visitLink(_ link: Link) -> String {
        let dest = link.destination.map { HTMLSupport.escape($0) } ?? ""
        return "<a href=\"\(dest)\">\(renderChildren(link))</a>"
    }

    mutating func visitImage(_ image: Image) -> String {
        let src = image.source.map { HTMLSupport.escape($0) } ?? ""
        let alt = image.plainText
        return "<img src=\"\(src)\" alt=\"\(HTMLSupport.escape(alt))\">"
    }

    mutating func visitUnorderedList(_ unorderedList: UnorderedList) -> String {
        "<ul>\n\(renderChildren(unorderedList))</ul>\n"
    }

    mutating func visitOrderedList(_ orderedList: OrderedList) -> String {
        "<ol>\n\(renderChildren(orderedList))</ol>\n"
    }

    mutating func visitListItem(_ listItem: ListItem) -> String {
        // Unwrap single paragraphs so list items stay tight.
        let inner: String
        if listItem.childCount == 1, let p = listItem.child(at: 0) as? Paragraph {
            inner = renderChildren(p)
        } else {
            inner = renderChildren(listItem)
        }
        return "<li>\(inner)</li>\n"
    }

    mutating func visitTable(_ table: Table) -> String {
        var out = "<table>\n"
        out += "<thead>\(visit(table.head))</thead>\n"
        out += "<tbody>\(visit(table.body))</tbody>\n"
        out += "</table>\n"
        return out
    }

    mutating func visitTableHead(_ head: Table.Head) -> String {
        var out = "<tr>"
        for cell in head.cells { out += "<th>\(renderChildren(cell))</th>" }
        return out + "</tr>\n"
    }

    mutating func visitTableBody(_ body: Table.Body) -> String {
        var out = ""
        for row in body.rows { out += visit(row) }
        return out
    }

    mutating func visitTableRow(_ row: Table.Row) -> String {
        var out = "<tr>"
        for cell in row.cells { out += "<td>\(renderChildren(cell))</td>" }
        return out + "</tr>\n"
    }

    mutating func visitTableCell(_ cell: Table.Cell) -> String {
        renderChildren(cell)
    }
}
