import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data(("orca-preview: " + message + "\n").utf8))
    exit(1)
}

var arguments = Array(CommandLine.arguments.dropFirst())
if arguments == ["--help"] || arguments == ["-h"] {
    print("""
    Usage: orca-preview [FILE]
           orca-preview --editor FILE[:LINE[:COLUMN]]

    With no file, show the main window. When set as $EDITOR or run with
    --editor, send source code, directories and unrecognized paths to Zed.
    Use -- before a path to force a preview.
    """)
    exit(0)
}
// Warp expects a single executable in $EDITOR. Keep direct invocations useful
// in other terminals without requiring a shell script or an extra alias.
let configured = ProcessInfo.processInfo.environment["EDITOR"].map { ($0 as NSString).lastPathComponent }
let flag = arguments.first
let editor = flag == "--editor" || (flag != "--" && flag != nil && configured == "orca-preview")
if flag == "--editor" || flag == "--" { arguments.removeFirst() }
let task = Process()
switch CommandRoute.resolve(arguments, editor: editor) {
case .preview(let file):
    guard let executable = Bundle.main.executableURL?.resolvingSymlinksInPath() else { fail("Missing executable.") }
    let app = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    guard Bundle(url: app)?.bundleIdentifier == "orca-studio.preview" else {
        fail("Run the command bundled inside Orca Preview.app.")
    }
    task.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    task.arguments = ["-a", app.path] + (file.map { [$0.path] } ?? [])
case .editor(let original):
    // Never invoke $EDITOR recursively or pass shell-interpreted file names.
    task.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    task.arguments = ["zed"] + original
case .error(let message):
    fail(message)
}
do {
    try task.run()
    task.waitUntilExit()
    exit(task.terminationStatus)
} catch { fail(error.localizedDescription) }
