import Cocoa
import ServiceManagement

/// Both the status menu and Settings reflect macOS's actual registration.
@MainActor
final class LoginItem: ObservableObject {
    @Published private(set) var status = SMAppService.mainApp.status
    @Published private(set) var error: String?

    var enabled: Bool { status == .enabled || status == .requiresApproval }

    func refresh() {
        let current = SMAppService.mainApp.status
        if current != status {
            status = current
            error = nil
        }
    }

    static func failureMessage(enabling: Bool, status: SMAppService.Status) -> String? {
        switch status {
        case .enabled where enabling, .requiresApproval where enabling, .notRegistered where !enabling:
            return nil
        case .notFound:
            return "macOS 找不到当前应用的登录项。请在「登录项」中移除旧版 Orca Preview" +
                (enabling ? "，再添加当前安装的应用。" : "。")
        default:
            return "登录项更新失败，请在系统设置中检查 Orca Preview。"
        }
    }

    func setEnabled(_ enabled: Bool) {
        refresh()
        error = nil
        guard enabled != self.enabled else { return }
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            refresh()
            self.error = Self.failureMessage(enabling: enabled, status: status)
            return
        }
        refresh()
    }

    func settings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
