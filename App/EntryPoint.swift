import AppKit

@main
@MainActor
enum OrcaPreviewApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate { try DocumentRenderer.render($0) }
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}
