import AppKit
import ServiceManagement

extension AppDelegate: NSMenuDelegate {
    /// Existing installs already made a choice about Finder, including an explicit opt-out.
    static func takeSetupGuide(atLogin: Bool, openingFile: Bool, defaults: UserDefaults = .standard) -> Bool {
        let key = "didShowFinderGuide"
        guard !atLogin, !openingFile, !defaults.bool(forKey: key),
              defaults.object(forKey: FinderController.preference) == nil else { return false }
        defaults.set(true, forKey: key)
        return true
    }

    func installStatusItem() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let icon = Bundle.main.url(forResource: "OrcaPreviewMenuTemplate", withExtension: "svg")
                .flatMap { NSImage(contentsOf: $0) }
                ?? NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Orca Preview")
            icon?.isTemplate = true
            button.image = icon
            button.toolTip = "Orca Preview"
            button.setAccessibilityLabel("Orca Preview")
        }
        let menu = NSMenu(title: "Orca Preview")
        menu.autoenablesItems = false
        menu.delegate = self
        menuNeedsUpdate(menu)
        item.menu = menu
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        login.refresh()
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
            let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            entry.target = self
            return entry
        }

        let signal: BridgeSignal = finder.enabled ? finder.state : .stopped
        let status = add(Self.finderTitle(signal), #selector(showSettings))
        let tint: NSColor
        switch signal {
        case .running: tint = .systemGreen
        case .permission, .unavailable, .openFailed: tint = .systemOrange
        default: tint = .secondaryLabelColor
        }
        status.image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 9, weight: .regular).applying(.init(paletteColors: [tint])))
        status.toolTip = finder.summary
        menu.addItem(.separator())
        _ = add(String(localized: "Open Main Window"), #selector(showMainWindow), key: "n")
        _ = add(String(localized: "Open File…"), #selector(chooseFile), key: "o")
        menu.addItem(.separator())
        add(String(localized: "Auto Refresh"), #selector(toggleRefresh)).state = autoRefresh ? .on : .off
        let approval = login.status == .requiresApproval
        add(approval ? String(localized: "Launch at Login · Awaiting Approval…") : String(localized: "Launch at Login"), #selector(toggleLogin))
            .state = approval ? .mixed : (login.enabled ? .on : .off)
        menu.addItem(.separator())
        _ = add(String(localized: "Settings…"), #selector(showSettings), key: ",")
        _ = add(String(localized: "About Orca Preview"), #selector(showAbout))
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Quit Orca Preview"), action: #selector(NSApplication.terminate(_:)),
                     keyEquivalent: "q").target = NSApp
    }

    static func finderTitle(_ state: BridgeSignal) -> String {
        switch state {
        case .running: return String(localized: "Finder Spacebar Preview Is On")
        case .permission: return String(localized: "Finder Spacebar Preview Needs Permission…")
        case .unavailable: return String(localized: "Finder Spacebar Preview Is Disconnected…")
        case .openFailed: return String(localized: "Can’t Open Finder Selection…")
        case .query: return String(localized: "Connecting to Finder…")
        default: return String(localized: "Finder Spacebar Preview Is Off")
        }
    }

    @objc private func toggleLogin() {
        login.refresh()
        if login.status == .requiresApproval { login.settings(); return }
        login.setEnabled(!login.enabled)
        if login.error != nil || login.status == .requiresApproval { showSettings() }
    }

    @objc private func showAbout() {
        activate()
        NSApp.orderFrontStandardAboutPanel(nil)
    }
}
