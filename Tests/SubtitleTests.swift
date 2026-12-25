import Foundation
import WebKit

@MainActor
func checkSubtitles(_ window: NSWindow) async throws {
    let fixture = Bundle.main.resourceURL!.appendingPathComponent("Example.srt")
    let content = try String(contentsOf: fixture, encoding: .utf8)
    let windows = content.replacingOccurrences(of: "\n", with: "\r\n")
    let bom = Data([0xef, 0xbb, 0xbf]) + Data(windows.utf8)
    let text = try SubtitleRenderer.decode(bom)
    try Smoke.check(text == windows, "SRT with UTF-8 BOM and CRLF")
    try Smoke.check(try SubtitleRenderer.decode(content.data(using: .utf16)!) == content, "SRT with UTF-16 BOM")
    try Smoke.check(try SubtitleRenderer.decode(Data([0xd7, 0xd6, 0xc4, 0xbb])) == "字幕", "GB18030 captions")
    let html = SubtitleRenderer.html(from: text)
    let unsafeText = "00:00:00.200 --> 00:00:01.600\n<script>window.injected = true</script>\n\nUnfinished cue"
    let escaped = SubtitleRenderer.html(from: unsafeText)
    try Smoke.check(escaped.contains("00:00:00.200 → 00:00:01.600") &&
                    escaped.contains("&lt;script&gt;") && !escaped.contains("<script>") &&
                    escaped.contains("Unfinished cue"), "Optional number, safe text and malformed cue fallback")
    let page = WebPreview()
    window.contentView = page
    page.start(html: html)
    defer { page.stop() }
    try Smoke.check(try await Smoke.wait {
        let js = """
            document.querySelectorAll('article').length === 3 &&
            document.querySelector('article time').textContent === '00:00:00,000 → 00:00:02,240' &&
            document.querySelector('article p').innerText.includes('显现。\\nThe tide') &&
            document.querySelector('article:last-child p').innerText.includes('Another wave')
            """
        return try await page.web.evaluateJavaScript(js) as? Bool == true
    }, "SRT WebKit layout, accurate timing and bilingual line breaks")
}
