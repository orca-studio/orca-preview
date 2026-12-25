import Foundation

enum DocumentRenderer {
    static func render(_ url: URL) throws -> String {
        switch url.pathExtension.lowercased() {
        case "srt":
            let text = try SubtitleRenderer.decode(Data(contentsOf: url))
            return SubtitleRenderer.html(from: text)
        case "ass", "lrc":
            // These share com.lemon.caption with SRT on some Macs.
            let text = try SubtitleRenderer.decode(Data(contentsOf: url))
            return HTMLSupport.page(bodyClass: "subtitles", body: "<p class=\"raw\">" + HTMLSupport.escape(text) + "</p>")
        case "json":
            return JSONRenderer.html(from: try String(contentsOf: url, encoding: .utf8))
        default:
            return MarkdownRenderer.html(from: try String(contentsOf: url, encoding: .utf8))
        }
    }
}
