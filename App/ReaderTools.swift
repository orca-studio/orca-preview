import SwiftUI
import WebKit

/// Keep the navigation stack in memory only. A refresh never adds a history entry.
struct ReaderHistory {
    private(set) var files: [URL] = []
    private(set) var index = -1

    mutating func visit(_ url: URL) {
        if files.indices.contains(index), files[index] == url { return }
        files.removeSubrange((index + 1)...)
        files.append(url)
        if files.count > 30 { files.removeFirst() }
        index = files.count - 1
    }

    mutating func select(_ position: Int) {
        if files.indices.contains(position) { index = position }
    }
}

@MainActor
final class ReaderTools: NSObject, ObservableObject, NSToolbarDelegate, NSSearchFieldDelegate,
                         NSSharingServicePickerToolbarItemDelegate {
    struct Heading: Identifiable {
        let id: Int
        let level: Int
        let title: String
    }

    unowned let preview: PreviewWindow
    @Published private(set) var history = ReaderHistory()
    @Published private(set) var outline: [Heading] = []
    @Published var showFiles = false
    @Published var selection: Int?
    private(set) var zoom: CGFloat = 1
    private weak var split: NSSplitViewController?
    private let back = NSToolbarItem(itemIdentifier: .init("Back"))
    private let forward = NSToolbarItem(itemIdentifier: .init("Forward"))
    private let open = NSToolbarItem(itemIdentifier: .init("Open"))
    private let share = NSSharingServicePickerToolbarItem(itemIdentifier: .init("Share"))
    private let scale = NSMenuToolbarItem(itemIdentifier: .init("Zoom"))
    private let more = NSMenuToolbarItem(itemIdentifier: .init("Options"))
    private let search = NSSearchToolbarItem(itemIdentifier: .init("Search"))

    init(preview: PreviewWindow) { self.preview = preview }

    func install(in window: NSWindow) {
        // AppKit provides the system sidebar, scroll edges and Liquid Glass toolbar.
        let split = NSSplitViewController()
        self.split = split
        let outline = NSHostingController(rootView: ReaderSidebar(tools: self))
        outline.sizingOptions = []
        let sidebar = NSSplitViewItem(sidebarWithViewController: outline)
        sidebar.minimumThickness = 224
        sidebar.maximumThickness = 360
        sidebar.preferredThicknessFraction = 0.225
        sidebar.canCollapse = true
        let content = NSHostingController(rootView: ContentView(preview: preview))
        content.sizingOptions = []
        let detail = NSSplitViewItem(viewController: content)
        detail.minimumThickness = 500
        split.addSplitViewItem(sidebar)
        split.addSplitViewItem(detail)
        window.styleMask.formUnion([.miniaturizable, .fullSizeContentView])
        window.contentViewController = split
        window.contentMinSize = NSSize(width: 540, height: 420)
        window.toolbarStyle = .unified
        let bar = NSToolbar(identifier: "OrcaReader")
        bar.delegate = self
        bar.displayMode = .iconOnly
        configureToolbar()
        window.toolbar = bar
        let screen = window.screen?.visibleFrame.size ?? CGSize(width: 1280, height: 900)
        window.setContentSize(NSSize(width: min(1100, screen.width - 48), height: min(980, screen.height * 0.84)))
        window.center()
        window.setFrameAutosaveName("OrcaReader")
        sidebar.isCollapsed = true
    }

    private var items: [NSToolbarItem] { [open, back, forward, scale, share, more, search] }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.toggleSidebar, open.itemIdentifier, .sidebarTrackingSeparator, back.itemIdentifier,
         forward.itemIdentifier, .flexibleSpace, scale.itemIdentifier, share.itemIdentifier,
         more.itemIdentifier, search.itemIdentifier]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        items.first { $0.itemIdentifier == id }
    }

    func items(for pickerToolbarItem: NSSharingServicePickerToolbarItem) -> [Any] {
        guard let url = preview.session?.url else { return [] }
        return [url as NSURL]
    }

    private func configureToolbar() {
        func configure(_ item: NSToolbarItem, _ title: String, _ symbol: String, _ action: Selector? = nil) {
            item.label = title
            item.toolTip = title
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
            item.autovalidates = false
            item.target = self
            item.action = action
        }
        configure(open, String(localized: "Open File…"), "folder", #selector(openFile))
        configure(back, String(localized: "Back"), "chevron.left", #selector(goBack))
        configure(forward, String(localized: "Forward"), "chevron.right", #selector(goForward))
        back.isNavigational = true
        forward.isNavigational = true
        configure(scale, String(localized: "Zoom"), "textformat.size")
        scale.showsIndicator = false
        scale.menu.addItem(withTitle: String(localized: "Zoom In"), action: #selector(zoomIn), keyEquivalent: "+").target = self
        scale.menu.addItem(withTitle: String(localized: "Zoom Out"), action: #selector(zoomOut), keyEquivalent: "-").target = self
        scale.menu.addItem(withTitle: String(localized: "Actual Size"), action: #selector(actualSize), keyEquivalent: "0").target = self
        share.delegate = self
        configure(more, String(localized: "Preview Options"), "ellipsis.circle")
        more.showsIndicator = false
        search.preferredWidthForSearchField = 230
        search.searchField.placeholderString = String(localized: "Search in Document")
        search.searchField.delegate = self
        search.searchField.sendsWholeSearchString = true
        search.searchField.target = self
        search.searchField.action = #selector(findNext)
        updateControls(hasPage: false, hasFile: false)
    }

    private func updateControls(hasPage: Bool, hasFile: Bool) {
        scale.isEnabled = hasPage
        search.searchField.isEnabled = hasPage
        share.isEnabled = hasFile
        more.isEnabled = hasFile
        back.isEnabled = history.index > 0
        forward.isEnabled = history.index + 1 < history.files.count
    }

    func updateOptions() { more.menu = preview.optionsMenu() }

    func prepare(for session: PreviewSession, reason: PreviewWindow.OpenReason) {
        let page = session.kind == .document || session.kind == .html
        let isFirst = history.files.isEmpty
        switch reason {
        case .user, .history:
            if case .history(let index) = reason { history.select(index) }
            else { history.visit(session.url) }
            search.searchField.stringValue = ""
            search.searchField.textColor = .labelColor
            selection = nil
            outline = []
            if isFirst, page { split?.splitViewItems.first?.isCollapsed = false }
        case .fileChange, .reload: break
        }
        updateControls(hasPage: page, hasFile: true)
        preview.panel?.representedURL = session.url
        updateOptions()
    }

    func pageReady() {
        guard let page = preview.web?.web else { return }
        // Read the actual headings so fenced code, inline emphasis and repeated
        // headings work. The reader doesn't need to enable document scripts.
        let script = """
        Array.from(document.querySelectorAll('h1,h2,h3,h4,h5,h6')).slice(0, 1000)
            .map(h => [Number(h.tagName[1]), h.textContent.trim().slice(0, 240)])
        """
        page.evaluateJavaScript(script, in: nil, in: .defaultClient) { [weak self, weak page] result in
            guard let self, let page, self.preview.web?.web === page,
                  let rows = try? result.get() as? [[Any]] else { return }
            self.outline = rows.enumerated().compactMap { id, row in
                guard row.count == 2, let level = row[0] as? Int, let title = row[1] as? String,
                      !title.isEmpty else { return nil }
                return Heading(id: id, level: level, title: title)
            }
            if let selection = self.selection, !self.outline.contains(where: { $0.id == selection }) {
                self.selection = nil
            }
        }
    }

    func jump(to id: Int) {
        guard outline.contains(where: { $0.id == id }) else { return }
        selection = id
        preview.web?.web.callAsyncJavaScript("""
            document.querySelectorAll('h1,h2,h3,h4,h5,h6')[index]?.scrollIntoView({block: 'start'})
            """, arguments: ["index": id], in: nil, in: .defaultClient, completionHandler: nil)
    }

    func navigate(to index: Int) {
        guard history.files.indices.contains(index), index != history.index else { return }
        preview.show(history.files[index], reason: .history(index))
    }

    @objc private func openFile() { preview.app.chooseFile() }
    @objc func goBack() { navigate(to: history.index - 1) }
    @objc func goForward() { navigate(to: history.index + 1) }

    @objc func zoomIn() { setZoom(zoom + 0.1) }
    @objc func zoomOut() { setZoom(zoom - 0.1) }
    @objc func actualSize() { setZoom(1) }

    private func setZoom(_ value: CGFloat) {
        guard let page = preview.web?.web else { return }
        zoom = min(3, max(0.5, value))
        page.pageZoom = zoom
    }

    func focusSearch() {
        guard search.searchField.isEnabled else { return }
        search.beginSearchInteraction()
        search.searchField.selectText(nil)
    }

    func controlTextDidChange(_ obj: Notification) { findNext() }

    @objc private func findNext() { find(search.searchField.stringValue) }

    func find(_ text: String, backwards: Bool = false) {
        guard let page = preview.web?.web else { return }
        let config = WKFindConfiguration()
        config.backwards = backwards
        config.wraps = true
        config.caseSensitive = false
        page.find(text, configuration: config) { [weak self, weak page] result in
            guard let self, let page, page === self.preview.web?.web, text == self.search.searchField.stringValue else { return }
            self.search.searchField.textColor = text.isEmpty || result.matchFound ? .labelColor : .systemRed
        }
    }

    func handle(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .control, .option])
        if modifiers == [.command] || modifiers == [.command, .shift] {
            switch event.charactersIgnoringModifiers {
            case "[": goBack()
            case "]": goForward()
            case "=", "+": zoomIn()
            case "-": zoomOut()
            case "0": actualSize()
            case "g": find(search.searchField.stringValue, backwards: modifiers.contains(.shift))
            default: return false
            }
            return true
        }
        guard preview.session?.kind == .movie, modifiers.isEmpty,
              !(preview.panel?.firstResponder is NSTextView) else { return false }
        switch event.keyCode {
        case 49, 40: preview.media?.togglePlayback()
        case 123: preview.media?.step(-1)
        case 124: preview.media?.step(1)
        default: return false
        }
        return true
    }
}

private struct ReaderSidebar: View {
    @ObservedObject var tools: ReaderTools

    var body: some View {
        VStack(spacing: 4) {
            if !tools.outline.isEmpty {
                Picker("", selection: $tools.showFiles) {
                    Text("Outline").tag(false)
                    Text("Files").tag(true)
                }
                .labelsHidden().pickerStyle(.segmented).padding(.horizontal, 12).padding(.top, 10)
            }
            if tools.showFiles || tools.outline.isEmpty {
                List(selection: Binding<Int?>(get: { tools.history.index }, set: { index in
                    if let index { tools.navigate(to: index) }
                })) {
                    Section("Opened Files") {
                        ForEach(tools.history.files.indices.reversed(), id: \.self) { index in
                            let file = tools.history.files[index]
                            Label(file.lastPathComponent, systemImage: "doc").lineLimit(1)
                                .truncationMode(.middle).help(file.path).tag(index)
                        }
                    }
                }
            } else {
                List(selection: Binding<Int?>(get: { tools.selection }, set: { id in
                    if let id { tools.jump(to: id) }
                })) {
                    Section(tools.preview.session?.url.lastPathComponent ?? "") {
                        ForEach(tools.outline) { heading in
                            Text(verbatim: heading.title).lineLimit(2)
                                .padding(.leading, CGFloat(heading.level - 1) * 10)
                                .help(heading.title).tag(heading.id)
                        }
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }
}
