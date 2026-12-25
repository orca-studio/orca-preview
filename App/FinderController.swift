import Cocoa

@MainActor
final class FinderController: NSObject, ObservableObject {
    @Published private(set) var state: BridgeSignal = .stopped
    static let preference = "enableFinderBridge"
    private var helper: URL {
        Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/Orca Preview Finder.app")
    }
    private var connectionID = UUID()
    private var requestOnConnect = false
    private var runningHelper: NSRunningApplication?
    private var termination: NSKeyValueObservation?
    private var expectsOpenUntil: Date?
    private(set) var navigating = false
    private var retryDelay: TimeInterval = 1

    var enabled: Bool { UserDefaults.standard.bool(forKey: Self.preference) }
    static var permissionPane: String {
        if #available(macOS 27.3, *) { return "系统与 App 保护覆盖" }
        return "辅助功能"
    }

    static var permissionInstructions: String {
        if #available(macOS 27.3, *) {
            return "在「\(permissionPane)」点 ＋，从「最近请求」选 Orca Preview，允许访问 Finder。"
        }
        return "在「隐私与安全性 → \(permissionPane)」中允许 Orca Preview 访问 Finder。"
    }

    var summary: String {
        switch state {
        case .running: return "选中网页、音视频、代码或文件夹，按空格预览，按 ↑ ↓ 切换。"
        case .permission: return Self.permissionInstructions
        case .unavailable: return "暂时无法连接 Finder。请检查「\(Self.permissionPane)」中的授权。"
        case .openFailed: return "无法打开选中的文件。请尝试拖入文件。"
        case .query: return "正在连接 Finder…"
        default: return "开启后，Orca Preview 需要授权才能读取 Finder 选中项并响应空格键。"
        }
    }

    override init() {
        super.init()
        for signal in [BridgeSignal.running, .permission, .unavailable, .openFailed, .beginNavigation, .selectionLost] {
            DistributedNotificationCenter.default().addObserver(self, selector: #selector(receive(_:)),
                                                                name: signal.name, object: nil)
        }
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(resume), name: NSWorkspace.didWakeNotification, object: nil)
    }

    @objc private func receive(_ note: Notification) {
        guard enabled, let signal = BridgeSignal.allCases.first(where: { $0.name == note.name }) else { return }
        switch signal {
        case .beginNavigation:
            expectsOpenUntil = Date().addingTimeInterval(2)
        case .selectionLost:
            endNavigation()
        default:
            state = signal
            if signal != .running { endNavigation() }
            // The helper installs its notification observers after Launch Services starts it.
            // Wait for its first reply before sending the user's permission request.
            if requestOnConnect {
                requestOnConnect = false
                if signal == .permission { BridgeSignal.requestPermission.send() }
            }
        }
    }

    // Only an Open With event announced by the helper starts arrow navigation.
    // Manual opens, drops and reloads never acquire a new Finder selection.
    func receiveOpen() {
        if let deadline = expectsOpenUntil, deadline > Date() {
            navigating = true
            expectsOpenUntil = nil
        } else {
            endNavigation()
        }
    }

    func endNavigation() {
        if navigating || expectsOpenUntil != nil { BridgeSignal.endNavigation.send() }
        navigating = false
        expectsOpenUntil = nil
    }

    private func connectionLost(_ id: UUID) {
        guard enabled, connectionID == id else { return }
        termination = nil
        runningHelper = nil
        endNavigation()
        state = .unavailable
        DispatchQueue.main.asyncAfter(deadline: .now() + retryDelay) { [weak self] in
            guard let self, self.connectionID == id else { return }
            self.resume()
        }
        retryDelay = min(retryDelay * 2, 30)
    }

    @objc func resume() {
        if enabled { connect(prompt: false) }
    }

    func enable() {
        UserDefaults.standard.set(true, forKey: Self.preference)
        connect(prompt: true)
    }

    private func connect(prompt: Bool) {
        let id = UUID()
        connectionID = id
        requestOnConnect = prompt
        termination = nil
        runningHelper = nil
        state = .query
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        config.allowsRunningApplicationSubstitution = false
        NSWorkspace.shared.openApplication(at: helper, configuration: config) { [weak self] app, error in
            DispatchQueue.main.async {
                guard let self, self.enabled else { BridgeSignal.stop.send(); return }
                guard self.connectionID == id else { return }
                guard let app, error == nil else { self.connectionLost(id); return }
                // A terminated accessory app may no longer have a bundle URL.
                // Observe the exact instance Launch Services returned instead.
                self.runningHelper = app
                self.termination = app.observe(\.isTerminated, options: [.initial, .new]) { [weak self] app, _ in
                    guard app.isTerminated else { return }
                    DispatchQueue.main.async { self?.connectionLost(id) }
                }
                BridgeSignal.query.send()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self, self.connectionID == id else { return }
            self.requestOnConnect = false
            if self.state == .query { self.state = .unavailable }
            if self.state == .running { self.retryDelay = 1 }
        }
    }

    func disable() {
        endNavigation()
        connectionID = UUID()
        requestOnConnect = false
        termination = nil
        runningHelper = nil
        UserDefaults.standard.set(false, forKey: Self.preference)
        BridgeSignal.stop.send()
        state = .stopped
    }
    func settings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func revealHelper() {
        NSWorkspace.shared.activateFileViewerSelecting([helper])
    }
}
