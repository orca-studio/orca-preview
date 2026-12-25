import SwiftUI
import ServiceManagement

@MainActor
func checkMenuBar(_ window: NSWindow) async throws {
    try Smoke.check(LoginItem.failureMessage(enabling: true, status: .enabled) == nil &&
                    LoginItem.failureMessage(enabling: true, status: .requiresApproval) == nil &&
                    LoginItem.failureMessage(enabling: false, status: .notRegistered) == nil,
                    "Login item follows the system state after an external change")
    try Smoke.check(LoginItem.failureMessage(enabling: true, status: .notFound)?.contains(Smoke.chinese ? "添加" : "then add") == true &&
                    LoginItem.failureMessage(enabling: false, status: .notFound)?.contains(Smoke.chinese ? "添加" : "then add") == false &&
                    LoginItem.failureMessage(enabling: true, status: .notRegistered) != nil,
                    "Missing login registration offers the right recovery action")
    if #available(macOS 27.3, *) {
        try Smoke.check(FinderController.permissionInstructions.contains(Smoke.chinese ? "最近请求" : "Recent Requests") &&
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
    try Smoke.check(menu.item(withTitle: Smoke.chinese ? "关于 Orca Preview" : "About Orca Preview") != nil &&
                    menu.items.contains { $0.title.hasPrefix(Smoke.chinese ? "登录时启动" : "Launch at Login") }, "About and login commands available")
    try Smoke.check(menu.item(withTitle: Smoke.chinese ? "打开文件…" : "Open File…")?.keyEquivalent == "o" &&
                    menu.item(withTitle: Smoke.chinese ? "设置…" : "Settings…")?.keyEquivalent == ",",
                    "Menu commands use the selected language")
    try Smoke.check(AppDelegate.finderTitle(.running).contains(Smoke.chinese ? "已启用" : "Is On") &&
                    AppDelegate.finderTitle(.permission).contains(Smoke.chinese ? "授权" : "Permission") &&
                    AppDelegate.finderTitle(.unavailable).contains(Smoke.chinese ? "未连接" : "Disconnected") &&
                    AppDelegate.finderTitle(.stopped).contains(Smoke.chinese ? "已关闭" : "Is Off"), "Actual Finder status determines menu title")
    let previous = UserDefaults.standard.object(forKey: "disableAutoRefresh")
    defer { UserDefaults.standard.set(previous, forKey: "disableAutoRefresh") }
    let initial = app.autoRefresh
    let count = menu.items.count
    let refreshTitle = Smoke.chinese ? "自动刷新" : "Auto Refresh"
    guard let refresh = menu.item(withTitle: refreshTitle), let action = refresh.action else {
        throw Smoke.Failed(reason: "Missing auto refresh item")
    }
    try Smoke.check(NSApp.sendAction(action, to: refresh.target, from: refresh) && app.autoRefresh != initial,
                    "Menu action toggles the app's refresh preference")
    app.menuNeedsUpdate(menu)
    try Smoke.check(menu.items.count == count &&
                    menu.item(withTitle: refreshTitle)?.state == (app.autoRefresh ? .on : .off),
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
