import AppKit

@MainActor
func checkLayouts(_ fixtures: URL) async throws {
    let display = CGSize(width: 3008, height: 1662)
    let chrome: CGFloat = 32
    let article = PreviewLayout.classifyHTML("<main><article><p>正文</p></article></main>", name: "index")
    let paragraphs = String(repeating: "<p>paragraph</p>", count: 10)
    try Smoke.check(article == .article &&
                    PreviewLayout.classifyHTML(paragraphs, name: "index") == .article,
                    "Article, including paragraphs without an article element")
    try Smoke.check(PreviewLayout.classifyHTML("<article class='slide'>\(paragraphs)</article>", name: "index") == .slides &&
                    PreviewLayout.classifyHTML("<main></main>", name: "demo-deck") == .slides,
                    "Slide markup and filename")
    try Smoke.check(PreviewLayout.classifyHTML("<script>let s = '<article>'</script><main>App</main>", name: "index") == .web,
                    "Skip templates in scripts")
    try Smoke.check(article.size(on: display, chrome: chrome) == CGSize(width: 840, height: 1381) &&
                    PreviewLayout.slides.size(on: display) == CGSize(width: 1280, height: 720) &&
                    PreviewLayout.web.size(on: display) == CGSize(width: 1120, height: 700),
                    "Reading frame at 85 percent, 16:9 and 16:10")
    let wide = await PreviewLayout.resolve(fixtures.appendingPathComponent("landscape.mp4"))
    let tall = await PreviewLayout.resolve(fixtures.appendingPathComponent("portrait.mp4"))
    let rotated = await PreviewLayout.resolve(fixtures.appendingPathComponent("rotated.mp4"))
    try Smoke.check(wide == .video(aspect: 16.0 / 9) && tall == .video(aspect: 9.0 / 16) && tall == rotated,
                    "Landscape, portrait and rotated track geometry")
    let key = "OrcaTests." + UUID().uuidString
    let prefs = UserDefaults(suiteName: key)!
    defer { prefs.removePersistentDomain(forName: key) }
    let manual = CGSize(width: 934, height: 1084)
    article.remember(manual, defaults: prefs)
    wide.remember(CGSize(width: 1000, height: 563), defaults: prefs)
    try Smoke.check(article.rememberedSize(defaults: prefs) == manual &&
                    PreviewLayout.web.rememberedSize(defaults: prefs) == nil &&
                    PreviewLayout.slides.rememberedSize(defaults: prefs) == nil &&
                    wide.rememberedSize(defaults: prefs)?.width == 1000 && tall.rememberedSize(defaults: prefs) == nil,
                    "Remember only the resized category")
    let classic = PreviewLayout.video(aspect: 4.0 / 3)
    try Smoke.check(classic.size(on: display, saved: classic.rememberedSize(defaults: prefs)) == CGSize(width: 1000, height: 750),
                    "Reapply landscape width to a different movie aspect")
    for layout in [article, .slides, .web, .audio, .code, .markdown, .subtitles, .data, wide, tall] {
        let size = layout.size(on: CGSize(width: 1024, height: 690), chrome: 32,
                               saved: CGSize(width: 5000, height: 4000))
        try Smoke.check(size.width <= 992 && size.height <= 626 && size.width > 0 && size.height > 0,
                        "Constrain \(layout) to a smaller screen")
    }
    let compact = tall.size(on: CGSize(width: 1200, height: 680), chrome: chrome)
    try Smoke.check(abs(compact.width / compact.height - 9.0 / 16) < 0.002,
                    "Small screens can use narrow portrait windows")
}
