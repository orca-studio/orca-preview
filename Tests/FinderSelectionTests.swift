import Cocoa

private final class Node: FinderNode {
    static func == (lhs: Node, rhs: Node) -> Bool { lhs === rhs }
    func item(in attribute: String, at index: Int) -> Node? {
        guard let items = values[attribute] as? [Node], items.indices.contains(index) else { return nil }
        return items[index]
    }
    func select(_ item: Node, using attribute: String) -> Bool {
        values[attribute] = [item]
        return true
    }
    var values: [String: Any]
    init(_ role: String, _ fields: [String: Any] = [:]) {
        values = fields
        values[kAXRoleAttribute] = role
    }
    func attribute<T>(_ name: String) -> T? { values[name] as? T }
}

func checkFinder() throws {
    let base = URL(fileURLWithPath: "/tmp/Project", isDirectory: true)
    let clip = base.appendingPathComponent("01 demo.MP4")
    func cursor(_ focus: Node, modal: Bool = false) -> FinderSelection<Node>.Cursor? {
        let window = Node("AXWindow", ["AXSubrole":"AXStandardWindow", "AXDocument": base.absoluteString, "AXModal":modal])
        return FinderSelection(app: Node("AXApplication", ["AXFocusedWindow":window, "AXFocusedUIElement":focus])).cursor()
    }
    func selected(_ focus: Node, modal: Bool = false) -> URL? {
        cursor(focus, modal: modal)?.url
    }
    let name = Node("AXTextField", ["AXURL":clip.absoluteString])
    let row = Node("AXRow", ["AXChildren":[Node("AXCell", ["AXChildren":[Node("AXImage"), name]])]])
    let list = Node("AXOutline", ["AXSelectedRows":[row]])
    let icon = Node("AXImage", ["AXTitle":clip.lastPathComponent])
    let collection = Node("AXCollection", ["AXIdentifier":"IconView","AXSelectedChildren":[icon]])
    let column = Node("AXList", ["AXSelectedChildren":[row]])
    try Smoke.check(selected(list) == clip && selected(collection) == clip && selected(column) == clip, "Finder selection fixtures")
    try Smoke.check(selected(Node("AXOutline", ["AXSelectedRows":[row,row]])) == nil &&
                    selected(Node("AXTextField", ["AXParent":list])) == nil &&
                    selected(Node("AXMenu")) == nil && selected(list, modal:true) == nil,
                    "Multi-selection, rename, menu and sheet pass through")
    try Smoke.check(PreviewKind.needsFinderBridge(clip) && PreviewKind.needsFinderBridge(base.appendingPathComponent("index.html"))
                    && ["wav", "MP3", "m4a"].allSatisfy { PreviewKind.needsFinderBridge(base.appendingPathComponent("sound." + $0)) }
                    && !PreviewKind.needsFinderBridge(base.appendingPathComponent("notes.md")), "Finder file routing")
    let page = base.appendingPathComponent("z.html")
    let text = base.appendingPathComponent("a.srt")
    let first = Node("AXRow", ["AXURL":page, "AXIndex":0])
    let third = Node("AXRow", ["AXURL":text, "AXIndex":4])
    list.values["AXRows"] = [first, Node("AXRow", ["AXURL":base.appendingPathComponent("ignore.tmp")]),
                             row, Node("AXRow", ["AXURL":base.appendingPathComponent("folder.mov")]), third]
    let navigation = cursor(list)!
    let accept: (URL) -> Bool = { $0.lastPathComponent != "folder.mov" }
    try Smoke.check(navigation.move(from: clip, by: -1, accepting: accept) == .opened(page)
                    && selected(list) == page && navigation.move(from: page, by: -1, accepting: accept) == .boundary,
                    "Finder order, previous, skip unsupported, stop at boundary")
    try Smoke.check((0..<20).allSatisfy { _ in
        navigation.move(from: page, by: 1, accepting: accept) == .opened(clip)
            && navigation.move(from: clip, by: 1, accepting: accept) == .opened(text)
            && navigation.move(from: text, by: -1, accepting: accept) == .opened(clip)
            && navigation.move(from: clip, by: -1, accepting: accept) == .opened(page)
    }, "80 rapid Finder selection changes")
    list.values["AXSelectedRows"] = [third]
    try Smoke.check(navigation.move(from: page, by: 1, accepting: accept) == .lost && selected(list) == text,
                    "Do not move a selection changed by someone else")
    list.values["AXSelectedRows"] = [row, third]
    try Smoke.check(navigation.move(from: clip, by: -1, accepting: accept) == .lost, "Ignore new multi-selection")
    collection.values["AXChildren"] = [icon,Node("AXImage", ["AXTitle":"z.html"])]
    try Smoke.check(cursor(collection)?.move(from: clip, by: 1, accepting: accept) == .opened(page)
                    && selected(collection) == page, "Icon view selection")
    column.values["AXChildren"] = [row, third]
    try Smoke.check(cursor(column)?.move(from: clip, by: 1, accepting: accept) == .opened(text)
                    && selected(column) == text, "Column selection")
}
