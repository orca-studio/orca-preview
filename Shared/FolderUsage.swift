import Foundation

/// A point-in-time estimate of allocated blocks. No file contents are read.
struct FolderUsage: Sendable {
    struct Entry: Sendable {
        let name: String
        let directory: Bool
        var bytes: Int64
    }

    var allocated: Int64 = 0
    var logical: Int64 = 0
    var files = 0
    var folders = 0
    var skipped = 0
    var largest: [Entry] = []
    var remaining: Int64 { allocated - largest.reduce(0) { $0 + $1.bytes } }

    private mutating func include(_ entry: Entry) {
        guard entry.name != ".DS_Store" else { return }
        largest.append(entry)
        largest.sort {
            if $0.bytes == $1.bytes { return $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            return $0.bytes > $1.bytes
        }
        if largest.count > 5 { largest.removeLast() }
    }

    // DirectoryEnumerator walks depth first. Keep only the current top-level
    // item, five largest completed items and IDs of multiply-linked files.
    static func scan(_ root: URL, progress: @MainActor (Self) -> Void = { _ in }) async throws -> Self {
        try Task.checkCancellation()
        var base = stat()
        guard lstat(root.path, &base) == 0, base.st_mode & S_IFMT == S_IFDIR else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        var unreadable = 0
        guard let iterator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [],
            options: [], errorHandler: { _, _ in unreadable += 1; return true }) else {
            throw CocoaError(.fileReadNoPermission)
        }
        var usage = Self(allocated: Int64(base.st_blocks) * 512)
        var links = Set<ino_t>()
        var current: Entry?
        var tick = ContinuousClock.now
        while let url = iterator.nextObject() as? URL {
            try Task.checkCancellation()
            let topLevel = iterator.level == 1
            if topLevel, let previous = current {
                usage.include(previous)
                current = nil
            }

            var info = stat()
            guard lstat(url.path, &info) == 0, info.st_dev == base.st_dev else {
                iterator.skipDescendants()
                unreadable += 1
                continue
            }
            let type = info.st_mode & S_IFMT
            let isDirectory = type == S_IFDIR
            if topLevel {
                current = Entry(name: url.lastPathComponent, directory: isDirectory, bytes: 0)
            }
            if isDirectory {
                usage.folders += 1
            } else {
                if type == S_IFLNK { iterator.skipDescendants() }
                usage.files += 1
                if info.st_nlink > 1, !links.insert(info.st_ino).inserted { continue }
                usage.logical += info.st_size
            }
            // Darwin reports st_blocks in 512-byte units, even for APFS.
            let bytes = Int64(info.st_blocks) * 512
            usage.allocated += bytes
            current?.bytes += bytes
            if tick.duration(to: .now) >= .milliseconds(200) {
                var partial = usage
                if let current { partial.include(current) }
                partial.skipped = unreadable
                await progress(partial)
                tick = .now
            }
        }
        try Task.checkCancellation()
        if let current { usage.include(current) }
        usage.skipped = unreadable
        return usage
    }
}
