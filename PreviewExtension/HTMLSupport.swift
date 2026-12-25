import Foundation

enum HTMLSupport {
    /// Escape a string for safe inclusion in HTML text / attribute content.
    static func escape(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for ch in s {
            switch ch {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&#39;"
            default: out.append(ch)
            }
        }
        return out
    }

    /// Wrap rendered body HTML in a full document with theme-aware GitHub-like styling.
    static func page(bodyClass: String, body: String) -> String {
        """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>\(css)</style>
        </head>
        <body class="\(bodyClass)">
        \(body)
        </body>
        </html>
        """
    }

    /// Applied only to generated reader documents. Project HTML controls its own layout.
    static func readerPage(_ html: String) -> String {
        let styles = """
        <style>
        body.markdown {
          box-sizing: border-box; margin: auto; max-width: 920px;
          padding: 32px clamp(24px, 5vw, 54px) 72px; font-size: 16px; line-height: 1.65;
          overflow-wrap: anywhere;
        }
        .markdown h1, .markdown h2 { border: 0; padding: 0; line-height: 1.3; }
        .markdown h1 { margin: 0 0 0.85em; }
        .markdown h2 { margin: 1.6em 0 0.5em; }
        .markdown :is(h1,h2,h3,h4,h5,h6) { scroll-margin-top: 26px; }
        .markdown code { font-size: 0.88em; }
        .markdown pre { border: 0; border-radius: 16px; padding: 18px; white-space: pre-wrap; }
        .markdown table { font-size: 0.94em; }
        .markdown th { white-space: nowrap; }
        </style>
        """
        return html.replacingOccurrences(of: "</head>", with: styles + "</head>")
    }

    static let css = """
    :root {
      --fg: #1f2328; --bg: #ffffff; --muted: #656d76; --border: #d1d9e0;
      --code-bg: #f6f8fa; --link: #0969da; --accent: #0969da;
      --json-key: #0550ae; --json-string: #0a7d33; --json-number: #953800;
      --json-bool: #8250df; --json-null: #6e7781; --json-punct: #57606a;
    }
    @media (prefers-color-scheme: dark) {
      :root {
        --fg: #e6edf3; --bg: #0d1117; --muted: #8b949e; --border: #30363d;
        --code-bg: #161b22; --link: #4493f8; --accent: #4493f8;
        --json-key: #79c0ff; --json-string: #7ee787; --json-number: #ffa657;
        --json-bool: #d2a8ff; --json-null: #8b949e; --json-punct: #8b949e;
      }
    }
    html, body { margin: 0; padding: 0; background: var(--bg); color: var(--fg); }
    body {
      font: 14px/1.6 -apple-system, "SF Pro Text", Helvetica, Arial, sans-serif;
      padding: 24px 28px; -webkit-text-size-adjust: 100%;
    }
    /* SubRip */
    body.subtitles { padding: 8px 24px; }
    .subtitles article { display: grid; grid-template-columns: 3ch max-content minmax(0, 1fr);
      align-items: baseline; gap: 5px 20px; padding: 14px 0; }
    .subtitles article + article { border-top: 1px solid color-mix(in srgb, var(--border) 55%, transparent); }
    .subtitles span, .subtitles time { color: var(--muted); font: 12px/1.5 ui-monospace, Menlo, monospace; }
    .subtitles span { text-align: right; }
    .subtitles p { margin: 0; font-size: 16px; line-height: 1.55; white-space: pre-wrap; overflow-wrap: anywhere; }
    .subtitles p.raw { padding: 12px 0; }
    @media (max-width: 640px) {
      body.subtitles { padding: 4px 15px; }
      .subtitles article { grid-template-columns: auto minmax(0, 1fr); gap: 4px 12px; }
      .subtitles p { grid-column: 1 / -1; }
    }
    /* Markdown */
    .markdown h1, .markdown h2 { border-bottom: 1px solid var(--border); padding-bottom: .3em; }
    .markdown h1 { font-size: 1.9em; } .markdown h2 { font-size: 1.5em; }
    .markdown h3 { font-size: 1.25em; } .markdown h4 { font-size: 1em; }
    .markdown a { color: var(--link); text-decoration: none; }
    .markdown a:hover { text-decoration: underline; }
    .markdown code {
      background: var(--code-bg); padding: .2em .4em; border-radius: 6px;
      font: 12.5px/1.5 "SF Mono", ui-monospace, Menlo, monospace;
    }
    .markdown pre {
      background: var(--code-bg); padding: 14px 16px; border-radius: 8px;
      overflow-x: auto; border: 1px solid var(--border);
    }
    .markdown pre code { background: none; padding: 0; }
    .markdown blockquote {
      margin: 0; padding: 0 1em; color: var(--muted);
      border-left: .25em solid var(--border);
    }
    .markdown table { border-collapse: collapse; margin: 12px 0; display: block; overflow-x: auto; }
    .markdown th, .markdown td { border: 1px solid var(--border); padding: 6px 13px; }
    .markdown th { background: var(--code-bg); font-weight: 600; }
    .markdown img { max-width: 100%; }
    .markdown hr { border: none; border-top: 1px solid var(--border); margin: 24px 0; }
    /* JSON */
    .json pre {
      margin: 0; font: 13px/1.55 "SF Mono", ui-monospace, Menlo, monospace;
      white-space: pre; tab-size: 2;
    }
    .json .k { color: var(--json-key); }
    .json .s { color: var(--json-string); }
    .json .num { color: var(--json-number); }
    .json .b { color: var(--json-bool); }
    .json .n { color: var(--json-null); }
    .json .p { color: var(--json-punct); }
    .json .err {
      color: #cf222e; background: var(--code-bg); padding: 8px 12px;
      border-radius: 6px; display: block; margin-bottom: 12px;
    }
    """
}
