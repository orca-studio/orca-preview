import SwiftUI

/// The reading window and Finder panel share renderers, never a session or watcher.
@MainActor
final class PreviewWindow: NSObject, NSWindowDelegate, ObservableObject {
    unowned let app: AppDelegate
    let isReader: Bool
    private(set) var panel: NSWindow?
    private(set) var tools: ReaderTools?

    init(app: AppDelegate, isReader: Bool) {
        self.app = app
        self.isReader = isReader
    }

    @Published private(set) var session: PreviewSession?
    @Published var notice: String?
    @Published var looping = false
    weak var media: MediaPreview?
    weak var audio: WaveformView?
    weak var web: WebPreview?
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

    var window: NSWindow {
        if let panel { return panel }
        let frame = NSRect(x: 0, y: 0, width: isReader ? 1080 : 440, height: isReader ? 780 : 180)
        let w = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .resizable],
                         backing: .buffered, defer: false)
        panel = w
        w.isReleasedWhenClosed = false
        w.title = "Orca Preview"
        w.delegate = self
        if isReader {
            let tools = ReaderTools(preview: self)
            self.tools = tools
            tools.install(in: w)
        } else {
            w.addTitlebarAccessoryViewController(options)
            let host = NSHostingView(rootView: ContentView(preview: self))
            host.sizingOptions = []
            w.contentView = host
            w.center()
        }
        return w
    }

    func windowWillClose(_ notification: Notification) {
        clear()
        if !isReader {
            app.finder.endNavigation()
            panel?.removeTitlebarAccessoryViewController(at: 0)
        } else if NSApp.activationPolicy() == .regular {
            NSApp.setActivationPolicy(.accessory)
        }
        tools = nil
        panel = nil
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        guard !isReader, !window.styleMask.contains(.fullScreen), let size = window.contentView?.bounds.size else { return }
        if session != nil { layout.remember(size) }
    }

    func windowDidExitFullScreen(_ notification: Notification) { if !isReader { fitWindow() } }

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

    func present(as next: PreviewLayout? = nil) {
        if isReader {
            if NSApp.activationPolicy() == .accessory { NSApp.setActivationPolicy(.regular) }
            app.bringForward(window)
            return
        }
        let target = next ?? (session == nil ? .unavailable : layout)
        let shouldFit = target != layout || !window.isVisible
        layout = target
        if session == nil { window.title = "Orca Preview" }
        options.isHidden = session == nil
        options.view.toolTip = session?.project?.root == nil && session?.kind == .html
            ? String(localized: "Preview Options · Trust this project to load local files and scripts") : String(localized: "Preview Options")
        if shouldFit { fitWindow() }
        app.bringForward(window)
    }

    func handle(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard session != nil || notice != nil, window.isKeyWindow, window.attachedSheet == nil,
              modifiers.isEmpty,
              !(window.firstResponder is NSTextView) else { return false }
        switch event.keyCode {
        case 49, 53:
            if !event.isARepeat { window.close() }
        case 125, 126:
            guard app.finder.navigating else { return false }
            (event.keyCode == 125 ? BridgeSignal.next : .previous).send()
        case 40 where session?.kind == .movie: media?.togglePlayback()
        case 123 where session?.kind == .movie: media?.step(-1)
        case 124 where session?.kind == .movie: media?.step(1)
        default: return false
        }
        return true
    }

    func clear() {
        updateTitle?.cancel()
        updateTitle = nil
        loading?.cancel()
        loading = nil
        session?.watcher?.stop()
        audio?.stop()
        media?.stop()
        web?.stop()
        audio = nil
        media = nil
        web = nil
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

    enum OpenReason { case user, fileChange, reload, history(Int) }

    func show(_ url: URL, reason: OpenReason = .user) {
        let automatic: Bool
        switch reason {
        case .fileChange, .reload: automatic = true
        case .user, .history: automatic = false
        }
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
                        let render = self.app.renderDocument
                        let reading = self.isReader
                        next.documentHTML = try await Task.detached {
                            let html = try render(url)
                            return reading ? HTMLSupport.readerPage(html) : html
                        }.value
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
                }
                guard !Task.isCancelled else { return }
                self.loading = nil
                if case .fileChange = reason, !self.app.autoRefresh { return }
                self.clear()
                self.window.title = next.url.lastPathComponent
                if automatic || self.isReader {
                    next.onReady = { [weak self, id = next.id] in
                        guard let self, self.session?.id == id else { return }
                        if automatic { self.indicateUpdate(for: id) }
                        self.tools?.pageReady()
                    }
                }
                self.session = next
                self.tools?.prepare(for: next, reason: reason)
                if self.app.autoRefresh { self.watch(next) }
                if automatic {
                    // Never activate Orca or steal focus while the user is editing.
                    if !self.isReader && target != self.layout {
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

    @objc func reload() { if let file = session?.url { show(file, reason: .reload) } }

    private func watch(_ current: PreviewSession) {
        current.watcher?.start { [weak self, id = current.id, file = current.url] in
            guard let self, self.app.autoRefresh, self.session?.id == id, self.loading == nil else { return }
            self.show(file, reason: .fileChange)
        }
    }

    func syncRefresh() {
        tools?.updateOptions()
        guard let session else { return }
        if app.autoRefresh { watch(session) }
        else { session.watcher?.stop() }
    }

    func optionsMenu() -> NSMenu {
        let menu = NSMenu(title: String(localized: "Preview Options"))
        guard let session else { return menu }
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
        if !isReader, layout.rememberedSize() != nil {
            add(String(localized: "Restore Automatic Size"), #selector(resetSize))
        }
        if session.kind != .folder {
            add(String(localized: "Auto Refresh"), #selector(AppDelegate.toggleRefresh))
            menu.items.last?.target = app
            menu.items.last?.state = app.autoRefresh ? .on : .off
        }
        add(String(localized: "Reload"), #selector(reload), key: "r")
        add(String(localized: "Settings…"), #selector(AppDelegate.showSettings), key: ",")
        menu.items.last?.target = app
        return menu
    }

    @objc private func showOptions(_ sender: NSButton) {
        let menu = optionsMenu()
        let point = NSPoint(x: sender.bounds.maxX - menu.size.width - 6,
                            y: sender.isFlipped ? sender.bounds.maxY + 4 : sender.bounds.minY - 4)
        menu.popUp(positioning: nil, at: point, in: sender)
    }

    @objc private func togglePlayback() { media?.togglePlayback() }
    @objc private func toggleLoop() { looping.toggle(); tools?.updateOptions() }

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
        app.refreshTrustedPages()
    }
}
