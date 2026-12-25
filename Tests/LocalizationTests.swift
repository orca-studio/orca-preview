import Foundation

extension Smoke {
    static var chinese: Bool { ProcessInfo.processInfo.environment["ORCA_TEST_LANGUAGE"] == "zh-Hans" }

    @MainActor
    static func checkLocalization() throws {
        let expected = chinese ? "zh-Hans" : "en"
        try check(Bundle.main.preferredLocalizations.first == expected,
                  "Bundle resolves to \(expected) for \(Locale.preferredLanguages.first ?? "default")")
        try check(String(localized: "Trust Project…") == (chinese ? "信任项目…" : "Trust Project…") &&
                  String(localized: "Finder Spacebar Preview") == (chinese ? "Finder 空格预览" : "Finder Spacebar Preview"),
                  "Project and Finder labels match the localized README")
        let instructions = FinderController.permissionInstructions
        try check(instructions.contains(FinderController.permissionPane) &&
                  instructions.localizedCaseInsensitiveContains(chinese ? "允许" : "allow") && !instructions.contains("%@"),
                  "Permission instructions include the localized pane")
        let one = FolderUsage(files: 1, folders: 1)
        let many = FolderUsage(files: 2, folders: 0)
        try check(one.itemCounts == (chinese ? "1 个文件 · 1 个子文件夹" : "1 file · 1 subfolder") &&
                  many.itemCounts == (chinese ? "2 个文件 · 0 个子文件夹" : "2 files · 0 subfolders"),
                  "Folder counts use localized plurals")
        let rawName = "90% · 项目.html"
        let title = String(localized: "\(rawName) · Updated")
        try check(title == rawName + (chinese ? " · 已更新" : " · Updated"),
                  "Interpolated filenames retain their original characters")
        try check(SubtitleRenderer.html(from: "").contains(chinese ? "字幕文件为空" : "This subtitle file is empty.") &&
                  JSONRenderer.html(from: "<bad>").contains(chinese ? "JSON 无效" : "Invalid JSON"),
                  "Generated Quick Look messages use the selected language")
    }
}
