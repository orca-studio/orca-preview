import WebKit

/// WebKit starts/stops tasks on the main thread. Keep all replies on that same
/// thread and stop sending immediately on cancellation, including mid-stream.
@MainActor
final class LocalHandler: NSObject, WKURLSchemeHandler {
    let project: LocalProject
    weak var watcher: PreviewWatcher?
    var onMissing: ((String) -> Void)?
    private var pending: [ObjectIdentifier: Task<Void, Never>] = [:]

    init(_ project: LocalProject) { self.project = project }

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        let key = ObjectIdentifier(urlSchemeTask)
        let request = urlSchemeTask.request
        guard let url = request.url, ["GET", "HEAD"].contains(request.httpMethod) else {
            urlSchemeTask.didFailWithError(URLError(.unsupportedURL))
            return
        }
        pending[key] = Task { [weak self, project] in
            defer { self?.pending[key] = nil }
            do {
                let file = try await Task.detached { try project.resource(at: url) }.value
                defer { try? file.handle.close() }
                try Task.checkCancellation()
                self?.watcher?.record(url, stamp: file.stamp)
                let range = request.value(forHTTPHeaderField: "Range")
                let bounds = try file.bounds(range)
                var headers = ["Content-Type": file.type, "Content-Length": String(bounds.count),
                               "Content-Security-Policy": project.policy, "Cache-Control":"no-store",
                               "X-Content-Type-Options":"nosniff", "Accept-Ranges": "bytes"]
                if range != nil {
                    headers["Content-Range"] = "bytes \(bounds.lowerBound)-\(bounds.upperBound - 1)/\(file.length)"
                }
                guard let response = HTTPURLResponse(url: url, statusCode: range == nil ? 200 : 206,
                                                     httpVersion: "HTTP/1.1", headerFields: headers) else {
                    throw URLError(.badServerResponse)
                }
                urlSchemeTask.didReceive(response)
                var remaining = request.httpMethod == "HEAD" ? 0 : bounds.count
                try file.handle.seek(toOffset: UInt64(bounds.lowerBound))
                while remaining > 0 {
                    let count = min(remaining, 256 * 1024)
                    let chunk = try await Task.detached { try file.handle.read(upToCount: count) }.value
                    try Task.checkCancellation()
                    guard let chunk, !chunk.isEmpty else { throw URLError(.cannotDecodeRawData) }
                    remaining -= chunk.count
                    urlSchemeTask.didReceive(chunk)
                }
                if !Task.isCancelled { urlSchemeTask.didFinish() }
            } catch {
                guard !Task.isCancelled else { return }
                if case LocalProject.Failure.missing = error { self?.watcher?.record(url, stamp: nil) }
                urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
                if project.root != nil && url.path != project.address.path && url.lastPathComponent != "favicon.ico" {
                    self?.onMissing?(url.lastPathComponent)
                }
            }
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        pending.removeValue(forKey: ObjectIdentifier(urlSchemeTask))?.cancel()
    }
}

@MainActor
final class WebPreview: NSView, WKNavigationDelegate {
    let web: WKWebView
    private let project: LocalProject?
    private var pendingScrollY: Double?
    private var onReady: (() -> Void)?
    var report: ((String) -> Void)?

    init(project: LocalProject? = nil, watcher: PreviewWatcher? = nil) {
        self.project = project
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = project?.root != nil
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        let handler = project.map(LocalHandler.init)
        if let handler {
            handler.watcher = watcher
            config.setURLSchemeHandler(handler, forURLScheme: LocalProject.scheme)
            config.mediaTypesRequiringUserActionForPlayback = []
        }
        web = WKWebView(frame: .zero, configuration: config)
        super.init(frame: .zero)
        web.navigationDelegate = self
        web.autoresizingMask = [.width, .height]
        addSubview(web)
        handler?.onMissing = { [weak self] name in self?.report?(String(localized: "Resource unavailable · \(name)")) }
    }
    required init?(coder: NSCoder) { fatalError() }

    // WebKit's isolated client world lets us preserve the reading position
    // without enabling page scripts or sharing state with a trusted project's JS.
    func readingPosition() async -> Double? {
        if let pendingScrollY { return pendingScrollY }
        let value: Any? = try? await web.evaluateJavaScript("window.scrollY", in: nil, contentWorld: .defaultClient)
        guard let y = value as? Double, y.isFinite, y > 0 else { return nil }
        return y
    }

    func start(html: String? = nil, scrollY: Double? = nil, onReady: (() -> Void)? = nil) {
        pendingScrollY = scrollY
        self.onReady = onReady
        if let project {
            web.load(URLRequest(url: project.address))
        } else if let html {
            let meta = #"<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src data:">"#
            web.loadHTMLString(html.replacingOccurrences(of: "<head>", with: "<head>" + meta), baseURL: nil)
        }
    }

    func stop() {
        report = nil
        onReady = nil
        pendingScrollY = nil
        web.stopLoading()
        web.pauseAllMediaPlayback()
        web.navigationDelegate = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        onReady?()
        onReady = nil
        guard let y = pendingScrollY else { return }
        pendingScrollY = nil
        webView.callAsyncJavaScript("window.scrollTo({top: y, behavior: 'instant'})",
                                    arguments: ["y": y], in: nil, in: .defaultClient, completionHandler: nil)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let url = action.request.url
        let allowed = project.map { url?.scheme == LocalProject.scheme && url?.host == $0.address.host }
            ?? (url?.absoluteString == "about:blank")
        decisionHandler(allowed && action.targetFrame?.isMainFrame == true ? .allow : .cancel)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        report?(String(localized: "The web process stopped. Reload the page."))
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { report?(String(localized: "Can’t load this page. Check the file and project permissions.")) }
    }
}
