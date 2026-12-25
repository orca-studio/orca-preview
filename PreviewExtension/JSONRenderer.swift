import Foundation

/// Pretty-prints and syntax-highlights JSON into an HTML document.
/// Uses a single-pass tokenizer so original key order is preserved.
enum JSONRenderer {
    static func html(from raw: String) -> String {
        var banner = ""
        // Validate for a friendly banner, but always render the tokenized view.
        if let data = raw.data(using: .utf8) {
            do {
                _ = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
            } catch {
                let message = String(localized: "Invalid JSON. \(error.localizedDescription)")
                banner = "<span class=\"err\">⚠︎ \(HTMLSupport.escape(message))</span>"
            }
        }
        let body = "\(banner)<pre>\(highlight(raw))</pre>"
        return HTMLSupport.page(bodyClass: "json", body: body)
    }

    private static func highlight(_ raw: String) -> String {
        let chars = Array(raw)
        var out = ""
        var i = 0
        var indent = 0

        func pad() -> String { String(repeating: "  ", count: indent) }
        func nextNonSpace(from j: Int) -> Character? {
            var k = j
            while k < chars.count, chars[k].isWhitespace { k += 1 }
            return k < chars.count ? chars[k] : nil
        }
        func span(_ cls: String, _ text: String) -> String {
            "<span class=\"\(cls)\">\(HTMLSupport.escape(text))</span>"
        }

        while i < chars.count {
            let c = chars[i]
            if c.isWhitespace { i += 1; continue }

            switch c {
            case "{", "[":
                let close: Character = (c == "{") ? "}" : "]"
                if nextNonSpace(from: i + 1) == close {
                    out += span("p", "\(c)\(close)")
                    // consume through the matching close bracket
                    var k = i + 1
                    while k < chars.count, chars[k] != close { k += 1 }
                    i = k + 1
                } else {
                    out += span("p", String(c)) + "\n"
                    indent += 1
                    out += pad()
                    i += 1
                }

            case "}", "]":
                indent = max(0, indent - 1)
                out += "\n" + pad() + span("p", String(c))
                i += 1

            case ",":
                out += span("p", ",") + "\n" + pad()
                i += 1

            case ":":
                out += span("p", ":") + " "
                i += 1

            case "\"":
                var s = "\""
                var j = i + 1
                while j < chars.count {
                    let ch = chars[j]
                    if ch == "\\", j + 1 < chars.count {
                        s.append(ch); s.append(chars[j + 1]); j += 2; continue
                    }
                    s.append(ch); j += 1
                    if ch == "\"" { break }
                }
                let cls = (nextNonSpace(from: j) == ":") ? "k" : "s"
                out += span(cls, s)
                i = j

            default:
                var tok = ""
                var j = i
                let stop: Set<Character> = [",", ":", "{", "}", "[", "]", "\"", " ", "\n", "\t", "\r"]
                while j < chars.count, !stop.contains(chars[j]) {
                    tok.append(chars[j]); j += 1
                }
                let cls: String
                switch tok {
                case "true", "false": cls = "b"
                case "null": cls = "n"
                default: cls = "num"
                }
                out += span(cls, tok)
                i = j
            }
        }
        return out
    }
}
