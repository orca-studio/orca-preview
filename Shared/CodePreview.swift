import SwiftUI

struct CodeEditor: Identifiable {
    let name: String
    let application: URL
    var id: URL { application }

    @MainActor
    static func installed(for file: URL, locate: (String) -> URL? = {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0),
              FileManager.default.fileExists(atPath: app.path) else { return nil }
        return app
    }) -> [Self] {
        var candidates = [
            ("VS Code", "com.microsoft.VSCode"), ("Zed", "dev.zed.Zed"),
            ("Cursor", "com.todesktop.230313mzl4w4u92"), ("Sublime Text", "com.sublimetext.4"),
            ("Windsurf", "com.exafunction.windsurf"), ("VS Code Insiders", "com.microsoft.VSCodeInsiders"),
            ("Zed Preview", "dev.zed.Zed-Preview"), ("BBEdit", "com.barebones.bbedit")
        ]
        if ["swift", "m", "mm", "c", "cpp", "h", "hpp"].contains(file.pathExtension.lowercased()) {
            candidates.append(("Xcode", "com.apple.dt.Xcode"))
        }
        let editors = candidates.compactMap { name, id in
            locate(id).map { Self(name: name, application: $0) }
        }
        if editors.isEmpty, let fallback = locate("com.apple.TextEdit") {
            return [Self(name: String(localized: "TextEdit"), application: fallback)]
        }
        return editors
    }

    @MainActor
    func open(_ file: URL) async throws {
        _ = try await NSWorkspace.shared.open([file], withApplicationAt: application, configuration: .init())
    }
}

/// Only file metadata is needed. Hand the original URL to an explicit editor on click.
struct CodePreview: View {
    let url: URL
    let summary: String
    let editors: [CodeEditor]
    @State private var failure: String?

    init(url: URL) {
        self.url = url
        let ext = url.pathExtension.lowercased()
        let language = PreviewKind.codeLanguages[ext] ?? ext.uppercased()
        let info = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let size = info?.fileSize.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) }
        let date = info?.contentModificationDate?.formatted(date: .numeric, time: .shortened)
        summary = [language, size, date].compactMap { $0 }.joined(separator: "  ·  ")
        editors = CodeEditor.installed(for: url)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 14) {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 26, weight: .medium)).foregroundStyle(.teal)
                    .frame(width: 58, height: 58)
                    .background(.teal.opacity(0.09), in: RoundedRectangle(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: url.lastPathComponent)
                        .font(.title2.weight(.semibold)).lineLimit(1).truncationMode(.middle)
                        .help(url.lastPathComponent)
                    Text(failure ?? summary).font(.callout).foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.85).help(failure ?? summary)
                }
                Spacer(minLength: 0)
            }
            if editors.isEmpty {
                Text("No editor found").foregroundStyle(.secondary)
            } else {
                ViewThatFits(in: .horizontal) {
                    buttons(compact: false).fixedSize()
                    buttons(compact: true)
                }
                .controlSize(.large)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func buttons(compact: Bool) -> some View {
        HStack(spacing: 10) {
            ForEach(editors.prefix(2)) { editor in
                Button { open(editor) } label: {
                    HStack(spacing: 6) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: editor.application.path))
                            .resizable().frame(width: 20, height: 20)
                        Text(compact ? editor.name : String(localized: "Open with \(editor.name)")).lineLimit(1)
                    }
                }
                .accessibilityLabel(String(localized: "Open with \(editor.name)"))
            }
            if editors.count > 2 {
                Menu {
                    ForEach(editors.dropFirst(2)) { editor in
                        Button(editor.name) { open(editor) }
                    }
                } label: {
                    Image(systemName: "ellipsis").accessibilityLabel("More Editors")
                }
                .fixedSize()
            }
        }
    }

    private func open(_ editor: CodeEditor) {
        failure = nil
        Task {
            do { try await editor.open(url) }
            catch { failure = String(localized: "Can’t open this file with \(editor.name). Check the file and the app.") }
        }
    }
}
