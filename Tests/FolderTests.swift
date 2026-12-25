import SwiftUI

@MainActor
func checkFolders(_ window: NSWindow) async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    func blocks(_ url: URL) throws -> Int64 {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { throw CocoaError(.fileReadUnknown) }
        return Int64(info.st_blocks) * 512
    }
    let empty = try await FolderUsage.scan(root)
    let session = try PreviewSession(file: root)
    try Smoke.check(session.kind == .folder && session.project == nil, "Folder preview never grants HTML project trust")
    try Smoke.check(empty.folders == 0 && empty.files == 0 && empty.largest.isEmpty,
                    "Empty folder summary")
    let folder = root.appendingPathComponent("export.mp4", isDirectory: true)
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    let disguised = URL(fileURLWithPath: folder.path, isDirectory: false)
    try Smoke.check(PreviewKind.detect(disguised) == .folder && PreviewKind.needsFinderBridge(folder),
                    "Directory detection takes precedence over a media extension")
    try Smoke.check(!PreviewKind.needsFinderBridge(Bundle.main.bundleURL),
                    "Leave application packages to Finder")
    let layout = await PreviewLayout.resolve(folder)
    try Smoke.check(layout == .folder && layout.size(on: CGSize(width: 1440, height: 900)).height >= 420,
                    "Dedicated folder layout")
    let file = folder.appendingPathComponent("a.dat")
    let second = folder.appendingPathComponent("hard-link")
    let link = root.appendingPathComponent("loop")
    let hidden = root.appendingPathComponent(".hidden")
    let sparse = root.appendingPathComponent("sparse")
    try Data(repeating: 1, count: 128 * 1024).write(to: file)
    try fm.linkItem(at: file, to: second)
    try fm.createSymbolicLink(at: link, withDestinationURL: root)
    try Data([1, 2, 3]).write(to: hidden)
    try Data().write(to: sparse)
    let handle = try FileHandle(forWritingTo: sparse)
    try handle.truncate(atOffset: 64 * 1024 * 1024)
    try handle.close()
    let data = try await FolderUsage.scan(root)
    let expected = try [root, folder, file, link, hidden, sparse].map(blocks).reduce(0, +)
    try Smoke.check(data.allocated == expected && data.logical > data.allocated && data.skipped == 0,
                    "Match allocated blocks, count hard links once and distinguish sparse file length")
    try Smoke.check(data.files == 5 && data.folders == 1 && data.largest.first?.name == folder.lastPathComponent,
                    "Recursive folder totals, hidden files and symlink cycle protection")
    for n in 0..<12 {
        try Data(repeating: 2, count: 4096).write(to: root.appendingPathComponent("file-\(n)"))
    }
    let many = try await FolderUsage.scan(root)
    try Smoke.check(many.largest.count == 5 && many.remaining > 0 &&
                    many.largest.map(\.bytes) == many.largest.map(\.bytes).sorted(by: >),
                    "Top five with remaining disk usage")
    let cancelled = Task { try await FolderUsage.scan(root) }
    cancelled.cancel()
    do {
        _ = try await cancelled.value
        throw Smoke.Failed(reason: "Cancelled folder scan continued")
    } catch is CancellationError {
        try Smoke.check(true, "Folder scan cancellation")
    }
    let host = NSHostingView(rootView: FolderPreview(url: root, snapshot: many))
    host.sizingOptions = []
    window.contentView = host
    try await Task.sleep(for: .milliseconds(200))
    host.layoutSubtreeIfNeeded()
    try Smoke.check(host.fittingSize.height <= layout.minimum.height,
                    "Folder summary fits within the default preview height")
    window.contentView = nil
}
