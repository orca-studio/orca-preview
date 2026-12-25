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
            if enabling {
                return String(localized: "Remove the old Orca Preview entry from Login Items, then add the current app.")
            }
            return String(localized: "Remove the old Orca Preview entry from Login Items.")
        default:
            return String(localized: "Couldn’t update the login item. Check Orca Preview in System Settings.")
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
