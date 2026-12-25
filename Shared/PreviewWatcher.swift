import AVFoundation

/// Compare opened files, not directory modification dates. An atomic save can
/// replace the inode without changing either the name or the file size.
struct FileStamp: Equatable, Sendable {
    let inode: ino_t
    let size: off_t
    let seconds: time_t
    let nanoseconds: Int

    init(_ info: stat) {
        inode = info.st_ino
        size = info.st_size
        seconds = info.st_mtimespec.tv_sec
        nanoseconds = info.st_mtimespec.tv_nsec
    }

    static func read(_ url: URL) -> Self? {
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        return Self(info)
    }
}

@MainActor
final class PreviewWatcher {
    private typealias Snapshot = [URL: FileStamp?]
    private let entry: URL
    private let project: LocalProject?
    private var baseline: Snapshot
    private var task: Task<Void, Never>?

    init(file: URL, project: LocalProject?) {
        entry = file
        self.project = project
        baseline = [file: FileStamp.read(file)]
    }

    // Use the exact descriptor WebKit read for the initial stamp. Ignore
    // cache-busting query strings and range requests for the same resource.
    func record(_ request: URL, stamp: FileStamp?) {
        guard let project, project.root != nil, request.host == project.address.host,
              request.path != project.address.path, baseline.count < 512,
              var parts = URLComponents(url: request, resolvingAgainstBaseURL: true) else { return }
        parts.query = nil
        parts.fragment = nil
        guard let url = parts.url, baseline[url] == nil else { return }
        baseline.updateValue(stamp, forKey: url)
    }

    private nonisolated static func sample(_ urls: [URL], project: LocalProject?) async -> Snapshot {
        var result = Snapshot()
        for url in urls {
            if Task.isCancelled { break }
            if url.isFileURL {
                result.updateValue(FileStamp.read(url), forKey: url)
            } else {
                // Reuse the scheme handler's component-by-component, no-symlink
                // lookup for every probe, including resources that were missing.
                let resource = try? project?.resource(at: url)
                result.updateValue(resource?.stamp, forKey: url)
                try? resource?.handle.close()
            }
        }
        return result
    }

    // An encoder can pause for longer than our debounce period before writing
    // the movie header. Leave the previous player in place until AVKit can
    // actually open the replacement and its file stamp has stopped changing.
    private nonisolated static func canReload(_ file: URL, stamp: FileStamp) async -> Bool {
        guard PreviewKind.detect(file) == .movie else { return true }
        let asset = AVURLAsset(url: file)
        guard (try? await asset.load(.isPlayable)) == true,
              let track = try? await asset.loadTracks(withMediaType: .video).first,
              let range = try? await track.load(.timeRange),
              range.duration.seconds.isFinite, range.duration.seconds > 0, !Task.isCancelled
        else { return false }
        // Fast-start MP4 stores its index at the front. Even a small prefix
        // can be "playable", so verify a frame near the end before switching.
        let generator = AVAssetImageGenerator(asset: asset)
        generator.maximumSize = CGSize(width: 32, height: 32)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.25, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = .zero
        let target = range.end - CMTime(seconds: min(0.05, range.duration.seconds / 2), preferredTimescale: 600)
        guard (try? await generator.image(at: target)) != nil else { return false }
        return FileStamp.read(file) == stamp
    }

    func start(interval: Duration = .milliseconds(450), changed: @escaping () -> Void) {
        stop()
        task = Task { [weak self] in
            var pending: Snapshot?
            while !Task.isCancelled {
                do { try await Task.sleep(for: interval) } catch { return }
                guard let self else { return }
                let snapshot = await Self.sample(Array(self.baseline.keys), project: self.project)
                guard !Task.isCancelled else { return }
                // Keep showing the previous version through a temporary unlink,
                // truncation or burst of writes. Wait for two matching samples.
                guard snapshot != self.baseline, snapshot.count == self.baseline.count,
                      let stamp = snapshot[self.entry] ?? nil, stamp.size > 0 else {
                    pending = nil
                    continue
                }
                if pending == snapshot {
                    pending = nil
                    let ready = await Self.canReload(self.entry, stamp: stamp)
                    guard !Task.isCancelled, snapshot.count == self.baseline.count else { continue }
                    // Probe an incomplete movie just once per distinct version.
                    self.baseline = snapshot
                    if ready { changed() }
                } else {
                    pending = snapshot
                }
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    deinit { task?.cancel() }
}
