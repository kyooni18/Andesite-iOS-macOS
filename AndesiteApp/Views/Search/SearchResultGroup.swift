import SwiftUI
import AndesiteCore

/// One note's results: a header (chevron, name, match count) that
/// collapses, and a card of its matching lines. Clicking opens the note
/// (⌘-click: new tab).
struct SearchResultGroup: View {
    @Environment(VaultModel.self) private var model
    let result: TextSearchResult
    let query: String
    let isCollapsed: Bool
    let toggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            header
            if !isCollapsed, !result.lines.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(result.lines.enumerated()), id: \.offset) { index, line in
                        if index > 0 { Divider() }
                        SearchResultLine(line: line, open: open)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.05)))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.primary.opacity(0.08)))
                .clipShape(RoundedRectangle(cornerRadius: 7))
            }
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                .frame(width: 12)
            Text(result.displayName)
                .font(.system(size: 13, weight: isOpen ? .semibold : .regular))
                .lineLimit(1)
            Spacer(minLength: 4)
            Text("\(result.matchCount)")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 4)
        .frame(height: 24)
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
        .help(result.path)
    }

    private var isOpen: Bool { model.openDocument?.id == result.entryID }

    private func open() {
        model.open(result.entryID, inNewTab: NSEvent.modifierFlags.contains(.command))
    }
}

/// A matching line with its matches highlighted.
private struct SearchResultLine: View {
    let line: TextSearchLine
    let open: () -> Void
    @State private var isHovering = false

    var body: some View {
        Text(highlighted)
            .font(.system(size: 12.5))
            .lineLimit(3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(isHovering ? 0.05 : 0))
            .contentShape(Rectangle())
            .onHover { isHovering = $0 }
            .onTapGesture(perform: open)
            .help("Line \(line.number)")
    }

    private var highlighted: AttributedString {
        var text = AttributedString(line.text)
        let utf16 = line.text.utf16
        for match in line.matches {
            let lower = String.Index(utf16Offset: match.lowerBound, in: line.text)
            let upper = String.Index(utf16Offset: match.upperBound, in: line.text)
            guard let start = AttributedString.Index(lower, within: text),
                  let end = AttributedString.Index(upper, within: text),
                  match.upperBound <= utf16.count else { continue }
            text[start..<end].backgroundColor = .yellow.opacity(0.35)
            text[start..<end].foregroundColor = .primary
        }
        return text
    }
}
