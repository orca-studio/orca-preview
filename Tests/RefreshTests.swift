import AVKit
import WebKit

@MainActor
func checkRefresh(_ assets: URL, window: NSWindow) async throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try files.copyItem(at: assets.appendingPathComponent("Project"), to: root)
    defer { try? files.removeItem(at: root) }
    let entry = root.appendingPathComponent("scenes/intro.html")
    let project = try LocalProject(entry: entry, root: root)
    let watcher = PreviewWatcher(file: entry, project: project)
    let view = WebPreview(project: project, watcher: watcher)
    window.contentView = view
    view.start()
    try Smoke.check(try await Smoke.wait {
        try await view.web.evaluateJavaScript("document.body?.innerText.includes('24 fps')") as? Bool == true
    }, "Watcher receives the trusted page and dependencies")
    var changes = 0
    watcher.start(interval: .milliseconds(50)) { changes += 1 }
    func write(_ text: String, _ path: String) throws {
        try Data(text.utf8).write(to: root.appendingPathComponent(path), options: .atomic)
    }
    try write("{}", "assets/unrelated.json")
    try await Task.sleep(for: .milliseconds(200))
    try Smoke.check(changes == 0, "Ignore edits to unrelated project files")
    for i in 1...5 {
        try write("{\"fps\":\(i),\"duration\":6}", "assets/scene.json")
        try await Task.sleep(for: .milliseconds(15))
    }
    try Smoke.check(try await Smoke.wait { changes == 1 }, "Coalesce rapid atomic replacements of queried JSON")
    for (i, path) in ["assets/layout.css", "assets/label.js", "assets/start.mjs", "assets/wave mark.svg"].enumerated() {
        let url = root.appendingPathComponent(path)
        let data = try Data(contentsOf: url)
        try data.write(to: url, options: .atomic)
        try Smoke.check(try await Smoke.wait { changes == i + 2 }, "Detect same-size replacement of " + path)
    }
    _ = try await view.web.evaluateJavaScript("""
        fetch('/assets/new.json?ts=1').catch(() => window.missingResource = true); void 0
        """)
    try Smoke.check(try await Smoke.wait {
        try await view.web.evaluateJavaScript("window.missingResource === true") as? Bool == true
    }, "Observe missing local resource")
    try write("{}", "assets/new.json")
    try Smoke.check(try await Smoke.wait { changes == 6 }, "Refresh when missing asset becomes available")
    try files.removeItem(at: entry)
    try await Task.sleep(for: .milliseconds(180))
    try Smoke.check(changes == 6, "Retain preview through temporary deletion")
    try write("<article>Updated</article>", "scenes/intro.html")
    try Smoke.check(try await Smoke.wait { changes == 7 }, "Detect recreated HTML file")
    watcher.stop()
    view.stop()
    try write("<article>Stopped</article>", "scenes/intro.html")
    try await Task.sleep(for: .milliseconds(180))
    try Smoke.check(changes == 7, "No callbacks after closing preview")

    let untrusted = try LocalProject(entry: entry, root: nil)
    let single = PreviewWatcher(file: entry, project: untrusted)
    single.record(URL(string: "/assets/new.json", relativeTo: untrusted.address)!.absoluteURL, stamp: nil)
    single.start(interval: .milliseconds(50)) { changes += 1 }
    try write("{\"new\":true}", "assets/new.json")
    try await Task.sleep(for: .milliseconds(180))
    try Smoke.check(changes == 7, "Untrusted page never tracks sibling assets")
    try Data("<article>changed</article>".utf8).write(to: entry)
    try Smoke.check(try await Smoke.wait { changes == 8 }, "Detect in-place change to untrusted HTML")
    single.stop()

    let article = "<article style='height:3500px'>Orca</article><script>window.ran = true</script>"
    try write(article, "scenes/intro.html")
    let first = WebPreview(project: untrusted)
    window.contentView = first
    first.start()
    try Smoke.check(try await Smoke.wait {
        try await first.web.evaluateJavaScript("document.body?.scrollHeight > 3400") as? Bool == true
    }, "Long static article ready")
    _ = try await first.web.evaluateJavaScript("window.scrollTo(0, 840)")
    try Smoke.check(try await Smoke.wait { await first.readingPosition() == 840 },
                    "Read the article scroll position")
    let position = await first.readingPosition()
    first.stop()
    try write(article + "<p>Saved</p>", "scenes/intro.html")
    let next = WebPreview(project: try LocalProject(entry: entry, root: nil))
    window.contentView = next
    var rendered = 0
    next.start(scrollY: position) { rendered += 1 }
    try Smoke.check(try await Smoke.wait {
        try await next.web.evaluateJavaScript("document.body?.innerText.includes('Saved') && scrollY === 840 && !window.ran") as? Bool == true
    }, "Restore reading position after saving without enabling content scripts")
    try Smoke.check(rendered == 1, "Signal the page update once after rendering")
    next.stop()

    let video = root.appendingPathComponent("clip.mp4")
    try files.copyItem(at: assets.appendingPathComponent("landscape.mp4"), to: video)
    let original = MediaPreview(url: video, autoplay: true)
    window.contentView = original
    try Smoke.check(try await Smoke.wait { original.player.currentTime().seconds > 0.35 }, "Start movie before replacement")
    original.togglePlayback()
    let movieWatcher = PreviewWatcher(file: video, project: nil)
    var replaced = false
    movieWatcher.start(interval: .milliseconds(50)) { replaced = true }
    try Data("incomplete".utf8).write(to: video, options: .atomic)
    try await Task.sleep(for: .milliseconds(400))
    try Smoke.check(!replaced, "Keep the current preview while the new MP4 is not playable")
    let start = try Data(contentsOf: assets.appendingPathComponent("landscape.mp4")).prefix(65536)
    try start.write(to: video, options: .atomic)
    try await Task.sleep(for: .milliseconds(400))
    try Smoke.check(!replaced, "Keep the current preview while a fast-start MP4 is still exporting")
    try Data(contentsOf: assets.appendingPathComponent("portrait.mp4")).write(to: video, options: .atomic)
    try Smoke.check(try await Smoke.wait { replaced }, "Detect new export at same movie path")
    movieWatcher.stop()
    let playback = original.playback
    original.stop()
    var movieReady = 0
    let updated = MediaPreview(url: video, autoplay: true, resume: playback) { movieReady += 1 }
    window.contentView = updated
    try Smoke.check(try await Smoke.wait {
        let size = updated.player.currentItem?.presentationSize ?? .zero
        return size.width < size.height && updated.player.rate == 0 &&
            abs(updated.player.currentTime().seconds - (playback?.seconds ?? -1)) < 0.08
    }, "Replacement video retains pause and playhead, reads new orientation")
    try Smoke.check(movieReady == 1, "Signal the replacement movie once when ready")
    updated.stop()
}
