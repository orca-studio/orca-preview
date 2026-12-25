import Cocoa
import AVFoundation

/// Identical read-only audio preview in the app and Quick Look extension.
@MainActor
final class WaveformView: NSView, AVAudioPlayerDelegate {
    private let url: URL
    private let label = NSTextField(labelWithString: String(localized: "Loading waveform…"))
    private var loading: Task<Void, Never>?
    private(set) var waveform: AudioWaveform?
    private(set) var player: AVAudioPlayer?
    private var ticker: Task<Void, Never>?
    private var progress: Double?
    private var resumeAfterScrub: Bool?
    private var draggingWaveform = false
    private(set) lazy var controls = AudioControls(for: self)
    let playhead = CALayer()
    private var plot: NSRect {
        NSRect(x: 20, y: 62, width: bounds.width - 40, height: bounds.height - 116)
    }
    private var presented: Bool

    init(url: URL, presented: Bool = true, onReady: (() -> Void)? = nil) {
        self.url = url
        self.presented = presented
        super.init(frame: .zero)
        wantsLayer = true
        playhead.backgroundColor = NSColor.systemRed.cgColor
        playhead.isHidden = true
        layer?.addSublayer(playhead)
        label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        addSubview(label)
        _ = controls
        loading = Task { [weak self] in
            let result = try? await AudioWaveform.read(url)
            guard !Task.isCancelled, let self else { return }
            self.waveform = result
            self.label.stringValue = result?.summary ?? String(localized: "Can’t read the audio waveform")
            self.needsDisplay = true
            if result != nil {
                self.playIfReady()
                onReady?()
            }
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stopPlayback() } else { playIfReady() }
    }

    func setPresented(_ visible: Bool) {
        presented = visible
        if visible { playIfReady() } else { stopPlayback() }
    }

    // A short effect must not finish while its waveform is still loading.
    private func playIfReady() {
        guard presented, window != nil, waveform != nil, progress == nil else { return }
        seek(to: 0, playing: true)
    }

    private func seek(to fraction: Double, playing: Bool) {
        guard presented, window != nil, waveform != nil, fraction.isFinite else { return }
        let target = min(1, max(0, fraction))
        if target == 1 { stopPlayback(at: 1); return }
        if player == nil {
            guard let sound = try? AVAudioPlayer(contentsOf: url), sound.duration > 0,
                  sound.duration.isFinite else { playbackFailed(); return }
            sound.delegate = self
            sound.volume = controls.volume.floatValue
            sound.enableRate = true
            sound.rate = controls.rate
            player = sound
            controls.show(duration: sound.duration)
        }
        guard let sound = player else { return }
        ticker?.cancel()
        if !playing { sound.pause() }
        sound.currentTime = target * sound.duration
        if playing && !sound.isPlaying && !sound.play() { playbackFailed(); return }
        updateProgress(target)
        guard playing else { return }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
                guard let self, let sound = self.player, sound.isPlaying else { return }
                self.updateProgress(min(1, max(0, sound.currentTime / sound.duration)))
            }
        }
    }

    private func updateProgress(_ value: Double) {
        progress = value
        controls.update(progress: value, isPlaying: player?.isPlaying == true)
        positionPlayhead()
    }

    func togglePlayback() {
        guard let progress, resumeAfterScrub == nil else { return }
        if let player, player.isPlaying {
            ticker?.cancel()
            player.pause()
            updateProgress(player.currentTime / player.duration)
        } else {
            seek(to: progress >= 1 ? 0 : progress, playing: true)
        }
    }

    func skip(by seconds: Double) {
        guard resumeAfterScrub == nil, let progress else { return }
        let length = controls.duration
        guard length > 0 else { return }
        seek(to: progress + seconds / length, playing: player?.isPlaying == true)
    }

    func beginScrubbing() {
        guard let progress, resumeAfterScrub == nil else { return }
        resumeAfterScrub = player?.isPlaying == true || progress == 1
        ticker?.cancel()
        player?.pause()
    }

    func scrub(to fraction: Double) {
        guard progress != nil, fraction.isFinite else { return }
        if resumeAfterScrub != nil {
            updateProgress(min(1, max(0, fraction)))
        } else {
            // Keyboard and accessibility adjustments have no mouse tracking loop.
            seek(to: fraction, playing: player?.isPlaying == true)
        }
    }

    func endScrubbing() {
        guard let playing = resumeAfterScrub, let progress else { return }
        resumeAfterScrub = nil
        seek(to: progress, playing: playing)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard progress != nil, plot.width > 0, plot.insetBy(dx: -4, dy: -4).contains(point) else {
            super.mouseDown(with: event)
            return
        }
        draggingWaveform = true
        beginScrubbing()
        scrub(to: (point.x - plot.minX) / plot.width)
    }

    override func mouseDragged(with event: NSEvent) {
        guard draggingWaveform, plot.width > 0 else { return }
        let point = convert(event.locationInWindow, from: nil)
        scrub(to: (point.x - plot.minX) / plot.width)
    }

    override func mouseUp(with event: NSEvent) {
        guard draggingWaveform else { return }
        mouseDragged(with: event)
        draggingWaveform = false
        endScrubbing()
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if plot.width > 0, plot.height > 0 { addCursorRect(plot, cursor: .resizeLeftRight) }
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        guard player === self.player else { return }
        guard flag else { playbackFailed(); return }
        // AVAudioPlayer resets currentTime when it finishes. Keep the final marker visible.
        stopPlayback(at: 1)
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        if player === self.player { playbackFailed() }
    }

    private func playbackFailed() {
        stopPlayback()
        label.stringValue = [waveform?.summary, String(localized: "Can’t play audio")].compactMap { $0 }.joined(separator: "  ·  ")
    }

    private func stopPlayback(at position: Double? = nil) {
        ticker?.cancel()
        ticker = nil
        player?.delegate = nil
        player?.stop()
        player = nil
        resumeAfterScrub = nil
        draggingWaveform = false
        if let position {
            updateProgress(position)
        } else {
            progress = nil
            controls.hide()
            positionPlayhead()
        }
    }

    func stop() {
        loading?.cancel()
        loading = nil
        setPresented(false)
    }

    deinit {
        loading?.cancel()
        ticker?.cancel()
        player?.stop()
    }

    override func layout() {
        super.layout()
        controls.layout(in: bounds)
        label.frame = NSRect(x: 20, y: bounds.height - 34, width: max(0, controls.labelWidth), height: 18)
        positionPlayhead()
    }

    private func positionPlayhead() {
        let plot = self.plot
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard let progress, plot.width > 0, plot.height > 0 else {
            playhead.isHidden = true
            return
        }
        playhead.frame = NSRect(x: plot.minX + plot.width * progress - 1, y: plot.minY - 4,
                                width: 2, height: plot.height + 8)
        playhead.isHidden = false
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        bounds.fill()
        guard let peaks = waveform?.peaks, !peaks.isEmpty else { return }
        let plot = self.plot
        guard plot.width > 0, plot.height > 0 else { return }
        let columns = min(peaks.count, max(1, Int(plot.width / 2)))
        let step = plot.width / CGFloat(columns)
        let amplitude = plot.height / 2
        let bars = NSBezierPath()
        for i in 0..<columns {
            let range = (i * peaks.count / columns)..<((i + 1) * peaks.count / columns)
            var low: Float = 0
            var high: Float = 0
            for peak in peaks[range] {
                low = min(low, peak.low)
                high = max(high, peak.high)
            }
            let rect = NSRect(x: plot.minX + CGFloat(i) * step,
                              y: plot.midY + CGFloat(low) * amplitude,
                              width: max(1, step - 0.7), height: max(1, CGFloat(high - low) * amplitude))
            bars.appendRect(rect)
        }
        NSColor.controlAccentColor.setFill()
        bars.fill()
    }
}
