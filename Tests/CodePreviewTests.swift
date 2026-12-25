import SwiftUI

@MainActor
func checkCodePreview(_ window: NSWindow) async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let sample = folder.appendingPathComponent("录制 demo #1.PY")
    try Data("SOURCE_MUST_STAY_HIDDEN".utf8).write(to: sample)
    let session = try PreviewSession(file: sample)
    let layout = await PreviewLayout.resolve(sample)
    try Smoke.check(session.kind == .code && layout == .code && session.documentHTML == nil && session.project == nil,
                    "Source files get a compact preview without project access or HTML")
    try Smoke.check(["py", "JS", "jsx", "mjs", "ts", "tsx", "sh", "go", "rs", "swift"].allSatisfy {
        let url = folder.appendingPathComponent("demo." + $0)
        return PreviewKind.detect(url) == .code && PreviewKind.needsFinderBridge(url)
    }, "Source files route through Finder Space")
    try Smoke.check(PreviewKind.detect(folder.appendingPathComponent("data.json")) == .document &&
                    PreviewKind.detect(folder.appendingPathComponent("demo.html")) == .html &&
                    PreviewKind.detect(folder.appendingPathComponent("notes.txt")) == nil,
                    "Code routing preserves existing document and HTML handlers")
    let data = ["com.microsoft.VSCode": "Code", "dev.zed.Zed": "Zed", "com.apple.TextEdit": "TextEdit"]
    let editors = CodeEditor.installed(for: sample) { id in data[id].map { folder.appendingPathComponent($0) } }
    try Smoke.check(editors.map(\.name) == ["VS Code", "Zed"] && editors[1].application.lastPathComponent == "Zed",
                    "Only detected editors appear, VS Code and Zed first")
    let fallback = CodeEditor.installed(for: sample) { $0 == "com.apple.TextEdit" ? folder : nil }
    try Smoke.check(fallback.map(\.name) == [Smoke.chinese ? "文本编辑" : "TextEdit"] && CodeEditor.installed(for: sample) { _ in nil }.isEmpty,
                    "TextEdit fallback and no phantom apps")
    let preview = CodePreview(url: sample)
    try Smoke.check(preview.url == sample && preview.summary.contains("Python") &&
                    !preview.summary.contains("SOURCE_MUST_STAY_HIDDEN"),
                    "Metadata and original URL only")
    print("Local editors:", preview.editors.map(\.name))
    let host = NSHostingView(rootView: preview)
    window.contentView = host
    try await Task.sleep(for: .milliseconds(150))
    host.layoutSubtreeIfNeeded()
    try Smoke.check(host.fittingSize.height <= layout.minimum.height, "Code preview fits compact window")
    window.contentView = nil
}
