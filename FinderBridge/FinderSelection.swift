import Cocoa
import ApplicationServices

protocol FinderNode: Equatable {
    func attribute<T>(_ name: String) -> T?
    func item(in attribute: String, at index: Int) -> Self?
    func select(_ item: Self, using attribute: String) -> Bool
}

extension AXUIElement: FinderNode {
    func attribute<T>(_ name: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success else { return nil }
        return value as? T
    }

    func item(in attribute: String, at index: Int) -> Self? {
        var values: CFArray?
        guard AXUIElementCopyAttributeValues(self, attribute as CFString, index, 1, &values) == .success
        else { return nil }
        return (values as? [Self])?.first
    }

    func select(_ item: AXUIElement, using attribute: String) -> Bool {
        guard AXUIElementSetAttributeValue(self, attribute as CFString, [item] as CFArray) == .success
        else { return false }
        AXUIElementPerformAction(item, "AXScrollToVisible" as CFString)
        return true
    }
}

private extension FinderNode {
    var role: String { attribute(kAXRoleAttribute) ?? "" }
    var children: [Self] { attribute(kAXChildrenAttribute) ?? [] }
    func fileURL(_ key: String) -> URL? {
        if let url: URL = attribute(key), url.isFileURL { return url }
        if let value: String = attribute(key), let url = URL(string: value), url.isFileURL { return url }
        return nil
    }

    func file(in window: Self, depth: Int = 0) -> URL? {
        if let url = fileURL(kAXURLAttribute) { return url }
        if depth == 0, role == "AXImage", let folder = window.fileURL(kAXDocumentAttribute),
           let name: String = attribute(kAXTitleAttribute) ?? attribute(kAXDescriptionAttribute),
           !name.contains("/"), !name.contains("\0"), !name.hasPrefix("."), !name.isEmpty {
            return folder.appendingPathComponent(name, isDirectory: false)
        }
        guard depth < 3 else { return nil }
        for child in children.prefix(5) {
            if let url = child.file(in: window, depth: depth + 1) { return url }
        }
        return nil
    }
}

struct FinderSelection<Node: FinderNode> {
    let app: Node

    // Hold only the originating Finder view. Never enumerate a folder on disk
    // or infer its ordering from filenames. Finder can sort and group arbitrarily.
    struct Cursor {
        let window: Node
        let container: Node
        let selectedAttribute: String

        private var selected: Node? {
            guard let items: [Node] = container.attribute(selectedAttribute), items.count == 1 else { return nil }
            return items.first
        }
        var url: URL? { selected?.file(in: window) }

        enum Move: Equatable { case opened(URL), boundary, lost }

        func move(from current: URL, by step: Int, accepting: (URL) -> Bool) -> Move {
            guard step == 1 || step == -1, let row = selected, row.file(in: window) == current else { return .lost }
            let key = selectedAttribute == kAXSelectedRowsAttribute ? kAXRowsAttribute : kAXChildrenAttribute
            var index: Int
            if let i: Int = row.attribute(kAXIndexAttribute), i >= 0, container.item(in: key, at: i) == row {
                index = i
            } else {
                // Icon views and some Finder columns omit AXIndex.
                guard let items: [Node] = container.attribute(key),
                      let i = items.firstIndex(of: row) else { return .lost }
                index = i
            }
            // Bound AX work when there are many unrelated files between clips.
            for _ in 0..<128 {
                index += step
                guard index >= 0, let candidate = container.item(in: key, at: index) else { return .boundary }
                guard let next = candidate.file(in: window), PreviewKind.detect(next) != nil,
                      accepting(next) else { continue }
                guard selected == row, container.select(candidate, using: selectedAttribute),
                      url == next else { return .lost }
                return .opened(next)
            }
            return .boundary
        }
    }

    /// Fail open for text editors, search, modal sheets, menus and multiple selections.
    func cursor() -> Cursor? {
        guard let window: Node = app.attribute(kAXFocusedWindowAttribute),
              window.attribute(kAXSubroleAttribute) == "AXStandardWindow",
              window.attribute(kAXModalAttribute) != true,
              let focus: Node = app.attribute(kAXFocusedUIElementAttribute),
              ["AXOutline", "AXTable", "AXList", "AXBrowser", "AXScrollArea", "AXGroup",
               "AXRow", "AXCell", "AXImage", "AXCollection", "AXGrid"].contains(focus.role) else { return nil }
        func selection(in node: Node) -> Cursor? {
            for key in [kAXSelectedRowsAttribute, kAXSelectedChildrenAttribute] {
                if let items: [Node] = node.attribute(key), !items.isEmpty {
                    return Cursor(window: window, container: node, selectedAttribute: key)
                }
            }
            return nil
        }
        var node = focus
        for _ in 0..<5 {
            guard !["AXWindow", "AXToolbar", "AXSheet", "AXMenu", "AXTextField"].contains(node.role) else { break }
            if let selected = selection(in: node) { return selected }
            if node.attribute(kAXIdentifierAttribute) == "IconView" {
                for list in node.children.prefix(3) where ["AXList", "AXGroup"].contains(list.role) {
                    if let selected = selection(in: list) { return selected }
                }
            }
            if node.role == "AXBrowser" {
                for column in node.children.reversed().prefix(3) {
                    if let selected = selection(in: column) ?? column.children.first.flatMap(selection) {
                        return selected
                    }
                }
            }
            guard let parent: Node = node.attribute(kAXParentAttribute) else { break }
            node = parent
        }
        return nil
    }
}
