import AVKit

@MainActor
final class MediaPreview: NSView {
    let player: AVPlayer
    private let controls = AVPlayerView()
    private let message = NSTextField(wrappingLabelWithString: String(localized: "Loading…"))
    private var observation: NSKeyValueObservation?
    private var ending: NSObjectProtocol?
    var looping = false

    struct Playback {
        let seconds: Double
        let playing: Bool
    }

    var playback: Playback? {
        guard player.currentItem?.status == .readyToPlay else { return nil }
        return Playback(seconds: player.currentTime().seconds, playing: player.timeControlStatus != .paused)
    }

    init(url: URL, autoplay: Bool, resume: Playback? = nil, onReady: (() -> Void)? = nil) {
        let item = AVPlayerItem(url: url)
        player = AVPlayer(playerItem: item)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        controls.player = player
        controls.controlsStyle = .inline
        controls.videoGravity = .resizeAspect
        controls.autoresizingMask = [.width, .height]
        controls.allowsPictureInPicturePlayback = false
        addSubview(controls)
        message.textColor = .white
        message.alignment = .center
        message.translatesAutoresizingMaskIntoConstraints = false
        addSubview(message)
        NSLayoutConstraint.activate([
            message.centerXAnchor.constraint(equalTo: centerXAnchor),
            message.centerYAnchor.constraint(equalTo: centerYAnchor),
            message.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, multiplier: 0.8)
        ])
        observation = item.observe(\.status, options: [.initial, .new]) { [weak self] _, _ in
            DispatchQueue.main.async {
                guard let self, let item = self.player.currentItem else { return }
                switch item.status {
                case .readyToPlay:
                    guard !self.message.isHidden else { return }
                    self.message.isHidden = true
                    if let time = resume?.seconds, time.isFinite, time > 0, time < item.duration.seconds {
                        self.player.seek(to: CMTime(seconds: time, preferredTimescale: 600),
                                         toleranceBefore: .zero, toleranceAfter: .zero)
                    }
                    if resume?.playing ?? autoplay { self.player.play() }
                    onReady?()
                case .failed:
                    self.message.stringValue = String(localized: "Can’t play this file. Check that it’s complete or convert it to H.264 with AAC audio.")
                default: break
                }
            }
        }
        ending = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification,
                                                         object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.looping, self.player.currentItem != nil else { return }
                self.player.seek(to: .zero)
                self.player.play()
            }
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    func togglePlayback() {
        if player.timeControlStatus == .paused {
            if let item = player.currentItem, item.currentTime() >= item.duration {
                player.seek(to: .zero)
            }
            player.play()
        } else {
            player.pause()
        }
    }

    func step(_ count: Int) {
        player.pause()
        player.currentItem?.step(byCount: count)
    }

    func stop() {
        observation = nil
        if let ending { NotificationCenter.default.removeObserver(ending) }
        ending = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        controls.player = nil
    }

    deinit {
        if let ending { NotificationCenter.default.removeObserver(ending) }
    }
}
