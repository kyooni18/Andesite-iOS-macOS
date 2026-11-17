import Foundation

/// Rewrites LaTeX into what SwiftMath can typeset, so a formula that is
/// valid TeX does not fall back to showing its source.
///
/// - Newlines are whitespace, as in TeX; only `\\` starts a new row, and a
///   top-level `\\` wraps the formula in `aligned` (SwiftMath only breaks
///   lines inside an environment).
/// - `align`/`gather`/`split` become `aligned`.
/// - `\boldsymbol` and `\bm` become `\mathbf`.
/// - `\boxed{…}` and `\fbox{…}` (unsupported) keep their content.
enum LatexNormalizer {
    /// Commands SwiftMath rejects or draws without their effect (box, colour,
    /// strike-through…); formulas using them go to KaTeX.
    private static let katexOnly = ["\\boxed", "\\fbox", "\\color", "\\textcolor", "\\colorbox",
                                   "\\cancel", "\\bcancel", "\\xcancel", "\\boldsymbol", "\\bm"]

    static func needsFullLaTeX(_ latex: String) -> Bool {
        katexOnly.contains { latex.contains($0) }
    }

    static func normalize(_ latex: String) -> String {
        var s = latex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return "" }
        for name in ["align*", "align", "gather*", "gather", "split"] {
            s = s.replacingOccurrences(of: "\\begin{\(name)}", with: "\\begin{aligned}")
                .replacingOccurrences(of: "\\end{\(name)}", with: "\\end{aligned}")
        }
        s = s.replacingOccurrences(of: "\\boldsymbol", with: "\\mathbf")
            .replacingOccurrences(of: "\\bm(?![A-Za-z])", with: "\\\\mathbf", options: .regularExpression)
        for box in ["\\boxed", "\\fbox"] { s = unwrap(box, in: s) }
        s = strippingOuterGroup(s)

        let flat = { (t: String) in
            t.replacingOccurrences(of: "\r\n", with: " ").replacingOccurrences(of: "\n", with: " ")
        }
        if s.contains("\\begin{") { return flat(s) }
        let rows = splitRows(s).map { flat($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard rows.count > 1 else { return flat(s) }
        let body = rows.map { $0.contains("&") ? $0 : "&" + $0 }.joined(separator: " \\\\ ")
        return "\\begin{aligned}" + body + "\\end{aligned}"
    }

    /// `{ … }` around the whole formula adds nothing, and a lone group typesets
    /// to nothing on iOS; drop it.
    private static func strippingOuterGroup(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        while t.hasPrefix("{"), t.hasSuffix("}") {
            var depth = 0
            var closesAtEnd = true
            let chars = Array(t)
            var i = 0
            while i < chars.count {
                if chars[i] == "\\" { i += 2; continue }
                if chars[i] == "{" { depth += 1 } else if chars[i] == "}" {
                    depth -= 1
                    if depth == 0 && i != chars.count - 1 { closesAtEnd = false; break }
                }
                i += 1
            }
            guard closesAtEnd else { break }
            t = String(t.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return t
    }

    /// Splits on `\\` outside braces.
    private static func splitRows(_ s: String) -> [String] {
        var rows: [String] = []
        var current = ""
        var depth = 0
        let chars = Array(s)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "\\", i + 1 < chars.count {
                if chars[i + 1] == "\\", depth == 0 {
                    rows.append(current); current = ""; i += 2; continue
                }
                current.append(c); current.append(chars[i + 1]); i += 2; continue
            }
            if c == "{" { depth += 1 } else if c == "}" { depth = max(0, depth - 1) }
            current.append(c)
            i += 1
        }
        rows.append(current)
        return rows
    }

    /// `\cmd{content}` → `{content}` (kept braced so it stays one group).
    private static func unwrap(_ command: String, in s: String) -> String {
        var result = s
        while let range = result.range(of: command + "{") {
            var depth = 1
            var index = range.upperBound
            while index < result.endIndex, depth > 0 {
                if result[index] == "{" { depth += 1 } else if result[index] == "}" { depth -= 1 }
                index = result.index(after: index)
            }
            guard depth == 0 else { break }
            let inner = result[range.upperBound..<result.index(before: index)]
            result.replaceSubrange(range.lowerBound..<index, with: "{" + inner + "}")
        }
        return result
    }
}
