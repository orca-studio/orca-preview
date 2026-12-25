import AppKit
import WebKit
import AVKit

@main
struct Smoke {
    struct Failed: Error { let reason: String }
    static func check(_ ok: Bool, _ text: String) throws {
        guard ok else { throw Failed(reason: text) }
        print("✓ " + text)
    }

    @MainActor
    static func wait(_ condition: () async throws -> Bool) async throws -> Bool {
        for _ in 0..<75 {
            if try await condition() { return true }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        return false
    }

    @MainActor
    static func run() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        try checkLocalization()
        if CommandLine.arguments.contains("--localization-only") { return }
        try checkFinder()
        let assets = Bundle.main.resourceURL!
        try await checkLayouts(assets)
        let root = assets.appendingPathComponent("Project", isDirectory: true)
        let page = root.appendingPathComponent("scenes/intro.html")
        let project = try LocalProject(entry: page, root: root)
        let plain = try LocalProject(entry: page, root: nil)
        let file = try project.resource(at: project.address)
        try check(try file.bounds("bytes=0-3") == 0..<4 &&
                  file.bounds("bytes=-4") == (file.length-4)..<file.length, "Byte ranges")
        for path in ["/.hidden.json", "/assets/escape.json", "/linked/scene.json", "/assets/..%2fsecret.json",
                     "/assets/%2e%2e/secret.json", "/private.key", "/assets/scene.json%00.png"] {
            let url = URL(string: path, relativeTo: project.address)!.absoluteURL
            try check((try? project.resource(at: url)) == nil, "Deny " + path)
        }
        try check((try? plain.resource(at: project.address)) == nil, "Origin isolation")
        try check((try? plain.resource(at: URL(string: "/assets/scene.json", relativeTo: plain.address)!)) == nil,
                  "No sibling reads without trust")
        let outOfRoot = assets.appendingPathComponent("unrelated.html")
        try check((try? LocalProject(entry: outOfRoot, root: root)) == nil, "Refuse unrelated project grants")
        for invalid in ["bytes=1-0", "bytes=0-3,7-10", "bytes=99999999999-", "bytes=-0"] {
            try check((try? file.bounds(invalid)) == nil, "Reject " + invalid)
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 480),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.setFrameOrigin(NSPoint(x: -15000, y: -15000))
        window.orderFrontRegardless()
        try await checkMenuBar(window)
        try await checkReader()
        for config in [plain, project] {
            let view = WebPreview(project: config)
            window.contentView = view
            view.report = { print("WebKit: " + $0) }
            view.start()
            try check(try await wait {
                try await view.web.evaluateJavaScript("document.querySelector('h1')?.textContent === 'After the tide'") as? Bool == true
            }, "HTML decoded")
            if config.root == nil {
                try check(try await view.web.evaluateJavaScript("!window.booted && document.images[0].naturalWidth === 0") as? Bool == true,
                          "Static preview, no assets")
            } else {
                let ready = try await wait {
                    let js = """
                    getComputedStyle(document.body).getPropertyValue('--loaded') === 'yes'
                    && document.images[0].complete && document.images[0].naturalWidth > 0
                    && document.images[0].getBoundingClientRect().width > 0
                    && document.images[0].getBoundingClientRect().height > 0
                    && document.getElementById('status').textContent === 'Project loaded · 24 fps · 6 s'
                    """
                    return try await view.web.evaluateJavaScript(js) as? Bool == true
                }
                if !ready { print(try await view.web.evaluateJavaScript("document.body.innerText + document.images[0].naturalWidth + typeof window.booted") as Any) }
                try check(ready, "CSS, SVG, classic scripts, module import and fetch")
                _ = try await view.web.evaluateJavaScript("""
                    const video = document.createElement('video');
                    video.src = '/assets/embedded.mp4';
                    video.muted = true;
                    video.playsInline = true;
                    document.body.prepend(video);
                    video.play().catch(e=>window.playError=String(e));void 0
                    """)
                let played = try await wait {
                    try await view.web.evaluateJavaScript("document.querySelector('video').currentTime>0.1") as? Bool == true
                }
                if !played {
                    print(try await view.web.evaluateJavaScript("String(window.playError)+' '+document.querySelector('video')?.error?.message") as Any)
                }
                try check(played, "MP4 embedded in a local HTML project")
                _ = try await view.web.evaluateJavaScript("""
                  window.denied = false;
                  document.addEventListener('securitypolicyviolation',e=>{if(e.effectiveDirective==='connect-src')window.denied=true});
                  fetch('https://offline.invalid/block-me').catch(()=>{});void 0
                  """)
                try check(try await wait { try await view.web.evaluateJavaScript("window.denied") as? Bool == true },
                          "CSP blocks remote fetch")
            }
            view.stop()
        }
        let generated = WebPreview()
        window.contentView = generated
        generated.start(html:"<html><head></head><body><h1>Rendered</h1><script>window.ran=true</script></body></html>")
        try check(try await wait {
            try await generated.web.evaluateJavaScript("document.body?.innerText === 'Rendered' && !window.ran") as? Bool == true
        }, "Quick Look text renderer, JS off")
        generated.stop()
        try await checkSubtitles(window)
        try await checkRefresh(assets, window: window)
        try await checkCodePreview(window)
        try await checkAudio(assets, window: window)
        try await checkFolders(window)
        var badMovieReady = false
        let bad = MediaPreview(url: assets.appendingPathComponent("broken.mp4"), autoplay: true) { badMovieReady = true }
        window.contentView = bad
        try check(try await wait {
            bad.player.currentItem?.status == .failed && bad.subviews.compactMap { $0 as? NSTextField }
                .contains { $0.stringValue.contains(chinese ? "无法播放" : "Can’t play") && !$0.isHidden }
        }, "Damaged MP4 reports an error")
        try check(!badMovieReady, "Damaged movie cannot signal a successful update")
        bad.stop()
        for name in ["landscape.mp4", "portrait.mp4"] {
            let film = MediaPreview(url: assets.appendingPathComponent(name), autoplay: true)
            window.contentView = film
            try check(try await wait {
                film.player.currentTime().seconds > 0.25 && (film.player.currentItem?.presentationSize.height ?? 0) > 0
            }, name + " auto play")
            let size = film.player.currentItem!.presentationSize
            try check(name == "landscape.mp4" ? size.width > size.height : size.height > size.width, "Video aspect")
            film.togglePlayback()
            try check(film.player.rate == 0, "Pause")
            try await Task.sleep(nanoseconds: 100_000_000)
            let start = film.player.currentTime().seconds
            film.step(1)
            try check(try await wait { film.player.currentTime().seconds > start + 0.01 }, "Frame step")
            film.looping = true
            let duration = film.player.currentItem!.duration.seconds
            await film.player.seek(to: CMTime(seconds: duration - 0.2, preferredTimescale: 600),
                                   toleranceBefore: .zero, toleranceAfter: .zero)
            film.player.play()
            try check(try await wait { film.player.currentTime().seconds < 1 && film.player.rate > 0 }, "Repeat")
            film.stop()
            try check(film.player.currentItem == nil && film.player.rate == 0, "Stop and release")
        }
        window.orderOut(nil)
    }

    @MainActor
    static func main() async {
        do { try await run(); exit(0) }
        catch { print("FAIL", error); exit(1) }
    }
}
