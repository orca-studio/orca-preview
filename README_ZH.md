<p align="center"><img src="docs/assets/orca-preview.png" width="112" alt="Orca Preview"></p>

# Orca Preview

**在 Finder 按下空格，查看 Agent 刚改好的文件。**

[官网](https://preview.orca-studio.cn) · [英文版](README.md) · [使用指南](docs/guide.md) · [安装](#install) · [从源码构建](#build-from-source) · [反馈问题](https://github.com/orca-studio/orca-preview/issues)

做一条视频时，你可能刚看完网页分镜，又要试听配音、核对字幕，再回到成片看一个转场。在 Finder 选中素材，按一次空格，用方向键接着看。要读长文，可以从菜单栏或终端打开主窗口。

让 Agent 修改网页的样式，或者重新导出视频。只要它写回同一路径，Orca 的预览窗口就会自动更新，并尽量保留阅读或播放位置。

<p align="center"><img src="docs/assets/setup-zh-Hans.png" width="470" alt="Orca Preview 初次设置中的 Finder 空格预览开关"></p>

## 按空格能看到什么

| 文件 | 预览方式 |
| --- | --- |
| HTML、HTM | 长文和演示稿使用不同的窗口比例。信任项目后可以加载目录内的样式、图片、脚本和数据。 |
| MP4、MOV、M4V | 自动播放，按 **K** 暂停或继续，按 **← / →** 逐帧查看。解码能力取决于 macOS。 |
| WAV、MP3、M4A | 自动试听一次。波形上的红线指示当前位置，拖动可跳到细节处重听。 |
| Markdown、SRT、JSON | 阅读排版后的文档、带时间码的字幕和结构化数据。内置 Markdown 渲染器。 |
| 文件夹 | 查看估算的磁盘占用、文件数量，以及占用最大的五个直属文件或子目录。 |
| 源代码 | 查看语言、大小和修改时间，按需交给已安装的 VS Code、Zed 等编辑器。 |

<a id="install"></a>

## 安装

支持搭载 Apple 芯片、运行 **macOS 13 及以上**的 Mac。使用 [Homebrew](https://brew.sh/zh-cn/) 安装：

```sh
brew install --cask orca-studio/tap/orca-preview
```

也可以从[最新版本](https://github.com/orca-studio/orca-preview/releases/latest)下载 DMG，把应用拖到「应用程序」。两种方式安装的都是经过 Apple 公证的签名版本。

<a id="build-from-source"></a>

## 从源码构建

构建需要完整的 Xcode 26 或更高版本和 [XcodeGen](https://github.com/yonaskolb/XcodeGen)。

[下载源码 ZIP](https://github.com/orca-studio/orca-preview/archive/refs/heads/main.zip)，解压后在项目根目录运行以下命令。

```sh
brew install xcodegen
./scripts/build-local.sh
open ".build/Build/Products/Release/Orca Preview.app"
```

首次构建会下载 Swift 依赖。默认使用临时签名，适合在自己的 Mac 上试用。需要长期使用 Finder 授权或登录启动时，请看[固定签名和安装位置](CONTRIBUTING.md#local-signing)。

## 第一次预览

1. **打开文件。** 点击菜单栏带虎鲸的放大镜，选择「打开文件…」，用 [Example.srt](Tests/Example.srt) 试读字幕。这一步无需授权访问 Finder。
2. **在 Finder 中预览。** 打开「设置…」，开启「Finder 空格预览」，按 macOS 提示授权。在 Finder 选中一个视频，按 **空格** 打开，用 **↑ / ↓** 切换文件，按 **空格** 或 **Esc** 关闭。
3. **查看网页更新。** 打开 [intro.html](Tests/Project/scenes/intro.html)，点「… → 信任项目…」，选择 `Tests/Project`。把 [scene.json](Tests/Project/assets/scene.json) 里的 `fps` 从 24 改成 30 并保存。预览窗口里的帧率会随之更新。

## 从终端打开文件

主窗口提供可折叠的大纲、文件历史、文内搜索（⌘F）、缩放和分享。主窗口打开时会显示 Dock 图标，按 ⌘W 关闭后回到菜单栏。Finder 空格预览使用独立窗口，不会替换正在阅读的文档。

用 Homebrew 安装后，可以直接使用 `orca-preview` 命令。

```sh
orca-preview README_ZH.md
```

用其他方式安装时，需要自己链接应用内的命令。下面的例子假设应用在 `/Applications`，且 `~/.local/bin` 在 PATH 中。

```sh
mkdir -p ~/.local/bin
ln -s "/Applications/Orca Preview.app/Contents/Helpers/orca-preview" ~/.local/bin/orca-preview
```

### 在 Warp 里使用

在 Warp 设置的代码编辑器选项里，将文件链接的打开方式设为 **$EDITOR**，关闭默认使用内置 Markdown 阅读器的选项。安装 Zed 命令行工具后，把下面这段放在 `~/.zshrc` 已有的编辑器设置之后，再打开新的 Warp 标签页。

```sh
if [[ "${TERM_PROGRAM:-}" == WarpTerminal ]] && command -v orca-preview >/dev/null; then
  export EDITOR="$(command -v orca-preview)"
fi
```

按住 ⌘ 点击本地路径，Markdown、HTML、音视频、字幕和 JSON 会交给 Orca。代码、目录和未知路径交给 `zed`，保留 `main.py:42` 这样的行号。同一会话里的其他程序也会继承 `$EDITOR`，需要保存修改的命令请单独指定编辑器。可以用 `orca-preview -- 文件路径` 强制预览，也可以用 `orca-preview --editor 文件路径` 单次测试分流。

## 界面语言

Orca Preview 支持简体中文和英文，默认跟随 Mac 的首选语言。如需[单独设置应用语言](https://support.apple.com/zh-cn/guide/mac-help/mh26684/mac)，请前往「系统设置 → 通用 → 语言与地区 → 应用程序」，添加 Orca Preview，选择语言后重新打开应用。

## 权限与边界

- **Finder 空格预览可选。** 独立辅助程序在主应用沙箱之外运行，只给 Finder 注册按键过滤器。关闭它后，仍可从菜单栏打开文件。应用不修改默认打开方式。
- **系统决定 Quick Look 扩展的选择。** Markdown、SRT 和 JSON 继续走系统入口。若其他扩展接管预览，可通过 Orca 菜单栏直接打开。
- **只信任自己的 HTML 项目。** 默认关闭网页脚本和相邻文件读取。信任对所选目录内的网页生效，可随时撤销。远端 API 和 CDN 资源不受支持。

## 参与项目

欢迎提交能复现问题的小样例。请先阅读[贡献指南](CONTRIBUTING.md)和[安全问题报告方式](SECURITY.md)。

[MIT](LICENSE) © 2026 Orca Studio
