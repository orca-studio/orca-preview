#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="${1:-$PWD/.build/Build/Products/Release/Orca Preview.app}"
helper="$app/Contents/Helpers/Orca Preview Finder.app"
codesign --verify --strict --deep "$app"
cmp "$app/Contents/Resources/Orca.icns" "$helper/Contents/Resources/Orca.icns"
# On newer macOS versions the layered icon comes from the asset catalog.
for bundle in "$app" "$helper"; do
    xcrun assetutil --info "$bundle/Contents/Resources/Assets.car" | xcrun swift -e '
        import Foundation
        let data = FileHandle.standardInput.readDataToEndOfFile()
        let catalog = try JSONSerialization.jsonObject(with: data) as! [[String: Any]]
        let sizes = Set(catalog.filter {
            $0["Name"] as? String == "Orca" && $0["AssetType"] as? String == "Icon Image"
        }.compactMap { $0["PixelWidth"] as? Int })
        guard sizes.isSuperset(of: [32, 64, 128, 256, 512, 1024]) else {
            print("Incomplete Orca icon catalog:", sizes.sorted()); exit(1)
        }'
done
# Checking the raw plist alone misses the localized name that macOS displays.
xcrun swift -e '
import AppKit
let ids = ["orca-studio.preview", "orca-studio.preview.finder"]
for (path, id) in zip(CommandLine.arguments.dropFirst(), ids) {
    let url = URL(fileURLWithPath: path)
    guard let bundle = Bundle(url: url), bundle.bundleIdentifier == id,
          bundle.object(forInfoDictionaryKey: "LSUIElement") as? Bool == true,
          bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String == "Orca Preview",
          bundle.object(forInfoDictionaryKey: "CFBundleIconFile") as? String == "Orca",
          bundle.object(forInfoDictionaryKey: "CFBundleIconName") as? String == "Orca",
          try url.resourceValues(forKeys: [.localizedNameKey]).localizedName == "Orca Preview"
    else { print("Unexpected bundle identity:", path); exit(1) }
    print("✓", id, "→ Orca Preview")
}
let root = URL(fileURLWithPath: CommandLine.arguments[1])
guard let iconURL = Bundle(url: root)?.url(forResource: "OrcaPreviewMenuTemplate", withExtension: "svg"),
      let icon = NSImage(contentsOf: iconURL), icon.isValid, icon.size == NSSize(width: 18, height: 18)
else { print("Missing or invalid Orca menu bar icon"); exit(1) }
print("✓ Orca menu bar icon loads at 18 pt")
let ext = root.appendingPathComponent("Contents/PlugIns/OrcaPreviewExtension.appex")
for url in [root, ext] {
    guard let bundle = Bundle(url: url), bundle.developmentLocalization == "en",
          Set(["en", "zh-Hans"]).isSubset(of: bundle.localizations),
          let path = bundle.url(forResource: "zh-Hans", withExtension: "lproj"),
          let chinese = Bundle(url: path),
          chinese.localizedString(forKey: "Disk Usage", value: nil, table: nil) == "磁盘占用"
    else { print("Missing English or Simplified Chinese resources:", url.lastPathComponent); exit(1) }
}
print("✓ App and Quick Look include English and Simplified Chinese")
let required = Set(["public.python-script", "com.netscape.javascript-source", "public.source-code"])
guard let declarations = Bundle(url: root)?.infoDictionary?["CFBundleDocumentTypes"] as? [[String: Any]],
      let code = declarations.first(where: { $0["CFBundleTypeName"] as? String == "Source code" }),
      code["LSHandlerRank"] as? String == "None",
      let types = code["LSItemContentTypes"] as? [String], required.isSubset(of: types),
      let entry = Bundle(url: ext)?.infoDictionary?["NSExtension"] as? [String: Any],
      let attributes = entry["NSExtensionAttributes"] as? [String: Any],
      let previews = attributes["QLSupportedContentTypes"] as? [String], Set(types).isSubset(of: previews)
else { print("Inconsistent source code preview types"); exit(1) }
print("✓ App and Quick Look declare common source types without requesting default handler status")
' "$app" "$helper"
