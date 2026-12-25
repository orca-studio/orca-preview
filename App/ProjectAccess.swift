import Cocoa

/// Each preview owns the lifetime of its own read grants, including during reloads.
final class PreviewSession: Identifiable {
    let id = UUID()
    let url: URL
    let kind: PreviewKind
    let project: LocalProject?
    var documentHTML: String?
    var scrollY: Double?
    var watcher: PreviewWatcher?
    var playback: MediaPreview.Playback?
    var onReady: (() -> Void)?
    private let scopes: [URL]

    init(file: URL) throws {
        var grants: [URL] = []
        // Until the session has taken ownership, release grants on every
        // failure path (unsupported drop, inaccessible folder, invalid root).
        defer { grants.forEach { $0.stopAccessingSecurityScopedResource() } }
        if file.startAccessingSecurityScopedResource() { grants.append(file) }
        guard let kind = PreviewKind.detect(file) else { throw CocoaError(.fileReadUnsupportedScheme) }
        url = file
        self.kind = kind
        if kind == .html {
            let root = ProjectAccess.acquire(for: file)
            if let root { grants.append(root) }
            project = try LocalProject(entry: file, root: root)
        } else {
            project = nil
        }
        guard FileManager.default.isReadableFile(atPath: file.path),
              kind == .folder || (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        else { throw CocoaError(.fileReadNoPermission) }
        scopes = grants
        grants = []
    }

    deinit { scopes.forEach { $0.stopAccessingSecurityScopedResource() } }
}

enum ProjectAccess {
    private static let key = "trustedProjectBookmarks"
    private static var bookmarks: [String: Data] {
        get { UserDefaults.standard.dictionary(forKey: key) as? [String: Data] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    static func acquire(for entry: URL) -> URL? {
        for (path, data) in bookmarks.sorted(by: { $0.key.count > $1.key.count }) {
            guard LocalProject.contains(entry, in: URL(fileURLWithPath: path, isDirectory: true)) else { continue }
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI],
                                     relativeTo: nil, bookmarkDataIsStale: &stale),
                  url.standardizedFileURL.path == path, LocalProject.contains(entry, in: url),
                  url.startAccessingSecurityScopedResource() else { continue }
            if stale { try? save(url) }
            return url
        }
        return nil
    }

    static func save(_ url: URL) throws {
        let path = url.standardizedFileURL.path
        bookmarks[path] = try url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                                                includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    static func revoke(_ root: URL) { bookmarks[root.standardizedFileURL.path] = nil }
    static func revokeAll() { UserDefaults.standard.removeObject(forKey: key) }

    @MainActor
    static func choose(for entry: URL, in window: NSWindow, completion: @escaping (String?) -> Void) {
        let panel = NSOpenPanel()
        panel.directoryURL = entry.deletingLastPathComponent()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = String(localized: "Trust and Preview")
        panel.message = String(localized: "Select the project folder that contains this page. Pages in the folder can run JavaScript and read web pages, media and data files in the project. Only trust projects you control.")
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            let parts = url.standardizedFileURL.pathComponents
            guard parts.count > 2,
                  !(parts[1] == "Users" && (parts.count == 3 || (parts.count == 4 &&
                    ["Desktop", "Documents", "Downloads", "Library", "Music", "Movies", "Pictures"].contains(parts[3])))),
                  LocalProject.contains(entry, in: url) else {
                completion(String(localized: "Choose the specific project folder containing this HTML file. Avoid granting access to your entire Desktop or Downloads folder."))
                return
            }
            do { try save(url); completion(nil) }
            catch { completion(String(localized: "Couldn’t save project access. Select the folder again.")) }
        }
    }
}
