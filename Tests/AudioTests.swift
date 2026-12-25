import AVKit

@MainActor
func checkAudio(_ assets: URL, window: NSWindow) async throws {
    for name in ["long.wav", "silent.mp3", "silent.m4a"] {
        let url = assets.appendingPathComponent(name)
        var loaded = 0
        let view = WaveformView(url: url) { loaded += 1 }
        window.contentView = view
        try Smoke.check(try await Smoke.wait { view.waveform != nil }, "Decode " + name)
        try Smoke.check(loaded == 1, "Waveform signals completion once for " + name)
        guard let audio = view.waveform else { throw Smoke.Failed(reason: "Missing audio") }
        try Smoke.check(!audio.peaks.isEmpty && audio.peaks.count <= 2048 &&
                        audio.peaks.allSatisfy { $0.low == 0 && $0.high == 0 },
                        "Bounded, silent waveform for " + name)
        view.layoutSubtreeIfNeeded()
        let controls = view.controls
        try Smoke.check(controls.position.window === window && controls.volume.window === window &&
                        controls.position.frame.width > 100 && controls.volume.frame.width > 50 &&
                        controls.play.image != nil && controls.speed.image != nil,
                        "Audio progress, volume and buttons fit for " + name)
        try Smoke.check(try await Smoke.wait {
            view.player?.isPlaying == true && !view.playhead.isHidden && view.playhead.frame.midX > 20
        }, "Autoplay advances the playhead for " + name)
        guard let player = view.player else { throw Smoke.Failed(reason: "Missing player") }
        try Smoke.check(player.volume > 0 && player.numberOfLoops == 0 &&
                        view.playhead.backgroundColor == NSColor.systemRed.cgColor &&
                        view.playhead.superlayer === view.layer, "Audible single play with a red line for " + name)
        if name == "long.wav" {
            try Smoke.check(audio.summary.contains("2:10") && audio.summary.contains("48000 Hz") &&
                            audio.summary.contains(Smoke.chinese ? "立体声" : "Stereo"), "Long stereo WAV metadata")
            try await testAudioControls(view, player)
        }
        if name == "silent.mp3" {
            window.contentView = nil
        } else {
            view.stop()
        }
        try Smoke.check(!player.isPlaying && view.playhead.isHidden, "Stop when dismissed for " + name)
    }

    for name in ["short.mp3", "short.wav"] {
        let view = WaveformView(url: assets.appendingPathComponent(name), presented: false)
        window.contentView = view
        try Smoke.check(try await Smoke.wait { view.waveform != nil } && view.player == nil,
                        "Quick Look preparation is silent until presented for " + name)
        view.controls.volume.floatValue = 0
        view.setPresented(true)
        guard let player = view.player else { throw Smoke.Failed(reason: "Short audio did not start") }
        try Smoke.check(try await Smoke.wait {
            player.isPlaying && view.playhead.frame.midX > 20 && view.playhead.frame.midX < view.bounds.width - 20
        }, "Playhead moves during a subsecond effect for " + name)
        try Smoke.check(try await Smoke.wait {
            !player.isPlaying && view.player == nil && !view.playhead.isHidden &&
                abs(view.playhead.frame.midX - (view.bounds.width - 20)) < 0.01
        }, "Playhead remains at the end for " + name)
        view.setPresented(true)
        try Smoke.check(view.player == nil, "No replay on duplicate appearance for " + name)
        try Smoke.check(view.controls.back.isHidden && view.controls.forward.isHidden &&
                        view.controls.position.doubleValue == 1 && view.controls.total.stringValue != "00:00",
                        "Compact subsecond timeline for " + name)
        view.controls.play.sendAction(view.controls.play.action, to: view.controls.play.target)
        try Smoke.check(view.player?.isPlaying == true && view.controls.position.doubleValue < 1 &&
                        view.player?.volume == 0, "Replay retains preview volume for " + name)
        view.setPresented(false)
        try Smoke.check(view.playhead.isHidden, "Clear marker on Quick Look dismissal for " + name)
        view.stop()
    }

    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
    defer { try? FileManager.default.removeItem(at: url) }
    do {
        let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
        var settings = format.settings
        settings[AVLinearPCMIsNonInterleaved] = false
        let file = try AVAudioFile(forWriting: url, settings: settings)
        let data = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16_385)!
        data.frameLength = data.frameCapacity
        for channel in 0..<2 {
            let samples = data.floatChannelData![channel]
            samples.update(repeating: 0, count: Int(data.frameLength))
            // One calibration impulse in the final partial block, opposite polarities.
            samples[16_384] = channel == 0 ? 0.75 : -0.75
        }
        try file.write(from: data)
    }
    let peaks = try await AudioWaveform.read(url).peaks
    try Smoke.check(peaks.last?.low == -0.75 && peaks.last?.high == 0.75 &&
                    peaks.dropLast().allSatisfy { $0.low == 0 && $0.high == 0 },
                    "Opposite stereo peaks survive in the last partial block")
    var falseUpdates = 0
    let broken = WaveformView(url: assets.appendingPathComponent("broken.wav")) { falseUpdates += 1 }
    window.contentView = broken
    try Smoke.check(try await Smoke.wait {
        (broken.subviews.first as? NSTextField)?.stringValue == (Smoke.chinese ? "无法读取音频波形" : "Can’t read the audio waveform")
    }, "Corrupt audio has a readable fallback")
    broken.stop()
    let cancelled = WaveformView(url: url) { falseUpdates += 1 }
    cancelled.stop()
    try await Task.sleep(for: .milliseconds(80))
    try Smoke.check(cancelled.waveform == nil && cancelled.player == nil && cancelled.playhead.isHidden,
                    "No stale waveform or playback after a quick switch")
    try Smoke.check(falseUpdates == 0, "Failed or cancelled audio cannot signal an update")
}

@MainActor
private func testAudioControls(_ view: WaveformView, _ player: AVAudioPlayer) async throws {
    let controls = view.controls
    func use(_ control: NSControl) {
        control.sendAction(control.action, to: control.target)
    }
    // The slider updates synchronously. The audio device can still be priming
    // or already playing at 1.5× by the time we sample its clock.
    func checkPlayback(from target: TimeInterval, _ message: String, action: () -> Void) async throws {
        let start = ProcessInfo.processInfo.systemUptime
        action()
        try Smoke.check(abs(controls.position.doubleValue * player.duration - target) < 0.05,
                        "Playhead positioned at \(target)s")
        let resumed = try await Smoke.wait {
            let elapsed = ProcessInfo.processInfo.systemUptime - start
            let progress = player.currentTime - target
            return player.isPlaying && progress > 0 && progress <= elapsed * Double(player.rate) + 0.15
        }
        try Smoke.check(resumed, "\(message) (at \(player.currentTime)s, playing: \(player.isPlaying))")
    }
    try Smoke.check(!controls.back.isHidden && !controls.forward.isHidden &&
                    controls.total.stringValue == "02:10", "Long audio exposes 15 second skips")
    use(controls.play)
    try Smoke.check(!player.isPlaying, "Pause from the playback bar")
    try Smoke.check(controls.play.toolTip == (Smoke.chinese ? "播放" : "Play") &&
                    controls.back.toolTip == (Smoke.chinese ? "后退 15 秒" : "Skip Back 15 Seconds"),
                    "Playback controls use localized labels")
    controls.position.doubleValue = 0.5
    use(controls.position)
    try Smoke.check(abs(player.currentTime - 65) < 0.05 && !player.isPlaying &&
                    abs(view.playhead.frame.midX - view.bounds.midX) < 0.1 &&
                    controls.elapsed.stringValue == "01:05", "Paused seek syncs time and waveform")
    use(controls.forward)
    try Smoke.check(abs(player.currentTime - 80) < 0.05, "Advance by 15 seconds")
    use(controls.back)
    try Smoke.check(abs(player.currentTime - 65) < 0.05, "Go back by 15 seconds")
    controls.volume.floatValue = 0.25
    use(controls.volume)
    try Smoke.check(player.volume == 0.25, "Preview volume")
    use(controls.speaker)
    try Smoke.check(player.volume == 0, "Mute preview")
    use(controls.speaker)
    try Smoke.check(player.volume == 0.25, "Unmute restores preview volume")
    let rate = NSMenuItem()
    rate.representedObject = Float(1.5)
    controls.setRate(rate)
    try Smoke.check(player.rate == 1.5, "Playback rate")
    func event(_ type: NSEvent.EventType, at fraction: Double) -> NSEvent {
        let point = NSPoint(x: 20 + (view.bounds.width - 40) * fraction, y: view.bounds.midY)
        return NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [],
                                  timestamp: 0, windowNumber: view.window!.windowNumber, context: nil,
                                  eventNumber: 0, clickCount: 1, pressure: 1)!
    }
    // Exercise only this offscreen test view. Nothing goes into the system event queue.
    view.mouseDown(with: event(.leftMouseDown, at: 0.25))
    view.mouseDragged(with: event(.leftMouseDragged, at: 0.75))
    try Smoke.check(controls.position.doubleValue == 0.75, "Waveform drag follows the pointer")
    view.mouseUp(with: event(.leftMouseUp, at: 0.75))
    try Smoke.check(abs(player.currentTime - 97.5) < 0.05 && !player.isPlaying, "Drag preserves pause")
    try await checkPlayback(from: 97.5, "Play before scrubbing") { use(controls.play) }
    view.beginScrubbing()
    controls.position.doubleValue = 0.2
    use(controls.position)
    try Smoke.check(!player.isPlaying && controls.elapsed.stringValue == "00:26", "Drag previews timestamp")
    try await checkPlayback(from: 26, "Resume after dragging") { view.endScrubbing() }
    view.mouseDown(with: event(.leftMouseDown, at: 0.5))
    try await checkPlayback(from: 65, "Click waveform to listen from there") {
        view.mouseUp(with: event(.leftMouseUp, at: 0.5))
    }
}
