#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Fresh checkouts use ad hoc signing. Keep stable local identities out of source control.
identity=${ORCA_SIGN_IDENTITY:-$(git config --local --get orcapreview.signingIdentity 2>/dev/null || true)}
team=${ORCA_DEVELOPMENT_TEAM:-$(git config --local --get orcapreview.developmentTeam 2>/dev/null || true)}
if [[ -n "$identity" || -n "$team" ]]; then
    if [[ ! "$identity" =~ ^[0-9A-F]{40}$ || ! "$team" =~ ^[A-Z0-9]{10}$ ]]; then
        echo "Provide both a signing certificate SHA-1 fingerprint and a team ID. See CONTRIBUTING.md." >&2
        exit 1
    fi
    if ! security find-identity -v -p codesigning | awk -v id="$identity" '$2 == id {found=1} END {exit !found}'; then
        echo "Configured signing identity not found. Check Keychain Access." >&2
        exit 1
    fi
else
    identity=-
    echo "Using ad hoc signing for local testing."
fi

xcodegen generate
xcodebuild -project OrcaPreview.xcodeproj -scheme OrcaPreview -configuration Release \
    -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath "$PWD/.build" \
    "$@" CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM="$team" CODE_SIGN_IDENTITY="$identity" \
    CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO build

app="$PWD/.build/Build/Products/Release/Orca Preview.app"
Tests/check-bundle.sh "$app"
if [[ "$identity" == "-" ]]; then exit 0; fi

temp=$(mktemp -d "${TMPDIR:-/tmp}/orca-cert.XXXXXXXX")
trap '/bin/rm -r "$temp"' EXIT
for bundle in "$app" "$app/Contents/Helpers/orca-preview" "$app/Contents/Helpers/Orca Preview Finder.app" "$app/Contents/PlugIns/OrcaPreviewExtension.appex"; do
    codesign -d --extract-certificates="$temp/cert" "$bundle"
    actual=$(shasum -a 1 "$temp/cert0" | awk '{print toupper($1)}')
    actualTeam=$(codesign -dv "$bundle" 2>&1 | sed -n 's/^TeamIdentifier=//p')
    if [[ "$actual" != "$identity" || "$actualTeam" != "$team" ]]; then
        echo "Signing identity mismatch: $bundle" >&2
        exit 1
    fi
    echo "✓ $(basename "$bundle") · signing identity verified"
done
