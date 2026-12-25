import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, ObservableObject {
    private let renderDocument: @Sendable (URL) throws -> String

    init(renderDocument: @escaping @Sendable (URL) throws -> String) {
        self.renderDocument = renderDocument
        super.init()
    }

    @Published private(set) var session: PreviewSession?
    @Published var notice: String?
    @Published var looping = false
    let finder = FinderController()
    let login = LoginItem()
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var showingGuide = false
    private var filePanel: NSOpenPanel?
    weak var media: MediaPreview?
    weak var audio: WaveformView?
    weak var web: WebPreview?
    @Published private(set) var autoRefresh = !UserDefaults.standard.bool(forKey: "disableAutoRefresh")
    private var launchedAtLogin = false
    private var monitor: Any?
    private var loading: Task<Void, Never>?
    private var updateTitle: Task<Void, Never>?
    private var layout: PreviewLayout = .unavailable
    private lazy var options: NSTitlebarAccessoryViewController = {
        let button = NSButton(title: "", target: self, action: #selector(showOptions(_:)))
        button.image = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: String(localized: "Preview Options"))
        button.imagePosition = .imageOnly
        button.isBordered = false
        button.contentTintColor = .secondaryLabelColor
        button.setAccessibilityLabel(String(localized: "Preview Options"))
        button.frame = NSRect(x: 0, y: 0, width: 42, height: 22)
        let accessory = NSTitlebarAccessoryViewController()
        accessory.layoutAttribute = .right
        accessory.view = button
        return accessory
    }()
    private lazy var window: NSWindow = {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 180),
                         styleMask: [.titled, .closable, .resizable],
                         backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.title = "Orca Preview"
        w.delegate = self
        w.addTitlebarAccessoryViewController(options)
        let host = NSHostingView(rootView: ContentView(app: self))
        host.sizingOptions = []
        w.contentView = host
        w.center()
        return w
    }()

    func applicationWillFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        launchedAtLogin = event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
            == OSType(keyAELaunchedAsLogInItem)
            || event?.paramDescriptor(forKeyword: AEKeyword(keyAELaunchedAsLogInItem)) != nil
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        let appMenu = NSMenu()
        menu.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = appMenu
        appMenu.addItem(withTitle: String(localized: "About Orca Preview"), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(withTitle: String(localized: "Settings…"), action: #selector(showSettings), keyEquivalent: ",").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: String(localized: "Quit Orca Preview"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let fileMenu = NSMenu(title: String(localized: "File"))
        menu.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = fileMenu
        fileMenu.addItem(withTitle: String(localized: "Open…"), action: #selector(chooseFile), keyEquivalent: "o").target = self
        fileMenu.addItem(withTitle: String(localized: "Reload"), action: #selector(reload), keyEquivalent: "r").target = self
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: String(localized: "Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let edit = NSMenu(title: String(localized: "Edit"))
        menu.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = edit
        edit.addItem(withTitle: String(localized: "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: String(localized: "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: String(localized: "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: String(localized: "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        NSApp.mainMenu = menu
        statusItem = installStatusItem()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handle(event) == true ? nil : event
        }
        finder.resume()
        if Self.takeSetupGuide(atLogin: launchedAtLogin, openingFile: session != nil || loading != nil || notice != nil) {
            presentSettings(guide: true)
        }
    }

    func application(_ sender: NSApplication, open urls: [URL]) {
        if let url = urls.first {
            if showingGuide { closeSettings() }
            finder.receiveOpen()
            show(url)
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let filePanel { filePanel.makeKeyAndOrderFront(nil) }
        else if let settingsWindow { settingsWindow.makeKeyAndOrderFront(nil) }
        else if session != nil || notice != nil { present() }
        else if loading == nil { showSettings() }
        return false
    }
    func applicationWillTerminate(_ notification: Notification) {
        clear()
        if finder.enabled { BridgeSignal.stop.send() }
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem = nil
    }
    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow else { return }
        if closing === settingsWindow {
            showingGuide = false
            settingsWindow = nil
            return
        }
        guard closing === window else { return }
        finder.endNavigation()
        clear()
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        guard !window.styleMask.contains(.fullScreen), let size = window.contentView?.bounds.size else { return }
        if session != nil { layout.remember(size) }
    }

    func windowDidExitFullScreen(_ notification: Notification) { fitWindow() }

    private func fitWindow() {
        let w = window
        guard !w.styleMask.contains(.fullScreen) else { return }
        let screen = w.isVisible ? w.screen : NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
        guard let visible = (screen ?? NSScreen.main)?.visibleFrame else { return }
        // Clear the previous video's aspect constraint before switching formats.
        w.contentResizeIncrements = NSSize(width: 1, height: 1)
        let chrome = w.frameRect(forContentRect: .zero).height
        let size = layout.size(on: visible.size, chrome: chrome, saved: layout.rememberedSize())
        w.contentMinSize = NSSize(width: min(layout.minimum.width, size.width),
                                  height: min(layout.minimum.height, size.height))
        var frame = w.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin.x = (visible.midX - frame.width / 2).rounded()
        frame.origin.y = (visible.midY - frame.height / 2).rounded()
        w.setFrame(frame, display: w.isVisible)
        if case .video = layout { w.contentAspectRatio = size }
    }

    @objc private func resetSize() {
        UserDefaults.standard.removeObject(forKey: layout.preferenceKey)
        fitWindow()
    }

    private func present(as next: PreviewLayout? = nil) {
        let target = next ?? (session == nil ? .unavailable : layout)
        let shouldFit = target != layout || !window.isVisible
        layout = target
        if session == nil { window.title = "Orca Preview" }
        options.isHidden = session == nil
        options.view.toolTip = session?.project?.root == nil && session?.kind == .html
            ? String(localized: "Preview Options · Trust this project to load local files and scripts") : String(localized: "Preview Options")
        if shouldFit { fitWindow() }
        bringForward(window)
    }
    private func handle(_ event: NSEvent) -> Bool {
        // Accessory apps do not always get main-menu shortcuts. Keep these local
        // to Orca's own windows and leave Finder's shortcuts untouched.
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if modifiers == [.command], let key = NSApp.keyWindow, key.attachedSheet == nil, key !== filePanel {
            switch event.charactersIgnoringModifiers {
            case ",": showSettings()
            case "o": chooseFile()
            case "q": NSApp.terminate(nil)
            case "w": key.performClose(nil)
            case "r" where session != nil && key === window: reload()
            default: return false
            }
            return true
        }
        if event.keyCode == 53, modifiers.isEmpty, settingsWindow?.isKeyWindow == true,
           settingsWindow?.attachedSheet == nil {
            settingsWindow?.close()
            return true
        }
        guard session != nil || notice != nil, window.isKeyWindow, window.attachedSheet == nil,
              modifiers.isEmpty,
              !(window.firstResponder is NSTextView) else { return false }
        switch event.keyCode {
        case 49, 53:
            if !event.isARepeat { dismiss() }
        case 125, 126:
            guard finder.navigating else { return false }
            (event.keyCode == 125 ? BridgeSignal.next : .previous).send()
        case 40 where session?.kind == .movie: media?.togglePlayback()
        case 123 where session?.kind == .movie: media?.step(-1)
        case 124 where session?.kind == .movie: media?.step(1)
        default: return false
        }
        return true
    }

    func dismiss() {
        window.close()
        if settingsWindow == nil && filePanel == nil { NSApp.hide(nil) }
    }
    private func clear() {
        updateTitle?.cancel()
        updateTitle = nil
        loading?.cancel()
        loading = nil
        session?.watcher?.stop()
        audio?.stop()
        media?.stop()
        web?.stop()
        session = nil
        notice = nil
    }

    private func indicateUpdate(for id: UUID) {
        guard let session, session.id == id, notice == nil else { return }
        let title = session.url.lastPathComponent
        window.title = String(localized: "\(title) · Updated")
        updateTitle?.cancel()
        updateTitle = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            guard let self, self.session?.id == id else { return }
            self.window.title = title
        }
    }

    func activate() {
        NSApp.unhide(nil)
        if #available(macOS 14.0, *) { NSApp.activate() }
        else { NSApp.activate(ignoringOtherApps: true) }
    }

    private func bringForward(_ panel: NSWindow) {
        activate()
        panel.makeKeyAndOrderFront(nil)
    }

    @objc func showSettings() {
        if showingGuide { closeSettings() }
        presentSettings(guide: false)
    }

    func closeSettings() { settingsWindow?.close() }

    private func presentSettings(guide: Bool) {
        if let settingsWindow { bringForward(settingsWindow); return }
        login.refresh()
        showingGuide = guide
        let controller = NSHostingController(rootView: SettingsView(app: self, guide: guide))
        controller.sizingOptions = [.preferredContentSize]
        let panel = NSWindow(contentViewController: controller)
        panel.styleMask = [.titled, .closable]
        panel.title = guide ? "Orca Preview" : String(localized: "Orca Preview Settings")
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.setContentSize(controller.view.fittingSize)
        panel.center()
        settingsWindow = panel
        bringForward(panel)
    }

    @objc func chooseFile() {
        if let filePanel { bringForward(filePanel); return }
        let panel = NSOpenPanel()
        filePanel = panel
        panel.canChooseDirectories = true
        let extensions = ["html", "htm", "mp4", "m4v", "mov", "wav", "mp3", "m4a", "md", "markdown", "srt", "json"]
        panel.allowedContentTypes = [.sourceCode] + (extensions + PreviewKind.codeLanguages.keys.sorted())
            .compactMap { UTType(filenameExtension: $0) }
        activate()
        panel.begin { [weak self] response in
            self?.filePanel = nil
            if response == .OK, let url = panel.url { self?.openFile(url) }
        }
    }

    func openFile(_ url: URL) {
        finder.endNavigation()
        show(url)
    }

    private enum OpenReason { case user, fileChange, trustChange }

    private func show(_ url: URL, reason: OpenReason = .user) {
        let automatic = reason != .user
        loading?.cancel()
        loading = nil
        do {
            let next = try PreviewSession(file: url)
            if next.kind != .folder {
                next.watcher = PreviewWatcher(file: url, project: next.project)
            }
            // Keep the read grant alive until metadata is available. A stale result
            // must never resize a newer preview, or reopen one after Space/Esc.
            loading = Task { [weak self] in
                let target = await PreviewLayout.resolve(next.url)
                guard !Task.isCancelled, let self else { return }
                if next.kind == .document {
                    do {
                        next.documentHTML = try await Task.detached { [renderDocument] in try renderDocument(url) }.value
                    } catch {
                        guard !Task.isCancelled else { return }
                        self.loading = nil
                        self.notice = String(localized: "Can’t read \(url.lastPathComponent). Check the file encoding.")
                        if !automatic { self.present() }
                        return
                    }
                }
                if automatic {
                    next.playback = self.media?.playback
                    if target != .slides { next.scrollY = await self.web?.readingPosition() }
                    // A write event is not proof that the new content rendered.
                    next.onReady = { [weak self, id = next.id] in self?.indicateUpdate(for: id) }
                }
                guard !Task.isCancelled else { return }
                self.loading = nil
                guard reason != .fileChange || self.autoRefresh else { return }
                self.clear()
                self.window.title = next.url.lastPathComponent
                self.session = next
                if self.autoRefresh { self.watch(next) }
                if automatic {
                    // Never activate Orca or steal focus while the user is editing.
                    if target != self.layout {
                        self.layout = target
                        self.fitWindow()
                    }
                } else {
                    self.present(as: target)
                }
            }
        } catch {
            notice = String(localized: "Can’t preview \(url.lastPathComponent). Check the file format and permissions.")
            if !automatic { present() }
        }
    }

    @objc func reload() { if let file = session?.url { show(file) } }

    private func watch(_ current: PreviewSession) {
        current.watcher?.start { [weak self, id = current.id, file = current.url] in
            guard let self, self.autoRefresh, self.session?.id == id, self.loading == nil else { return }
            self.show(file, reason: .fileChange)
        }
    }

    @objc func toggleRefresh() {
        autoRefresh.toggle()
        UserDefaults.standard.set(!autoRefresh, forKey: "disableAutoRefresh")
        guard let session else { return }
        if autoRefresh { watch(session) }
        else { session.watcher?.stop() }
    }

    @objc private func showOptions(_ sender: NSButton) {
        guard let session else { return }
        let menu = NSMenu(title: String(localized: "Preview Options"))
        func add(_ title: String, _ action: Selector, key: String = "") {
            menu.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
        }
        if let project = session.project {
            if let root = project.root {
                let title = menu.addItem(withTitle: String(localized: "Trusted · \(root.lastPathComponent)"), action: nil, keyEquivalent: "")
                title.toolTip = root.path
                add(String(localized: "Change Project Folder…"), #selector(trust))
                add(String(localized: "Revoke Project Trust"), #selector(revoke))
            } else {
                menu.addItem(withTitle: String(localized: "Static Preview · Scripts Off"), action: nil, keyEquivalent: "")
                add(String(localized: "Trust Project…"), #selector(trust))
            }
        } else if session.kind == .movie {
            add(String(localized: "Play or Pause"), #selector(togglePlayback), key: "k")
            menu.items.last?.keyEquivalentModifierMask = []
            add(String(localized: "Loop Playback"), #selector(toggleLoop))
            menu.items.last?.state = looping ? .on : .off
        }
        menu.addItem(.separator())
        if layout.rememberedSize() != nil {
            add(String(localized: "Restore Automatic Size"), #selector(resetSize))
        }
        if session.kind != .folder {
            add(String(localized: "Auto Refresh"), #selector(toggleRefresh))
            menu.items.last?.state = autoRefresh ? .on : .off
        }
        add(String(localized: "Reload"), #selector(reload), key: "r")
        add(String(localized: "Settings…"), #selector(showSettings), key: ",")
        let point = NSPoint(x: sender.bounds.maxX - menu.size.width - 6,
                            y: sender.isFlipped ? sender.bounds.maxY + 4 : sender.bounds.minY - 4)
        menu.popUp(positioning: nil, at: point, in: sender)
    }

    @objc private func togglePlayback() { media?.togglePlayback() }
    @objc private func toggleLoop() { looping.toggle() }

    @objc private func trust() {
        guard let file = session?.url else { return }
        ProjectAccess.choose(for: file, in: window) { [weak self] error in
            guard let self, self.session?.url == file else { return }
            if let error { self.notice = error }
            else { self.reload() }
        }
    }
    @objc private func revoke() {
        guard let root = session?.project?.root else { return }
        ProjectAccess.revoke(root)
        reload()
    }
    @objc func revokeAll() {
        ProjectAccess.revokeAll()
        if let current = session, current.project?.root != nil {
            show(current.url, reason: .trustChange)
        }
    }
}
