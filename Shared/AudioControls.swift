import AppKit

/// NSSlider tracks in its own event loop. Pause once per drag and commit on release.
@MainActor
final class AudioScrubber: NSSlider {
    weak var waveform: WaveformView?

    override func mouseDown(with event: NSEvent) {
        waveform?.beginScrubbing()
        defer { waveform?.endScrubbing() }
        super.mouseDown(with: event)
    }
}

@MainActor
final class AudioControls: NSObject {
    let position = AudioScrubber()
    let volume = NSSlider(value: 1, minValue: 0, maxValue: 1, target: nil, action: nil)
    let play = NSButton()
    let back = NSButton()
    let forward = NSButton()
    let speed = NSButton()
    let speaker = NSButton()
    let elapsed = NSTextField(labelWithString: "")
    let total = NSTextField(labelWithString: "")
    private(set) var rate: Float = 1
    private var unmuted: Float = 1
    private weak var waveform: WaveformView?
    private var playing: Bool?
    private(set) var duration: Double = 0
    var labelWidth: CGFloat { loudness.frame.minX - 32 }
    private lazy var transport = capsule([back, play, forward, elapsed, position, total, speed], height: 42)
    private lazy var loudness = capsule([volume, speaker], height: 34)

    init(for waveform: WaveformView) {
        self.waveform = waveform
        super.init()
        for field in [elapsed, total] {
            field.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            field.textColor = .secondaryLabelColor
            field.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        position.minValue = 0
        position.maxValue = 1
        position.waveform = waveform
        for slider in [position, volume] {
            slider.isContinuous = true
            slider.target = self
            slider.action = #selector(slide)
            slider.trackFillColor = .labelColor
            slider.setContentHuggingPriority(.defaultLow, for: .horizontal)
            slider.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        position.setAccessibilityLabel(String(localized: "Playback Position"))
        volume.setAccessibilityLabel(String(localized: "Preview Volume"))
        configure(back, "gobackward.15", String(localized: "Skip Back 15 Seconds"), #selector(skip))
        configure(forward, "goforward.15", String(localized: "Skip Forward 15 Seconds"), #selector(skip))
        configure(play, "play.fill", String(localized: "Play"), #selector(toggle))
        configure(speed, "speedometer", String(localized: "Playback Speed"), #selector(showRates))
        configure(speaker, "speaker.wave.3.fill", String(localized: "Mute"), #selector(mute))
        waveform.addSubview(transport)
        waveform.addSubview(loudness)
        hide()
    }

    private func configure(_ button: NSButton, _ symbol: String, _ title: String, _ action: Selector) {
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        button.symbolConfiguration = .init(pointSize: 17, weight: .medium)
        button.toolTip = title
        button.setAccessibilityLabel(title)
        button.target = self
        button.action = action
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: 28),
            button.heightAnchor.constraint(equalToConstant: 28)
        ])
    }

    private func capsule(_ items: [NSView], height: CGFloat) -> NSView {
        let stack = NSStackView(views: items)
        stack.spacing = 7
        stack.alignment = .centerY
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = height / 2
            glass.contentView = stack
            return glass
        }
        let material = NSVisualEffectView()
        material.blendingMode = .withinWindow
        material.material = .popover
        material.wantsLayer = true
        material.layer?.cornerRadius = height / 2
        material.layer?.masksToBounds = true
        stack.frame = material.bounds
        stack.autoresizingMask = [.width, .height]
        material.addSubview(stack)
        return material
    }

    func layout(in bounds: NSRect) {
        let compact = bounds.width < 435 || duration <= 15
        back.isHidden = compact
        forward.isHidden = compact
        let width = min(194, max(116, bounds.width * 0.28))
        loudness.frame = NSRect(x: bounds.width - width - 10, y: bounds.height - 42, width: width, height: 34)
        transport.frame = NSRect(x: 10, y: 8, width: max(0, bounds.width - 20), height: 42)
    }

    func show(duration: Double) {
        self.duration = duration
        total.stringValue = time(duration)
        loudness.isHidden = false
        transport.isHidden = false
        waveform?.needsLayout = true
    }

    func hide() {
        loudness.isHidden = true
        transport.isHidden = true
    }

    func update(progress: Double, isPlaying: Bool) {
        if position.doubleValue != progress { position.doubleValue = progress }
        let text = time(progress * duration)
        if elapsed.stringValue != text { elapsed.stringValue = text }
        if playing != isPlaying {
            playing = isPlaying
            let title = isPlaying ? String(localized: "Pause") : String(localized: "Play")
            play.image = NSImage(systemSymbolName: isPlaying ? "pause.fill" : "play.fill", accessibilityDescription: title)
            play.setAccessibilityLabel(title)
            play.toolTip = title
        }
    }

    private func time(_ value: Double) -> String {
        if duration < 10 { return String(format: "0:%05.2f", value) }
        let t = Int(value)
        return t < 3600 ? String(format: "%02d:%02d", t / 60, t % 60)
                        : String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60)
    }

    @objc private func toggle() { waveform?.togglePlayback() }

    @objc private func skip(_ sender: NSButton) { waveform?.skip(by: sender === back ? -15 : 15) }

    @objc private func slide(_ sender: NSSlider) {
        if sender === position {
            waveform?.scrub(to: position.doubleValue)
        } else {
            let level = volume.floatValue
            waveform?.player?.volume = level
            if level > 0 { unmuted = level }
            let title = level == 0 ? String(localized: "Unmute") : String(localized: "Mute")
            let symbol = level == 0 ? "speaker.slash.fill" : "speaker.wave.3.fill"
            speaker.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
            speaker.toolTip = title
            speaker.setAccessibilityLabel(title)
        }
    }

    @objc private func mute() {
        volume.floatValue = volume.floatValue == 0 ? unmuted : 0
        slide(volume)
    }

    @objc private func showRates() {
        let menu = NSMenu()
        for multiplier: Float in [0.5, 0.75, 1, 1.25, 1.5, 2] {
            let item = menu.addItem(withTitle: String(format: "%g×", multiplier), action: #selector(setRate), keyEquivalent: "")
            item.representedObject = multiplier
            item.target = self
            item.state = rate == multiplier ? .on : .off
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: speed.bounds.midY), in: speed)
    }

    @objc func setRate(_ item: NSMenuItem) {
        guard let value = item.representedObject as? Float else { return }
        rate = value
        waveform?.player?.rate = value
    }
}
