# Contributing to Orca Preview

Keep the loop short between a file changing on disk and someone seeing or hearing the result. A good first issue describes one file, one action in Finder and one unexpected outcome. Reports and pull requests in English or Chinese are welcome.

## Before submitting a change

1. Include the macOS version, file format and whether you opened the file from Finder or the menu bar. For HTML, mention whether you trusted a project directory. For video, include the codec if known.
2. Use a small, synthetic example. Remove private paths, client media and account information. Report security issues [privately](SECURITY.md).
3. Explain how to reproduce the behavior. Add a regression test in `Tests/` where practical. Write commit messages in English.

## Build and test

Install full Xcode 26 or later and select it as your active developer directory. The deployment target is macOS 13. The generated Xcode project and build products are local to your checkout. Change `project.yml` to edit project settings.

```sh
brew install xcodegen ffmpeg
./scripts/build-local.sh
./Tests/smoke.sh
```

The build script runs XcodeGen and builds the Release scheme for the current Mac. It checks the app, extension, CLI and helper with `Tests/check-bundle.sh`. It does not install the app, change Finder permissions or publish binaries.

The smoke suite generates silent audio and synthetic video in a temporary directory. FFmpeg needs libx264, libx265 and libmp3lame. The suite exercises WebKit and AVPlayer in a sandboxed test app. Run it from a logged-in macOS session. Finder selections are simulated.

For changes to Finder routing, test a single HTML file, video, audio clip and folder in Finder list view. Check Space to open and close, **↑ / ↓** to move by one supported entry, and **Esc** to close. Renaming, multiple selection and modifier shortcuts must keep their normal Finder behavior. Check again after disabling the helper. See the [Chinese guide](docs/guide.md) for permission and login troubleshooting.

## Local signing

A fresh checkout uses an ad hoc signature. Rebuilding can invalidate macOS permissions. For a persistent development build, get the certificate fingerprint from `security find-identity -v -p codesigning` and the team ID from your Apple developer account. Store both in your local Git configuration.

```sh
git config --local orcapreview.signingIdentity '<40-character uppercase SHA-1 fingerprint>'
git config --local orcapreview.developmentTeam '<10-character team ID>'
./scripts/build-local.sh
```

You can also set `ORCA_SIGN_IDENTITY` and `ORCA_DEVELOPMENT_TEAM` in the environment. If either is configured, the script requires a matching identity and verifies all four signatures. Use a consistent location such as `~/Applications/Orca Preview.app` before granting Finder access or enabling launch at login. Quit any existing copy before replacing it.

## Releasing

Maintainers build the installer on an Apple silicon Mac with a Developer ID Application certificate. Set the team ID as described above and save the notary credentials once.

```sh
xcrun notarytool store-credentials orca --apple-id '<Apple ID>' --team-id '<10-character team ID>'
```

1. Update `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `project.yml`. Commit and push the change.
2. Run `./scripts/release.sh --cask ../homebrew-tap/Casks/orca-preview.rb`. It signs and notarizes the app and `dist/Orca-Preview.dmg`, adds dependency licenses to the DMG and writes the version and checksum to the cask.
3. Run the `gh release create` command that the script prints. Then commit and push the cask.

Use `--skip-notarize` to rehearse without contacting the notary service. Set `NOTARY_PROFILE` for a different credential profile, or `ORCA_RELEASE_IDENTITY` to choose between several certificates. The script does not publish anything.

## Code map

| Directory | Responsibility |
| --- | --- |
| [App](App) | Menu bar, windows, settings, bookmarks and preview sessions |
| [FinderBridge](FinderBridge) | Optional Finder key handling and selection navigation |
| [PreviewExtension](PreviewExtension) | Quick Look entry point and document renderers |
| [Shared](Shared) | File detection, WebKit, AVKit, waveform, folder usage, sizing and refresh |
| [Tests](Tests) | Fixtures, bundle checks and smoke tests |

The app uses [Swift Markdown](https://github.com/swiftlang/swift-markdown) and [swift-cmark](https://github.com/swiftlang/swift-cmark) through Swift Package Manager. Those dependencies carry their own licenses and notices in their respective source trees. Include the applicable license and notice files when distributing binaries.
