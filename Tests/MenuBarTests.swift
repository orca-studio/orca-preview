import SwiftUI
import ServiceManagement

@MainActor
func checkMenuBar(_ window: NSWindow) async throws {
    try Smoke.check(LoginItem.failureMessage(enabling: true, status: .enabled) == nil &&
                    LoginItem.failureMessage(enabling: true, status: .requiresApproval) == nil &&
                    LoginItem.failureMessage(enabling: false, status: .notRegistered) == nil,
                    "Login item follows the system state after an external change")
    try Smoke.check(LoginItem.failureMessage(enabling: true, status: .notFound)?.contains("添加") == true &&
                    LoginItem.failureMessage(enabling: false, status: .notFound)?.contains("添加") == false &&
                    LoginItem.failureMessage(enabling: true, status: .notRegistered) != nil,
                    "Missing login registration offers the right recovery action")
    if #available(macOS 27.3, *) {
        try Smoke.check(FinderController.permissionInstructions.contains("最近请求") &&
                        FinderController.permissionInstructions.contains("Finder"),
                        "Finder permission guidance covers the macOS 27.3 picker")
    }
    let name = "OrcaMenuTest." + UUID().uuidString
    let defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName: name) }
    func guide(login: Bool = false, file: Bool = false) -> Bool {
        AppDelegate.takeSetupGuide(atLogin: login, openingFile: file, defaults: defaults)
    }
    try Smoke.check(!guide(login: true) && !guide(file: true), "Login and Open With stay out of setup")
    try Smoke.check(guide() && !guide(), "Only the first ordinary launch offers setup")
    defaults.removePersistentDomain(forName: name)
    for enabled in [true, false] {
        defaults.set(enabled, forKey: FinderController.preference)
        try Smoke.check(!guide(), "Respect existing Finder choice \(enabled) after an update")
    }

    let app = AppDelegate { _ in throw CocoaError(.fileReadUnsupportedScheme) }
    let menu = NSMenu()
    menu.autoenablesItems = false
    app.menuNeedsUpdate(menu)
    try Smoke.check(!app.applicationShouldTerminateAfterLastWindowClosed(NSApp),
                    "Last window closes without quitting the menu bar app")
    try Smoke.check(["o", ",", "q"].allSatisfy { key in
        menu.items.filter { $0.keyEquivalent == key && $0.action != nil && $0.target != nil }.count == 1
    }, "Open, settings and quit shortcuts have targets")
    try Smoke.check(menu.item(withTitle: "关于 Orca Preview") != nil &&
                    menu.items.contains { $0.title.hasPrefix("登录时启动") }, "About and login commands available")
    try Smoke.check(AppDelegate.finderTitle(.running).contains("已启用") &&
                    AppDelegate.finderTitle(.permission).contains("授权") &&
                    AppDelegate.finderTitle(.unavailable).contains("未连接") &&
                    AppDelegate.finderTitle(.stopped).contains("已关闭"), "Actual Finder status determines menu title")
    let previous = UserDefaults.standard.object(forKey: "disableAutoRefresh")
    defer { UserDefaults.standard.set(previous, forKey: "disableAutoRefresh") }
    let initial = app.autoRefresh
    let count = menu.items.count
    guard let refresh = menu.item(withTitle: "自动刷新"), let action = refresh.action else {
        throw Smoke.Failed(reason: "Missing auto refresh item")
    }
    try Smoke.check(NSApp.sendAction(action, to: refresh.target, from: refresh) && app.autoRefresh != initial,
                    "Menu action toggles the app's refresh preference")
    app.menuNeedsUpdate(menu)
    try Smoke.check(menu.items.count == count &&
                    menu.item(withTitle: "自动刷新")?.state == (app.autoRefresh ? .on : .off),
                    "Menu refresh updates checkmarks without duplicates")
    app.toggleRefresh()

    for onboarding in [true, false] {
        let host = NSHostingView(rootView: SettingsView(app: app, guide: onboarding))
        window.contentView = host
        try await Task.sleep(for: .milliseconds(120))
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        try Smoke.check(size.width == 470 && size.height > 100 && size.height < 450,
                        "Compact window for \(onboarding ? "first launch" : "settings")")
        window.contentView = nil
    }
}
