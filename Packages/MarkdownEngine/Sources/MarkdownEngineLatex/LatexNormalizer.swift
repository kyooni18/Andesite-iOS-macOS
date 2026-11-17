import Foundation

/// SwiftMath only breaks lines inside an environment, so multi-line source
/// (newlines or a bare `\\`) is wrapped in `aligned`, left-aligned per row.
enum LatexNormalizer {
    static func normalize(_ latex: String) -> String {
        let trimmed = latex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if trimmed.contains("\\begin{") {
            // Already structured: stray newlines are just whitespace.
            return trimmed.replacingOccurrences(of: "\r\n", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
        }
        let unified = trimmed.replacingOccurrences(of: "\r\n", with: "\n")
        guard unified.contains("\n") || unified.contains("\\\\") else { return trimmed }
        // `\\` and newlines both end a row; a `\\` followed by a newline is one break.
        let marked = unified.replacingOccurrences(of: "\\\\", with: "\n")
        let rows = marked.split(separator: "\n", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard rows.count > 1 else { return rows.first ?? trimmed }
        let body = rows.map { $0.contains("&") ? $0 : "&" + $0 }.joined(separator: " \\\\ ")
        return "\\begin{aligned}" + body + "\\end{aligned}"
    }
}
