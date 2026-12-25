<p align="center"><img src="docs/assets/orca-preview.png" width="112" alt="Orca Preview"></p>

# Orca Preview

**Press Space in Finder to see what your agent just changed.**

[Website](https://preview.orca-studio.cn) · [Simplified Chinese](README_ZH.md) · [Install](#install) · [Build from source](#build-from-source) · [Issues](https://github.com/orca-studio/orca-preview/issues)

Check a storyboard, listen to a voiceover, read the subtitles, then step through the final cut. Use the arrow keys in Finder to move through previews. For longer reads, open the main window from the menu bar or your terminal.

Leave an Orca window open while your agent changes a stylesheet or exports a new video to the same path. The preview refreshes automatically and tries to keep your place.

<p align="center"><img src="docs/assets/setup-en.png" width="470" alt="Orca Preview setup with the Finder Spacebar Preview switch"></p>

## What you can preview

- **HTML** opens in a window sized for the page. Trust a project folder to enable local scripts, images, stylesheets and data.
- **MP4, MOV and M4V** play automatically. Press **K** to pause or resume, and **← / →** to step through frames. Codec support depends on macOS.
- **WAV, MP3 and M4A** play once. Drag the red playhead along the waveform to listen again from a specific point.
- **Markdown, SRT and JSON** appear as formatted documents, timed captions and structured data. Markdown rendering is built in.
- **Folders** show estimated disk usage, file counts and the five largest immediate children.
- **Source files** show metadata and shortcuts to local editors such as VS Code and Zed.

## Install

Orca Preview runs on **macOS 13 or later** with Apple silicon. Install it with [Homebrew](https://brew.sh).

```sh
brew install --cask orca-studio/tap/orca-preview
```

Or download the DMG from the [latest release](https://github.com/orca-studio/orca-preview/releases/latest) and drag the app to Applications. Both are signed and notarized by Apple.

## Build from source

Building requires full Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

[Download the source ZIP](https://github.com/orca-studio/orca-preview/archive/refs/heads/main.zip), unpack it and run these commands in the project directory.

```sh
brew install xcodegen
./scripts/build-local.sh
open ".build/Build/Products/Release/Orca Preview.app"
```

Xcode fetches Swift packages on the first build. Fresh checkouts use ad hoc signing. For a stable identity across builds, see [Local signing](CONTRIBUTING.md#local-signing).

## Try it

1. **Open a file.** Click the orca icon in the menu bar and choose **Open File…**. Select [Example.srt](Tests/Example.srt) to preview subtitles without granting Finder access.
2. **Preview from Finder.** In **Settings…**, turn on **Finder Spacebar Preview** and follow the macOS permission prompt. Select a video in Finder and press **Space**. Use **↑ / ↓** to switch files and **Space** or **Esc** to close the preview.
3. **Watch a page update.** Open [intro.html](Tests/Project/scenes/intro.html). Click the **…** button, choose **Trust Project…** and select `Tests/Project`. Change `fps` in [scene.json](Tests/Project/assets/scene.json) from 24 to 30 and save. The frame rate updates in the open preview.

## Read a file from your terminal

The main window has a collapsible outline, file history, search (⌘F), zoom and sharing. It appears in the Dock while open. Finder Space uses a separate, temporary preview. Close the main window with ⌘W to return to the menu bar.

Homebrew adds the `orca-preview` command for you.

```sh
orca-preview README.md
```

If you installed the app another way, keep it in a stable location and link the bundled command yourself. The example assumes the app is in `/Applications` and `~/.local/bin` is on your PATH.

```sh
mkdir -p ~/.local/bin
ln -s "/Applications/Orca Preview.app/Contents/Helpers/orca-preview" ~/.local/bin/orca-preview
```

### Warp

Choose **$EDITOR** for file links under **Settings → Code → Editor and Code Review**. Turn off Warp’s built-in Markdown viewer for those links. With the Zed CLI installed, add the following after any existing editor settings in `~/.zshrc` and open a new Warp tab.

```sh
if [[ "${TERM_PROGRAM:-}" == WarpTerminal ]] && command -v orca-preview >/dev/null; then
  export EDITOR="$(command -v orca-preview)"
fi
```

⌘-click a local file path. Markdown, HTML, audio, video, subtitles and JSON open in Orca. Code, directories and unknown paths go to `zed`, including source locations like `main.py:42`. Other programs in the same shell also inherit `$EDITOR`. Keep a dedicated editor configured for commands that require saving changes. Use `orca-preview -- FILE` to force a preview, or `orca-preview --editor FILE` to try routing without changing your shell.

## Language

Orca Preview follows your Mac’s preferred languages and supports English and Simplified Chinese. To [set the language for this app](https://support.apple.com/guide/mac-help/change-the-system-language-mh26684/mac), go to **System Settings → General → Language & Region → Applications**. Add Orca Preview, choose a language and reopen the app.

## Permissions

The optional Finder helper runs outside the main app’s sandbox. Its key filter targets Finder only. The app leaves default file associations intact. macOS chooses the Quick Look provider for Markdown, SRT and JSON. Open a file from the menu bar to use Orca directly.

HTML scripts and neighboring files are blocked by default. Only trust folders you control. Trust covers HTML files throughout the selected directory and can be revoked. Remote APIs and CDNs are unsupported.

[Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [MIT](LICENSE) © 2026 Orca Studio
