import Foundation

/// A command accepts one file. Editor invocations may also carry editor flags,
/// multiple files or a source location that must reach the editor unchanged.
enum CommandRoute: Equatable {
    case preview(URL?)
    case editor([String])
    case error(String)

    static func resolve(_ arguments: [String], editor: Bool) -> Self {
        guard arguments.count == 1, let argument = arguments.first, !argument.isEmpty else {
            if editor { return .editor(arguments) }
            return arguments.isEmpty ? .preview(nil) : .error("Expected a single file or folder.")
        }
        if editor && argument.hasPrefix("-") { return .editor(arguments) }
        var url: URL
        if argument.hasPrefix("file://") {
            guard let file = URL(string: argument), file.isFileURL,
                  (file.host ?? "").isEmpty || file.host == "localhost" else {
                return .error("Expected a local file URL.")
            }
            url = file
        } else {
            url = URL(fileURLWithPath: (argument as NSString).expandingTildeInPath)
        }
        let files = FileManager.default
        // A colon can be part of a real filename on macOS.
        if !files.fileExists(atPath: url.path) {
            let path = url.path.replacingOccurrences(of: #":[0-9]+(:[0-9]+)?$"#, with: "", options: .regularExpression)
            url = URL(fileURLWithPath: path)
        }
        guard files.fileExists(atPath: url.path), let kind = PreviewKind.detect(url) else {
            return editor ? .editor(arguments) : .error("Missing or unsupported file: " + argument)
        }
        if editor && (kind == .code || kind == .folder) { return .editor(arguments) }
        return .preview(url)
    }
}
