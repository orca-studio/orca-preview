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
        _ = add("打开文件…", #selector(chooseFile), key: "o")
        menu.addItem(.separator())
        add("自动刷新", #selector(toggleRefresh)).state = autoRefresh ? .on : .off
        let approval = login.status == .requiresApproval
        add(approval ? "登录时启动 · 等待批准…" : "登录时启动", #selector(toggleLogin))
            .state = approval ? .mixed : (login.enabled ? .on : .off)
        menu.addItem(.separator())
        _ = add("设置…", #selector(showSettings), key: ",")
        _ = add("关于 Orca Preview", #selector(showAbout))
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 Orca Preview", action: #selector(NSApplication.terminate(_:)),
                     keyEquivalent: "q").target = NSApp
    }

    static func finderTitle(_ state: BridgeSignal) -> String {
        switch state {
        case .running: return "Finder 空格预览已启用"
        case .permission: return "Finder 空格预览需要授权…"
        case .unavailable: return "Finder 空格预览未连接…"
        case .openFailed: return "无法打开 Finder 选中项…"
        case .query: return "正在连接 Finder…"
        default: return "Finder 空格预览已关闭"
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
