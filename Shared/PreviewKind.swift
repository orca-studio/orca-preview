import Foundation
import UniformTypeIdentifiers

enum PreviewKind: Equatable {
    case html, movie, audio, document, folder, code

    // Some file extensions have several registered types, depending on installed editors.
    static let codeLanguages = [
        "py": "Python", "pyw": "Python", "pyi": "Python",
        "js": "JavaScript", "mjs": "JavaScript", "cjs": "JavaScript", "jsx": "JavaScript JSX",
        "ts": "TypeScript", "tsx": "TypeScript JSX", "cts": "TypeScript",
        "vue": "Vue", "svelte": "Svelte", "css": "CSS", "scss": "SCSS",
        "swift": "Swift", "m": "Objective-C", "mm": "Objective-C++",
        "c": "C", "h": "C / C++", "cc": "C++", "cpp": "C++", "hpp": "C++", "cs": "C#",
        "go": "Go", "rs": "Rust", "java": "Java", "kt": "Kotlin", "rb": "Ruby",
        "php": "PHP", "lua": "Lua", "sql": "SQL", "sh": "Shell", "bash": "Bash", "zsh": "Zsh"
    ]

    static func detect(_ url: URL) -> PreviewKind? {
        guard url.isFileURL else { return nil }
        // A directory can itself be called "export.mp4". Finder icon views
        // also sometimes omit the trailing slash from directory URLs.
        if let flags = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey]),
           flags.isDirectory == true {
            return flags.isPackage == true || flags.isSymbolicLink == true ? nil : .folder
        }
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "html", "htm": return .html
        case "mp4", "m4v", "mov": return .movie
        case "wav", "mp3", "m4a": return .audio
        case "md", "markdown", "srt", "json": return .document
        default:
            if codeLanguages[ext] != nil { return .code }
            guard !ext.isEmpty, UTType(filenameExtension: ext)?.conforms(to: .sourceCode) == true else { return nil }
            return .code
        }
    }

    // Keep Markdown, subtitles and JSON on the system Quick Look path.
    static func needsFinderBridge(_ url: URL) -> Bool {
        guard let kind = detect(url) else { return false }
        return kind != .document
    }
}

enum BridgeSignal: String, CaseIterable {
    case query, stop, running, permission, unavailable, stopped, openFailed
    case beginNavigation, endNavigation, previous, next, selectionLost, requestPermission

    var name: Notification.Name { Notification.Name("orca-studio.preview.finder." + rawValue) }

    // Only communicate status and navigation commands, never file paths. File access is passed by macOS through Open With.
    func send() {
        DistributedNotificationCenter.default().postNotificationName(name, object: nil,
                                                                     userInfo: nil, deliverImmediately: true)
    }
}
