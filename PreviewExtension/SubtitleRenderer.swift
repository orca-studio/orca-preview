import Foundation

/// SubRip is plain text. Never pass the contents to WebKit as markup.
enum SubtitleRenderer {
    static func decode(_ data: Data) throws -> String {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]),
           let text = String(data: data, encoding: .utf16) { return text }
        let gb = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        for encoding in [String.Encoding.utf8, gb, .windowsCP1252, .isoLatin1] {
            if let text = String(data: data, encoding: encoding) {
                return text.hasPrefix("\u{feff}") ? String(text.dropFirst()) : text
            }
        }
        throw CocoaError(.fileReadInapplicableStringEncoding)
    }

    private static let timestamp = try! NSRegularExpression(
        pattern: #"^\s*(\d{1,3}:\d{2}:\d{2}[,.]\d{1,3})\s*-->\s*(\d{1,3}:\d{2}:\d{2}[,.]\d{1,3})(?:\s+.*)?$"#)

    static func html(from text: String) -> String {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        var body = ""
        var start = 0
        for end in 0...lines.count {
            guard end == lines.count || lines[end].allSatisfy(\.isWhitespace) else { continue }
            if start < end { body += render(lines[start..<end]) }
            start = end + 1
        }
        if body.isEmpty {
            let message = String(localized: "This subtitle file is empty.")
            body = "<p>\(HTMLSupport.escape(message))</p>"
        }
        return HTMLSupport.page(bodyClass: "subtitles", body: body)
    }

    private static func render(_ block: ArraySlice<Substring>) -> String {
        let first = block.first?.trimmingCharacters(in: .whitespaces) ?? ""
        let numbered = first.allSatisfy(\.isNumber)
        let lines = numbered ? block.dropFirst() : block
        let timing = String(lines.first ?? "")
        guard let match = timestamp.firstMatch(in: timing, range: NSRange(timing.startIndex..., in: timing)),
              let start = Range(match.range(at: 1), in: timing),
              let end = Range(match.range(at: 2), in: timing) else {
            // Keep hand-edited or incomplete cues visible.
            return "<p class=\"raw\">" + HTMLSupport.escape(block.joined(separator: "\n")) + "</p>"
        }
        let caption = HTMLSupport.escape(lines.dropFirst().joined(separator: "\n"))
        return """
        <article><span>\(numbered ? first : "")</span>
        <time>\(timing[start]) → \(timing[end])</time>
        <p dir="auto">\(caption)</p></article>
        """
    }
}
