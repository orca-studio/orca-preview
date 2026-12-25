#!/bin/bash
# Build, sign with Developer ID, notarize and package dist/Orca-Preview.dmg.
# Nothing is tagged, uploaded to GitHub or pushed.
#
#   scripts/release.sh                  notarized DMG
#   scripts/release.sh --skip-notarize  local rehearsal, blocked by Gatekeeper on other Macs
#   scripts/release.sh --cask FILE      also write the version and SHA-256 into a Homebrew cask
set -euo pipefail

notarize=1
cask=
while [[ $# -gt 0 ]]; do
    case "$1" in
        --skip-notarize) notarize=0 ;;
        --cask)
            [[ -f "${2:-}" ]] || { echo "--cask needs an existing file." >&2; exit 1; }
            cask="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"
            shift ;;
        -h|--help) sed -n '2,/^set /s/^# \{0,1\}//p' "$0"; exit 0 ;;
        *) echo "Unknown option: $1" >&2; exit 1 ;;
    esac
    shift
done
cd "$(dirname "$0")/.."

if [[ "$(uname -m)" != arm64 ]]; then
    echo "Release builds target Apple silicon. Run this on an arm64 Mac." >&2
    exit 1
fi

team=${ORCA_DEVELOPMENT_TEAM:-$(git config --local --get orcapreview.developmentTeam 2>/dev/null || true)}
if [[ ! "$team" =~ ^[A-Z0-9]{10}$ ]]; then
    echo "Set ORCA_DEVELOPMENT_TEAM or orcapreview.developmentTeam. See CONTRIBUTING.md." >&2
    exit 1
fi
identity=${ORCA_RELEASE_IDENTITY:-$(security find-identity -v -p codesigning \
    | awk -v team="($team)" '/"Developer ID Application: / && index($0, team) {print $2}' | sort -u)}
if [[ ! "$identity" =~ ^[0-9A-F]{40}$ ]]; then
    echo "Expected one Developer ID Application certificate for $team. Set ORCA_RELEASE_IDENTITY to its SHA-1 fingerprint." >&2
    exit 1
fi

# Fail on missing prerequisites before spending time on a build.
profile=${NOTARY_PROFILE:-orca}
if (( notarize )); then
    if [[ -n "$(git status --porcelain)" ]]; then
        echo "Commit or remove local changes before building a release." >&2
        exit 1
    fi
    if ! xcrun notarytool history --keychain-profile "$profile" >/dev/null; then
        echo "Notary profile '$profile' is unavailable. Create it once with:" >&2
        echo "  xcrun notarytool store-credentials $profile --apple-id <Apple ID> --team-id $team" >&2
        exit 1
    fi
fi

# Notarization requires a secure timestamp, which a plain Xcode build leaves out.
# It also keeps debug symbols, which record source paths on this Mac. Strip them before signing.
ORCA_SIGN_IDENTITY="$identity" ORCA_DEVELOPMENT_TEAM="$team" \
    scripts/build-local.sh -quiet OTHER_CODE_SIGN_FLAGS=--timestamp \
    DEPLOYMENT_POSTPROCESSING=YES STRIP_INSTALLED_PRODUCT=YES STRIP_STYLE=debugging

app="$PWD/.build/Build/Products/Release/Orca Preview.app"
for bundle in "$app" "$app/Contents/Helpers/orca-preview" "$app/Contents/Helpers/Orca Preview Finder.app" "$app/Contents/PlugIns/OrcaPreviewExtension.appex"; do
    signature=$(codesign -dvv "$bundle" 2>&1)
    entitlements=$(codesign -d --entitlements - --xml "$bundle" 2>/dev/null)
    if [[ "$signature" != *"Authority=Developer ID Application: "* || "$signature" != *"Timestamp="* \
        || "$signature" != *"(runtime)"* || "$entitlements" == *get-task-allow* ]]; then
        echo "Not ready for notarization: $bundle" >&2
        exit 1
    fi
    echo "✓ $(basename "$bundle") · Developer ID, timestamp and hardened runtime"
done
# grep exits with 1 only when it read everything and found nothing.
status=0
leaks=$(LC_ALL=C /usr/bin/grep -rlaF -e "$HOME/" -e "$PWD/" "$app") || status=$?
if (( status != 1 )); then
    printf 'Local paths found in the app, or the check failed:\n%s\n' "$leaks" >&2
    exit 1
fi
echo "✓ No local paths in the app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")

temp=$(mktemp -d "${TMPDIR:-/tmp}/orca-release.XXXXXXXX")
trap '/bin/rm -r "$temp"' EXIT
if (( notarize )); then
    # Homebrew copies the app out of the DMG, so the app needs its own ticket.
    ditto -c -k --keepParent "$app" "$temp/app.zip"
    xcrun notarytool submit "$temp/app.zip" --keychain-profile "$profile" --wait
    xcrun stapler staple "$app"
fi

stage="$temp/dmg"
mkdir -p "$stage/Licenses" dist
ditto "$app" "$stage/Orca Preview.app"
ln -s /Applications "$stage/Applications"
packages=.build/SourcePackages/checkouts
cp LICENSE "$stage/Licenses/Orca Preview.txt"
cp "$packages/swift-markdown/LICENSE.txt" "$stage/Licenses/swift-markdown.txt"
cp "$packages/swift-markdown/NOTICE.txt" "$stage/Licenses/swift-markdown NOTICE.txt"
cp "$packages/swift-cmark/COPYING" "$stage/Licenses/swift-cmark.txt"

dmg=dist/Orca-Preview.dmg
hdiutil create -quiet -ov -volname "Orca Preview" -srcfolder "$stage" -format UDZO "$dmg"
codesign --sign "$identity" --timestamp "$dmg"
if (( notarize )); then
    xcrun notarytool submit "$dmg" --keychain-profile "$profile" --wait
    xcrun stapler staple "$dmg"
    spctl --assess --type execute --verbose=2 "$app"
    spctl --assess --type open --context context:primary-signature --verbose=2 "$dmg"
fi

sha256=$(shasum -a 256 "$dmg" | awk '{print $1}')
if [[ -n "$cask" ]]; then
    sed -i '' -E "s/^( *version )\".*\"/\1\"$version\"/; s/^( *sha256 )\".*\"/\1\"$sha256\"/" "$cask"
    if ! grep -qF "version \"$version\"" "$cask" || ! grep -qF "sha256 \"$sha256\"" "$cask"; then
        echo "Could not update version and sha256 in $cask" >&2
        exit 1
    fi
    echo "✓ Updated $cask"
fi

echo "✓ $dmg · $version · sha256 $sha256"
if (( notarize )); then
    echo "To publish after pushing this commit:"
    echo "  gh release create v$version $dmg --target $(git rev-parse HEAD) --title \"Orca Preview $version\" --generate-notes"
else
    echo "Rehearsal only. This DMG is not notarized. Do not publish it."
fi
