<p align="center"><img src="docs/assets/orca-preview.png" width="112" alt="Orca Preview"></p>

# Orca Preview

**Press Space in Finder to see what your agent just changed.**

[Website](https://preview.orca-studio.cn) · [简体中文](README_ZH.md) · [Build from source](#build-from-source) · [Issues](https://github.com/orca-studio/orca-preview/issues)

Check a storyboard, listen to a voiceover, read the subtitles, then step through the final cut. Orca Preview lives in the Mac menu bar and lets you move through those files with the arrow keys.

Leave an Orca window open while your agent changes a stylesheet or exports a new video to the same path. The preview refreshes automatically and tries to keep your place.

| [HTML scene](Tests/Project/scenes/intro.html) | [Bilingual subtitles](Tests/Example.srt) |
| --- | --- |
| ![A scene with local CSS, an SVG wave and frame rate data](docs/assets/html.png) | ![Three pairs of Chinese and English subtitles with timecodes](docs/assets/srt.png) |

## What you can preview

- **HTML** opens in a window sized for the page. Trust a project folder to enable local scripts, images, stylesheets and data.
- **MP4, MOV and M4V** play automatically. Press **K** to pause or resume, and **← / →** to step through frames. Codec support depends on macOS.
- **WAV, MP3 and M4A** play once. Drag the red playhead along the waveform to listen again from a specific point.
- **Markdown, SRT and JSON** appear as formatted documents, timed captions and structured data. Markdown rendering is built in.
- **Folders** show estimated disk usage, file counts and the five largest immediate children.
- **Source files** show metadata and shortcuts to local editors such as VS Code and Zed.

## Build from source

The app runs on **macOS 13 or later**. Building requires full Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen). There is no signed, notarized installer yet.

[Download the source ZIP](https://github.com/orca-studio/orca-preview/archive/refs/heads/main.zip), unpack it and run these commands in the project directory.

```sh
brew install xcodegen
./scripts/build-local.sh
open ".build/Build/Products/Release/Orca Preview.app"
```

Xcode fetches Swift packages on the first build. Fresh checkouts use ad hoc signing. For a stable identity across builds, see [Local signing](CONTRIBUTING.md#local-signing). The app interface is primarily in Chinese.

## Try it

1. Click the orca magnifier in the menu bar and choose **打开文件…** (Open File). Open [Example.srt](Tests/Example.srt). This works without Finder access.
2. To preview from Finder, enable **Finder 空格预览** in settings and follow the macOS permission prompt. Select a video, press **Space**, move between files with **↑ / ↓** and close with **Space** or **Esc**.
3. Open [intro.html](Tests/Project/scenes/intro.html). Choose **… → 信任项目…** (Trust Project) and select `Tests/Project`. Change `fps` in [scene.json](Tests/Project/assets/scene.json) from 24 to 30. Save and watch the preview update.

## Permissions

The optional Finder helper runs outside the main app’s sandbox. Its key filter targets Finder only. The app leaves default file associations intact. macOS chooses the Quick Look provider for Markdown, SRT and JSON. Open a file from the menu bar to use Orca directly.

HTML scripts and neighboring files are blocked by default. Only trust folders you control. Trust covers HTML files throughout the selected directory and can be revoked. Remote APIs and CDNs are unsupported.

[Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [MIT](LICENSE) © 2026 Orca Studio
