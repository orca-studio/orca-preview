import SwiftUI
import WebKit

@MainActor
func checkReader() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let one = directory.appendingPathComponent("报告 #1 + test.md")
    let two = directory.appendingPathComponent("notes.markdown")
    let code = directory.appendingPathComponent("demo.py")
    for file in [one, two, code] { try Data(file.lastPathComponent.utf8).write(to: file) }
    try Smoke.check(CommandRoute.resolve([one.path], editor: false) == .preview(one) &&
                    CommandRoute.resolve([one.absoluteString], editor: true) == .preview(one) &&
                    CommandRoute.resolve([two.path + ":19:3"], editor: true) == .preview(two),
                    "Local CLI paths, file URLs, spaces, Unicode and Markdown source locations")
    for ext in ["html", "htm", "srt", "json", "mp3", "wav", "m4a", "mp4", "mov", "m4v"] {
        let file = directory.appendingPathComponent("demo." + ext)
        try Data().write(to: file)
        try Smoke.check(CommandRoute.resolve([file.path], editor: true) == .preview(file),
                        "Editor opens .\(ext) with Orca")
    }
    for args in [[code.path + ":42:1"], [directory.path], ["-w", code.path], ["/missing/file.md"], ["COMMIT_EDITMSG"]] {
        try Smoke.check(CommandRoute.resolve(args, editor: true) == .editor(args), "Editor fallback preserves arguments")
    }
    try Smoke.check(CommandRoute.resolve([code.path], editor: false) == .preview(code),
                    "Explicit CLI preview still shows a source file card")

    let app = AppDelegate { url in
        HTMLSupport.page(bodyClass: "markdown", body: """
        <h1>\(HTMLSupport.escape(url.lastPathComponent))</h1>
        <pre><code># ignored</code></pre><div style="height:1500px">Lighthouse</div>
        <h2><em>Second</em> section</h2><p style="height:1100px">Orca</p>
        """)
    }
    let reader = app.reader
    let window = reader.window
    window.setFrameOrigin(NSPoint(x: -15000, y: -15000))
    window.orderFrontRegardless()
    defer { reader.panel?.close() }
    guard let tools = reader.tools else { throw Smoke.Failed(reason: "Missing reader tools") }
    try Smoke.check(window.toolbar?.items.contains(where: { $0 is NSSearchToolbarItem }) == true &&
                    window.contentViewController is NSSplitViewController && window.styleMask.contains(.miniaturizable),
                    "Main window has a native split view and search toolbar")
    app.application(NSApp, open: [one])
    try Smoke.check(try await Smoke.wait { tools.outline.count == 2 }, "Document outline is populated")
    try Smoke.check(window.title == one.lastPathComponent && tools.outline.map(\.title) == [one.lastPathComponent, "Second section"],
                    "Outline uses rendered headings, skipping fenced code")
    tools.jump(to: 1)
    try Smoke.check(try await Smoke.wait { (await reader.web?.readingPosition() ?? 0) > 300 }, "Jump to a heading")
    tools.zoomIn()
    try Smoke.check(reader.web?.web.pageZoom == 1.1, "Reader zoom applies to the document")
    tools.actualSize()
    guard let web = reader.web?.web else { throw Smoke.Failed(reason: "Missing document") }
    try Smoke.check(try await web.find("Lighthouse").matchFound, "WebKit finds document text")
    let originalID = reader.session?.id
    reader.reload()
    try Smoke.check(try await Smoke.wait { reader.session?.id != originalID && reader.web?.web.isLoading == false },
                    "Reload swaps the document")
    try Smoke.check(tools.history.files == [one], "Reload adds no history")
    app.openFile(two)
    try Smoke.check(try await Smoke.wait { tools.history.files == [one, two] }, "External files share the reader")
    tools.goBack()
    try Smoke.check(try await Smoke.wait { reader.session?.url == one && tools.history.index == 0 }, "Go back")
    tools.goForward()
    try Smoke.check(try await Smoke.wait { reader.session?.url == two && tools.history.index == 1 }, "Go forward")
    try Smoke.check(app.quick !== reader && app.quick.session == nil && app.quick.panel == nil,
                    "Ordinary opens leave Finder preview untouched")
    let old = reader.session?.id
    app.quick.window.setFrameOrigin(NSPoint(x: -15000, y: -15000))
    app.quick.window.orderFrontRegardless()
    app.quick.show(code)
    try Smoke.check(try await Smoke.wait { app.quick.session?.url == code }, "Finder opens a separate panel")
    app.quick.window.close()
    try Smoke.check(app.quick.session == nil && reader.session?.id == old && reader.panel === window,
                    "Closing Finder preview preserves the reading window")
    app.quick.window.setFrameOrigin(NSPoint(x: -15000, y: -15000))
    app.quick.window.orderFrontRegardless()
    app.quick.show(one)
    try Smoke.check(try await Smoke.wait { app.quick.session?.url == one }, "Finder panel reopens independently")
    app.quick.window.close()
    try Smoke.check(reader.session?.id == old && reader.panel === window, "Finder panel leaves the reader open")
    reader.show(one)
    window.close()
    try await Task.sleep(for: .milliseconds(150))
    try Smoke.check(reader.panel == nil && reader.session == nil, "Closing cancels pending opens")
}
