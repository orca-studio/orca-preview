import SwiftUI
import ServiceManagement

struct SettingsView: View {
    @ObservedObject var app: AppDelegate
    @ObservedObject private var finder: FinderController
    @ObservedObject private var login: LoginItem
    @State private var showPermissionHelp = false
    @State private var confirmRevoke = false
    let guide: Bool

    init(app: AppDelegate, guide: Bool) {
        self.app = app
        self.finder = app.finder
        self.login = app.login
        self.guide = guide
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if guide {
                HStack(spacing: 12) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable().frame(width: 48, height: 48).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Press Space to Preview in Finder").font(.title2.weight(.semibold))
                        Text("Use the orca icon in the menu bar to open files or change settings.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle(isOn: Binding(get: { finder.enabled },
                                         set: { $0 ? finder.enable() : finder.disable() })) {
                        HStack(spacing: 7) {
                            Text("Finder Spacebar Preview").font(.headline)
                            if finder.state == .running {
                                Circle().fill(.green).frame(width: 7, height: 7)
                            } else if finder.state == .permission {
                                Text("Permission Required").font(.callout).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }
                    Text(finder.summary).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if finder.state == .permission || finder.state == .unavailable {
                        HStack(spacing: 16) {
                            Button("Open System Settings", action: finder.settings)
                            Button("Permission Help") { showPermissionHelp = true }
                                .popover(isPresented: $showPermissionHelp) {
                                    VStack(alignment: .leading, spacing: 10) {
                                        Text("Allow Finder Spacebar Preview").font(.headline)
                                        Text(String(localized: "Use the button below to locate the built-in helper. In Privacy & Security → \(FinderController.permissionPane), remove any outdated Orca Preview entry, then click + to add the helper."))
                                            .fixedSize(horizontal: false, vertical: true)
                                        Button("Show Helper in Finder") {
                                            showPermissionHelp = false
                                            finder.revealHelper()
                                        }.buttonStyle(.bordered)
                                    }.frame(width: 280, alignment: .leading).padding()
                                }
                        }.buttonStyle(.link)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(10)
            }
            if guide {
                HStack {
                    Spacer()
                    Button(finder.state == .running ? String(localized: "Done") : String(localized: "Set Up Later"), action: app.closeSettings)
                        .keyboardShortcut(.defaultAction)
                }
            } else {
                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle(isOn: Binding(get: { app.autoRefresh },
                                            set: { if $0 != app.autoRefresh { app.toggleRefresh() } })) {
                            HStack { Text(String(localized: "Auto Refresh")); Spacer() }
                        }
                        Divider()
                        Toggle(isOn: Binding(get: { login.enabled }, set: login.setEnabled)) {
                            HStack { Text(String(localized: "Launch at Login")); Spacer() }
                        }
                        if login.status == .requiresApproval || login.error != nil {
                            HStack {
                                Text(login.error ?? String(localized: "Waiting for login item approval.")).foregroundStyle(.secondary)
                                Button("Open System Settings", action: login.settings).buttonStyle(.link)
                            }
                        }
                    }.padding(10)
                }
                Button("Revoke Trust for All HTML Projects…") { confirmRevoke = true }
                    .buttonStyle(.link)
                    .confirmationDialog("Revoke trust for all HTML projects?", isPresented: $confirmRevoke,
                                        titleVisibility: .visible) {
                        Button("Revoke Trust", role: .destructive, action: app.revokeAll)
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("Pages will return to static previews. Your project files will stay unchanged.")
                    }
            }
        }
        .toggleStyle(.switch)
        .padding(20)
        .frame(width: 470)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(nsColor: .windowBackgroundColor))
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            login.refresh()
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let file = urls.first, file.isFileURL else { return false }
            app.openFile(file)
            return true
        }
    }
}
