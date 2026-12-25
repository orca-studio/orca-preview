import SwiftUI
import UniformTypeIdentifiers

private let accent = Color(red: 0.02, green: 0.51, blue: 0.53)

struct ContentView: View {
    @ObservedObject var app: AppDelegate
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 0) {
            if let session = app.session {
                PreviewSurface(app: app, session: session, looping: app.looping)
                    .id(session.id).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let message = app.notice {
                VStack(spacing: 14) {
                    Image(systemName: "doc.badge.ellipsis").font(.title)
                    Text(message).multilineTextAlignment(.center)
                    Button("Open Another File…", action: app.chooseFile)
                }
                .padding(20)
            }
            if app.session != nil, let notice = app.notice {
                Divider()
                HStack {
                    Image(systemName: "info.circle")
                    Text(notice).lineLimit(2)
                    Spacer()
                    Button { app.notice = nil } label: { Image(systemName: "xmark").accessibilityLabel("Dismiss") }.buttonStyle(.plain)
                }.padding(12).background(.regularMaterial)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .tint(accent)
        .overlay { if hovering { RoundedRectangle(cornerRadius: 12).stroke(accent, lineWidth: 4) } }
        .dropDestination(for: URL.self) { urls, _ in
            guard let file = urls.first, file.isFileURL else { return false }
            app.openFile(file)
            return true
        } isTargeted: { hovering = $0 }
    }
}

private struct PreviewSurface: NSViewRepresentable {
    let app: AppDelegate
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
            app.audio = waveform
            return waveform
        }
        if session.project != nil || session.documentHTML != nil {
            let page = WebPreview(project: session.project, watcher: session.watcher)
            page.report = { [weak app] message in app?.notice = message }
            app.web = page
            page.start(html: session.documentHTML, scrollY: session.scrollY, onReady: session.onReady)
            return page
        }
        let movie = MediaPreview(url: session.url, autoplay: true, resume: session.playback, onReady: session.onReady)
        app.media = movie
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
