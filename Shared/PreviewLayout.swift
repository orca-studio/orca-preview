import AppKit
import AVFoundation

/// Sizes are in screen points. Never share the last window frame between formats.
enum PreviewLayout: Equatable {
    case unavailable, article, slides, web, audio, markdown, subtitles, data, folder, code
    case video(aspect: CGFloat)

    static func resolve(_ url: URL) async -> Self {
        switch PreviewKind.detect(url) {
        case .html:
            // Read a bounded prefix off the main thread, without evaluating the page.
            guard let file = try? FileHandle(forReadingFrom: url) else { return .web }
            defer { try? file.close() }
            guard let data = try? file.read(upToCount: 512 * 1024) else { return .web }
            return classifyHTML(String(decoding: data, as: UTF8.self),
                                name: url.deletingPathExtension().lastPathComponent)
        case .movie:
            let fallback = Self.video(aspect: 16.0 / 9)
            let asset = AVURLAsset(url: url)
            guard let track = try? await asset.loadTracks(withMediaType: .video).first,
                  let (size, transform) = try? await track.load(.naturalSize, .preferredTransform)
            else { return fallback }
            // Cameras often encode portrait footage in a rotated landscape track.
            let bounds = CGRect(origin: .zero, size: size).applying(transform)
            let ratio = bounds.width / bounds.height
            return ratio.isFinite && ratio > 0 ? .video(aspect: ratio) : fallback
        case .audio: return .audio
        case .code: return .code
        case .folder: return .folder
        case .document, nil:
            switch url.pathExtension.lowercased() {
            case "srt", "lrc", "ass": return .subtitles
            case "json": return .data
            default: return .markdown
            }
        }
    }

    static func classifyHTML(_ html: String, name: String) -> Self {
        let markup = html.lowercased()
            .replacingOccurrences(of: #"(?s)<!--.*?-->|<(script|style|svg)\b[^>]*>.*?</\1\s*>"#,
                                  with: " ", options: .regularExpression)
        func contains(_ pattern: String) -> Bool {
            markup.range(of: pattern, options: .regularExpression) != nil
        }
        let slideMarker = #"<[^>]+\b(?:class|id)\s*=\s*["'][^"']*\b(?:slides?|deck|reveal|presentation|swiper-slide)\b|<[^>]+\bdata-slide\b"#
        if contains(slideMarker) ||
            name.lowercased().range(of: #"(?:^|[-_ .])(slides?|pptx?|deck|keynote|presentation)(?:$|[-_ .])|幻灯片|演示稿"#,
                                    options: .regularExpression) != nil {
            return .slides
        }
        if contains(#"<article\b|<meta\b[^>]*\bog:type\b[^>]*\barticle\b"#) { return .article }
        let text = markup.replacingOccurrences(of: #"<[^>]*>"#, with: " ", options: .regularExpression)
        let paragraphs = markup.components(separatedBy: "</p>").count - 1
        let length = text.unicodeScalars.lazy.filter { !$0.properties.isWhitespace }.prefix(1200).count
        if paragraphs >= 8 || (paragraphs >= 3 && length >= 400)
            || (length >= 1200 && contains(#"<(?:main|h1|h2|p)\b"#)) {
            return .article
        }
        return .web
    }

    var preferenceKey: String {
        let group: String
        switch self {
        case .unavailable: group = "unavailable"
        case .article: group = "article"
        case .slides: group = "slides"
        case .web: group = "web"
        case .audio: group = "audio"
        case .code: group = "code"
        case .folder: group = "folder"
        case .markdown: group = "markdown"
        case .subtitles: group = "subtitles"
        case .data: group = "data"
        case .video(let aspect):
            group = aspect == 1 ? "square" : (aspect > 1 ? "landscape" : "portrait")
        }
        return "preview.size." + group
    }

    func remember(_ size: CGSize, defaults: UserDefaults = .standard) {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { return }
        defaults.set([Double(size.width), Double(size.height)], forKey: preferenceKey)
    }

    func rememberedSize(defaults: UserDefaults = .standard) -> CGSize? {
        guard let values = defaults.array(forKey: preferenceKey) as? [Double], values.count == 2,
              values.allSatisfy({ $0.isFinite && $0 > 0 }) else { return nil }
        return CGSize(width: values[0], height: values[1])
    }

    var minimum: CGSize {
        switch self {
        case .unavailable: return CGSize(width: 360, height: 160)
        case .audio: return CGSize(width: 360, height: 160)
        case .code: return CGSize(width: 400, height: 180)
        case .folder: return CGSize(width: 500, height: 420)
        case .video: return CGSize(width: 240, height: 135)
        default: return CGSize(width: 360, height: 260)
        }
    }

    /// Use the visible screen minus the title bar. Fit even a saved size to a smaller display.
    func size(on screen: CGSize, chrome: CGFloat = 0, saved: CGSize? = nil) -> CGSize {
        let limit = CGSize(width: max(1, screen.width - 32), height: max(1, screen.height - chrome - 32))
        let tall = max(1, (screen.height * 0.85).rounded() - chrome)
        let ideal: CGSize
        switch self {
        case .article, .markdown: ideal = CGSize(width: 840, height: tall)
        case .subtitles: ideal = CGSize(width: 780, height: tall)
        case .audio: ideal = CGSize(width: 740, height: 280)
        case .code: ideal = CGSize(width: 520, height: 210)
        case .folder: ideal = CGSize(width: 680, height: 420)
        case .data: ideal = CGSize(width: 900, height: 640)
        case .unavailable: ideal = CGSize(width: 440, height: 180)
        case .web, .slides, .video:
            let aspect: CGFloat
            switch self {
            case .web: aspect = 16.0 / 10
            case .video(let ratio): aspect = ratio
            default: aspect = 16.0 / 9
            }
            if saved == nil || isVideo {
                // Remember a video's long edge, then fit the new file's own aspect ratio.
                let width = saved.map { aspect < 1 ? $0.height * aspect : $0.width }
                    ?? min(self == .web ? 1120 : 1280, tall * aspect)
                let fitted = min(limit.width, limit.height * aspect, max(width, minimum.width, minimum.height * aspect))
                return CGSize(width: fitted.rounded(), height: (fitted / aspect).rounded())
            }
            ideal = CGSize(width: 1120, height: 700)
        }
        let preferred = saved ?? ideal
        return CGSize(width: min(limit.width, max(minimum.width, preferred.width)),
                      height: min(limit.height, max(minimum.height, preferred.height)))
    }

    private var isVideo: Bool {
        if case .video = self { return true }
        return false
    }
}
