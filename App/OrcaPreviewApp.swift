import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, ObservableObject {
    let renderDocument: @Sendable (URL) throws -> String

    init(renderDocument: @escaping @Sendable (URL) throws -> String) {
        self.renderDocument = renderDocument
        super.init()
    }

    // A Finder preview can come and go while a document stays open.
    private(set) lazy var quick = PreviewWindow(app: self, isReader: false)
    private(set) lazy var reader = PreviewWindow(app: self, isReader: true)
    private var receivedOpen = false
    let finder = FinderController()
    let login = LoginItem()
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var showingGuide = false
    private var filePanel: NSOpenPanel?
    @Published private(set) var autoRefresh = !UserDefaults.standard.bool(forKey: "disableAutoRefresh")
    private var launchedAtLogin = false
    private var monitor: Any?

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
        fileMenu.addItem(withTitle: String(localized: "Open Main Window"), action: #selector(showMainWindow), keyEquivalent: "n").target = self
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
        edit.addItem(.separator())
        edit.addItem(withTitle: String(localized: "Find…"), action: #selector(findInDocument), keyEquivalent: "f").target = self
        NSApp.mainMenu = menu
        statusItem = installStatusItem()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handle(event) == true ? nil : event
        }
        finder.resume()
        if !launchedAtLogin && !receivedOpen {
            showMainWindow()
            if Self.takeSetupGuide(atLogin: launchedAtLogin, openingFile: receivedOpen) {
                presentSettings(guide: true)
            }
        }
    }

    func application(_ sender: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        receivedOpen = true
        if showingGuide { closeSettings() }
        finder.receiveOpen()
        if finder.navigating {
            quick.show(url)
        } else {
            openFile(url)
        }
    }

    @objc func showMainWindow() {
        if showingGuide { closeSettings() }
        reader.present()
    }

    @objc func findInDocument() { reader.tools?.focusSearch() }

    @objc func reload() {
        if quick.panel?.isKeyWindow == true { quick.reload() }
        else { reader.reload() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let filePanel { filePanel.makeKeyAndOrderFront(nil) }
        else { showMainWindow() }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        reader.clear()
        quick.clear()
        if finder.enabled { BridgeSignal.stop.send() }
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem = nil
    }
    func windowWillClose(_ notification: Notification) {
        showingGuide = false
        settingsWindow = nil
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
            case "n": showMainWindow()
            case "f" where key === reader.panel: findInDocument()
            case "r" where key === quick.panel || key === reader.panel: reload()
            default: return key === reader.panel && reader.tools?.handle(event) == true
            }
            return true
        }
        if event.keyCode == 53, modifiers.isEmpty, settingsWindow?.isKeyWindow == true,
           settingsWindow?.attachedSheet == nil {
            settingsWindow?.close()
            return true
        }
        if let key = NSApp.keyWindow, key.attachedSheet == nil {
            if key === reader.panel {
                return reader.tools?.handle(event) == true
            } else if key === quick.panel {
                return quick.handle(event)
            }
        }
        return false
    }

    func activate() {
        NSApp.unhide(nil)
        if #available(macOS 14.0, *) { NSApp.activate() }
        else { NSApp.activate(ignoringOtherApps: true) }
    }

    func bringForward(_ panel: NSWindow) {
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
        quick.panel?.close()
        reader.show(url)
    }

    @objc func toggleRefresh() {
        autoRefresh.toggle()
        UserDefaults.standard.set(!autoRefresh, forKey: "disableAutoRefresh")
        for preview in [reader, quick] { preview.syncRefresh() }
    }

    @objc func revokeAll() {
        ProjectAccess.revokeAll()
        refreshTrustedPages()
    }

    func refreshTrustedPages() {
        for preview in [reader, quick] where preview.session?.project?.root != nil {
            preview.reload()
        }
    }
}
