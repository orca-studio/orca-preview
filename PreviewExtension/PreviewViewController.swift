import Cocoa
import Quartz
import SwiftUI

private final class PreviewRoot: NSView {
    var sizing: PreviewLayout?

    // Only remember a user drag when Finder actually forwards live-resize events.
    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        sizing?.remember(bounds.size)
    }
}

final class PreviewViewController: NSViewController, QLPreviewingController {
    private var presented = false
    private weak var audio: WaveformView?

    override func viewDidAppear() {
        super.viewDidAppear()
        presented = true
        audio?.setPresented(true)
    }

    override func viewWillDisappear() {
        presented = false
        audio?.setPresented(false)
        super.viewWillDisappear()
    }

    override func loadView() {
        view = PreviewRoot(frame: NSRect(x: 0, y: 0, width: 900, height: 640))
        view.autoresizingMask = [.width, .height]
    }

    func preparePreviewOfFile(at url: URL) async throws {
        audio = nil
        for child in view.subviews {
            (child as? WaveformView)?.stop()
            (child as? MediaPreview)?.stop()
            (child as? WebPreview)?.stop()
            child.removeFromSuperview()
        }
        let layout = await PreviewLayout.resolve(url)
        try Task.checkCancellation()
        let display = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1440, height: 900)
        let size = layout.size(on: display, saved: layout.rememberedSize())
        (view as? PreviewRoot)?.sizing = layout
        preferredContentSize = NSSize(width: min(size.width, preferredMaximumSize.width),
                                      height: min(size.height, preferredMaximumSize.height))
        switch PreviewKind.detect(url) {
        case .code:
            let host = NSHostingView(rootView: CodePreview(url: url))
            host.sizingOptions = []
            install(host)
        case .folder:
            let host = NSHostingView(rootView: FolderPreview(url: url))
            host.sizingOptions = []
            install(host)
        case .html:
            // A Finder extension gets the file only, never a project grant.
            let preview = WebPreview(project: try LocalProject(entry: url, root: nil))
            install(preview)
            preview.start()
        case .movie:
            install(MediaPreview(url: url, autoplay: true))
        case .audio:
            let waveform = WaveformView(url: url, presented: presented)
            audio = waveform
            install(waveform)
        case .document, nil:
            let html = try await Task.detached { try DocumentRenderer.render(url) }.value
            try Task.checkCancellation()
            let preview = WebPreview()
            install(preview)
            preview.start(html: html)
        }
    }

    private func install(_ child: NSView) {
        child.frame = view.bounds
        child.autoresizingMask = [.width, .height]
        view.addSubview(child)
    }
}
