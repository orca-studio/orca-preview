import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @ObservedObject var preview: PreviewWindow
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 0) {
            if let session = preview.session {
                PreviewSurface(preview: preview, session: session, looping: preview.looping)
                    .id(session.id).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let message = preview.notice {
                VStack(spacing: 14) {
                    Image(systemName: "doc.badge.ellipsis").font(.title)
                    Text(message).multilineTextAlignment(.center)
                    Button("Open Another File…", action: preview.app.chooseFile)
                }
                .padding(20)
            } else if preview.isReader {
                VStack(spacing: 12) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable().frame(width: 96, height: 96).accessibilityHidden(true)
                    Text("Orca Preview").font(.largeTitle.weight(.semibold))
                    Text("Drop a file or folder here to preview it.").foregroundStyle(.secondary)
                    Button("Open File…", action: preview.app.chooseFile)
                        .controlSize(.large).padding(.top, 6)
                }
            }
            if preview.session != nil, let notice = preview.notice {
                Divider()
                HStack {
                    Image(systemName: "info.circle")
                    Text(notice).lineLimit(2)
                    Spacer()
                    Button { preview.notice = nil } label: { Image(systemName: "xmark").accessibilityLabel("Dismiss") }.buttonStyle(.plain)
                }.padding(12).background(.regularMaterial)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            if hovering {
                RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accentColor, lineWidth: 2)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let file = urls.first, file.isFileURL else { return false }
            preview.app.openFile(file)
            return true
        } isTargeted: { hovering = $0 }
    }
}

private struct PreviewSurface: NSViewRepresentable {
    let preview: PreviewWindow
    let session: PreviewSession
    var looping: Bool

    func makeNSView(context: Context) -> NSView {
        if session.kind == .code {
            let host = NSHostingView(rootView: CodePreview(url: session.url))
            host.sizingOptions = []
            session.onReady?()
            return host
        }
        if session.kind == .folder {
            let host = NSHostingView(rootView: FolderPreview(url: session.url))
            host.sizingOptions = []
            return host
        }
        if session.kind == .audio {
            let waveform = WaveformView(url: session.url, onReady: session.onReady)
            preview.audio = waveform
            return waveform
        }
        if session.project != nil || session.documentHTML != nil {
            let page = WebPreview(project: session.project, watcher: session.watcher)
            page.report = { [weak preview] message in preview?.notice = message }
            preview.web = page
            if let tools = preview.tools {
                page.web.pageZoom = tools.zoom
            }
            page.start(html: session.documentHTML, scrollY: session.scrollY, onReady: session.onReady)
            return page
        }
        let movie = MediaPreview(url: session.url, autoplay: true, resume: session.playback, onReady: session.onReady)
        preview.media = movie
        return movie
    }

    func updateNSView(_ view: NSView, context: Context) {
        (view as? MediaPreview)?.looping = looping
    }

    static func dismantleNSView(_ view: NSView, coordinator: ()) {
        (view as? WaveformView)?.stop()
        (view as? WebPreview)?.stop()
        (view as? MediaPreview)?.stop()
    }
}
