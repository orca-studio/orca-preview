import Foundation

/// An isolated origin for a single preview. Only a user-selected root enables scripts.
struct LocalProject {
    enum Failure: Error { case denied, missing, range }
    static let scheme = "orca-local"
    let entry: URL
    let root: URL?
    let address: URL
    let policy: String

    private static let mime = [
        "html":"text/html", "htm":"text/html", "css":"text/css",
        "js":"application/javascript", "mjs":"application/javascript", "json":"application/json",
        "xml":"application/xml", "csv":"text/csv", "txt":"text/plain", "vtt":"text/vtt",
        "png":"image/png", "jpg":"image/jpeg", "jpeg":"image/jpeg", "svg":"image/svg+xml",
        "webp":"image/webp", "avif":"image/avif", "gif":"image/gif", "ico":"image/x-icon",
        "woff2":"font/woff2", "woff":"font/woff", "ttf":"font/ttf", "otf":"font/otf",
        "mp4":"video/mp4", "m4v":"video/mp4", "webm":"video/webm", "mov":"video/quicktime",
        "m4a":"audio/mp4", "wav":"audio/wav", "mp3":"audio/mpeg", "ogg":"audio/ogg",
    ]

    static func contains(_ file: URL, in root: URL) -> Bool {
        let dirs = root.standardizedFileURL.pathComponents
        let path = file.standardizedFileURL.pathComponents
        return path.count > dirs.count && path.starts(with: dirs)
    }

    init(entry: URL, root: URL?) throws {
        guard PreviewKind.detect(entry) == .html else { throw Failure.denied }
        let file = entry.standardizedFileURL
        self.entry = file
        self.root = root?.standardizedFileURL
        var parts = URLComponents()
        parts.scheme = Self.scheme
        parts.host = UUID().uuidString.lowercased()
        if let root = self.root {
            guard Self.contains(file, in: root) else { throw Failure.denied }
            parts.path = "/" + file.pathComponents.dropFirst(root.pathComponents.count).joined(separator: "/")
        } else {
            parts.path = "/index.html"
        }
        guard let url = parts.url else { throw Failure.denied }
        address = url
        let local = Self.scheme + ":"
        let scripts = root == nil ? "'none'" : local + " 'unsafe-inline'"
        policy = [
            "default-src 'none'", "script-src \(scripts)", "style-src \(local) 'unsafe-inline'",
            "img-src \(local) data: blob:", "media-src \(local) data: blob:", "font-src \(local) data:",
            "connect-src \(local)", "object-src 'none'", "frame-src 'none'", "worker-src 'none'",
            "form-action 'none'", "base-uri 'none'", "frame-ancestors 'none'"
        ].joined(separator: "; ")
    }

    struct Resource {
        let handle: FileHandle
        let stamp: FileStamp
        var length: Int64 { stamp.size }
        let type: String

        func bounds(_ range: String?) throws -> Range<Int64> {
            guard let range else { return 0..<length }
            guard range.hasPrefix("bytes=") else { throw Failure.range }
            let fields = range.dropFirst(6).split(separator: "-", omittingEmptySubsequences: false)
            guard fields.count == 2, length > 0 else { throw Failure.range }
            if fields[0].isEmpty {
                guard let suffix = Int64(fields[1]), suffix > 0 else { throw Failure.range }
                return max(0, length - suffix)..<length
            }
            guard let first = Int64(fields[0]), first >= 0, first < length else { throw Failure.range }
            if fields[1].isEmpty { return first..<length }
            guard let last = Int64(fields[1]), last >= first else { throw Failure.range }
            return first..<(min(last, length - 1) + 1)
        }
    }

    func resource(at url: URL) throws -> Resource {
        guard url.scheme == Self.scheme, url.host == address.host, url.port == nil,
              url.user == nil, url.password == nil else { throw Failure.denied }
        let fd: Int32
        let mime: String
        let flags = O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW
        if let root {
            // Walk each component relative to the previous open directory. A symlink
            // replacement between validation and open cannot leave the chosen root.
            let parts = url.path(percentEncoded: true).dropFirst().split(separator: "/")
            var dir = open(root.path, flags | O_DIRECTORY)
            guard dir >= 0 else { throw Failure.missing }
            defer { close(dir) }
            func component(_ part: Substring) throws -> String {
                guard let value = part.removingPercentEncoding, !value.isEmpty, !value.hasPrefix("."),
                      !value.contains("/"), !value.contains("\\"), !value.contains("\0") else { throw Failure.denied }
                return value
            }
            guard let last = parts.last else { throw Failure.denied }
            let name = try component(last)
            guard let type = Self.mime[(name as NSString).pathExtension.lowercased()] else { throw Failure.denied }
            mime = type
            for part in parts.dropLast() {
                let next = openat(dir, try component(part), flags | O_DIRECTORY)
                guard next >= 0 else { throw Failure.missing }
                close(dir)
                dir = next
            }
            fd = openat(dir, name, flags)
        } else {
            guard url.path == address.path else { throw Failure.denied }
            mime = "text/html"
            fd = open(entry.path, flags)
        }
        guard fd >= 0 else { throw Failure.missing }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
            close(fd)
            throw Failure.denied
        }
        return Resource(handle: FileHandle(fileDescriptor: fd, closeOnDealloc: true),
                        stamp: FileStamp(info), type: mime)
    }
}
