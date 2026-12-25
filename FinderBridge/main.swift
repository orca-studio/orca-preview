import Cocoa
import ApplicationServices

final class Bridge: NSObject, NSApplicationDelegate {
    private let host = Bundle.main.bundleURL.deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var finder: NSRunningApplication?
    private var selection: FinderSelection<AXUIElement>?
    private var navigation: (cursor: FinderSelection<AXUIElement>.Cursor, url: URL)?
    private var pendingOpen: DispatchWorkItem?
    private var status: BridgeSignal = .stopped {
        didSet { if oldValue != status { status.send() } }
    }
    private var timer: Timer?
    private var consumed = false

    private var hostApp: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "orca-studio.preview")
            .first { $0.bundleURL?.standardizedFileURL == host.standardizedFileURL }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard hostApp != nil else { NSApp.terminate(nil); return }
        let center = DistributedNotificationCenter.default()
        center.addObserver(self, selector: #selector(quit), name: BridgeSignal.stop.name, object: nil)
        center.addObserver(self, selector: #selector(reply), name: BridgeSignal.query.name, object: nil)
        center.addObserver(self, selector: #selector(endNavigation), name: BridgeSignal.endNavigation.name, object: nil)
        for command in [BridgeSignal.previous, .next] {
            center.addObserver(self, selector: #selector(move(_:)), name: command.name, object: nil)
        }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspace.addObserver(self, selector: #selector(finderChanged(_:)), name: name, object: nil)
        }
        workspace.addObserver(self, selector: #selector(reconnect), name: NSWorkspace.didWakeNotification, object: nil)
        center.addObserver(self, selector: #selector(prompt), name: BridgeSignal.requestPermission.name, object: nil)
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.05)
        update()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.update() }
    }

    @objc private func finderChanged(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.bundleIdentifier == "com.apple.finder" else { return }
        update()
    }

    @objc private func reconnect() {
        // A port can still look valid after sleep but no longer receive events.
        disconnect()
        update()
    }

    private func hasFinderAccess(prompt: Bool = false) -> Bool {
        var options: [String: Any] = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt]
        if #available(macOS 27.3, *) {
            // Public kAXTrustedCheckOptionTargetBundleIdentifier, also for builds with the 27.0 SDK.
            // A grant for another app alone can make AXIsProcessTrusted() return true.
            options["AXTrustedCheckOptionTargetBundleIdentifier"] = "com.apple.finder"
        }
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    @objc private func prompt() {
        guard hostApp?.isActive == true, !hasFinderAccess() else { return }
        _ = hasFinderAccess(prompt: true)
    }

    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func reply() { status.send() }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        disconnect()
        BridgeSignal.stopped.send()
    }

    private func disconnect() {
        if navigation != nil {
            endNavigation()
            BridgeSignal.selectionLost.send()
        }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil
        tap = nil
        finder = nil
        selection = nil
        consumed = false
    }

    private func update() {
        guard hostApp != nil else { quit(); return }
        guard hasFinderAccess() else { disconnect(); status = .permission; return }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first(where: { !$0.isTerminated })
        else { disconnect(); status = .unavailable; return }
        if let tap, app == finder, CFMachPortIsValid(tap) {
            if !CGEvent.tapIsEnabled(tap: tap) { CGEvent.tapEnable(tap: tap, enable: true) }
            status = CGEvent.tapIsEnabled(tap: tap) ? .running : .unavailable
            return
        }
        disconnect()
        let pid = app.processIdentifier
        let mask = CGEventMask(1) << CGEventType.keyDown.rawValue
        guard let port = CGEvent.tapCreateForPid(pid: pid, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: { _, type, event, context in
                if let context, type == .keyDown, event.getIntegerValueField(.keyboardEventKeycode) == 49 {
                    let bridge = Unmanaged<Bridge>.fromOpaque(context).takeUnretainedValue()
                    if bridge.handleSpace(event) { return nil }
                }
                return Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { status = .unavailable; return }
        tap = port
        finder = app
        selection = FinderSelection(app: AXUIElementCreateApplication(pid))
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        status = CGEvent.tapIsEnabled(tap: port) ? .running : .unavailable
    }

    private func handleSpace(_ event: CGEvent) -> Bool {
        guard event.flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift, .maskSecondaryFn]).isEmpty,
              finder?.isActive == true else { return false }
        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return consumed }
        consumed = false
        endNavigation()
        guard let cursor = selection?.cursor(), let url = cursor.url,
              PreviewKind.needsFinderBridge(url), isPreviewable(url) else { return false }
        consumed = true
        navigation = (cursor, url)
        scheduleOpen(url, initial: true)
        return true
    }

    private func isPreviewable(_ url: URL) -> Bool {
        guard let flags = try? url.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey,
                                                              .isPackageKey, .isSymbolicLinkKey]),
              flags.isSymbolicLink != true, flags.isPackage != true else { return false }
        return flags.isRegularFile == true || flags.isDirectory == true
    }

    @objc private func endNavigation() {
        pendingOpen?.cancel()
        pendingOpen = nil
        navigation = nil
    }

    @objc private func move(_ note: Notification) {
        guard let navigation, hostApp?.isActive == true, finder?.isTerminated == false else { return }
        let step = note.name == BridgeSignal.next.name ? 1 : -1
        switch navigation.cursor.move(from: navigation.url, by: step, accepting: isPreviewable) {
        case .opened(let url):
            self.navigation = (navigation.cursor, url)
            scheduleOpen(url, initial: false)
        case .boundary:
            break
        case .lost:
            endNavigation()
            BridgeSignal.selectionLost.send()
        }
    }

    private func scheduleOpen(_ url: URL, initial: Bool) {
        // Change Finder selection for every keystroke, coalesce rapid repeats
        // before handing a file to Launch Services for its sandbox read grant.
        pendingOpen?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.navigation?.url == url,
                  initial || self.hostApp?.isActive == true else { return }
            let config = NSWorkspace.OpenConfiguration()
            config.allowsRunningApplicationSubstitution = false
            config.activates = initial
            BridgeSignal.beginNavigation.send()
            NSWorkspace.shared.open([url], withApplicationAt: self.host, configuration: config) { _, error in
                if error != nil { BridgeSignal.openFailed.send() }
            }
        }
        pendingOpen = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (initial ? 0 : 0.055), execute: work)
    }
}

let application = NSApplication.shared
let bridge = Bridge()
application.delegate = bridge
application.run()
