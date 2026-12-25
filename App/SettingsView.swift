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
                        Text("在 Finder 中按空格预览").font(.title2.weight(.semibold))
                        Text("点菜单栏中带虎鲸的放大镜，打开文件或更改设置。")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle(isOn: Binding(get: { finder.enabled },
                                         set: { $0 ? finder.enable() : finder.disable() })) {
                        HStack(spacing: 7) {
                            Text("Finder 空格预览").font(.headline)
                            if finder.state == .running {
                                Circle().fill(.green).frame(width: 7, height: 7)
                            } else if finder.state == .permission {
                                Text("需要授权").font(.callout).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }
                    Text(finder.summary).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if finder.state == .permission || finder.state == .unavailable {
                        HStack(spacing: 16) {
                            Button("打开系统设置", action: finder.settings)
                            Button("找不到应用或授权无效？") { showPermissionHelp = true }
                                .popover(isPresented: $showPermissionHelp) {
                                    VStack(alignment: .leading, spacing: 10) {
                                        Text("为 Finder 空格预览授权").font(.headline)
                                        Text("在「隐私与安全性 → \(FinderController.permissionPane)」点 ＋，添加下方按钮选中的内置组件。如果列表中已有失效的旧版 Orca Preview，请先移除旧条目。")
                                            .fixedSize(horizontal: false, vertical: true)
                                        Button("在 Finder 中显示组件") {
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
                    Button(finder.state == .running ? "完成" : "稍后设置", action: app.closeSettings)
                        .keyboardShortcut(.defaultAction)
                }
            } else {
                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle(isOn: Binding(get: { app.autoRefresh },
                                            set: { if $0 != app.autoRefresh { app.toggleRefresh() } })) {
                            HStack { Text("自动刷新"); Spacer() }
                        }
                        Divider()
                        Toggle(isOn: Binding(get: { login.enabled }, set: login.setEnabled)) {
                            HStack { Text("登录时启动"); Spacer() }
                        }
                        if login.status == .requiresApproval || login.error != nil {
                            HStack {
                                Text(login.error ?? "登录项等待系统批准。").foregroundStyle(.secondary)
                                Button("打开系统设置", action: login.settings).buttonStyle(.link)
                            }
                        }
                    }.padding(10)
                }
                Button("撤销所有 HTML 项目信任…") { confirmRevoke = true }
                    .buttonStyle(.link)
                    .confirmationDialog("撤销所有 HTML 项目的信任？", isPresented: $confirmRevoke,
                                        titleVisibility: .visible) {
                        Button("撤销信任", role: .destructive, action: app.revokeAll)
                        Button("取消", role: .cancel) {}
                    } message: {
                        Text("网页会恢复为静态预览，项目文件保持不变。")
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
