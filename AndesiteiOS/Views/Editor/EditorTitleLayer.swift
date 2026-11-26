import SwiftUI
import AndesiteCore

/// Sizes shared by the floating title and the blank header the editor
/// reserves under it.
enum EditorTitleMetrics {
    static let size: CGFloat = 28
    static let smallSize: CGFloat = 13
    static var smallScale: CGFloat { smallSize / size }
    static let font = Font.system(size: size, weight: .bold)
    static let lineHeight = ceil(UIFont.systemFont(ofSize: size, weight: .bold).lineHeight)
    /// Between the top bar and the title, then the title and the text.
    static let topPadding: CGFloat = 6
    static let bottomGap: CGFloat = 12
    static var headerHeight: CGFloat { topPadding + lineHeight + bottomGap }
    /// Kept free on each side of the collapsed label for the bar's buttons.
    static let sideReserve: CGFloat = 104
}

/// The note's title, apart from its text. At the top of the page it is
/// large, on the left, and scrolls with the text; as the text scrolls under
/// the top bar it shrinks into a small label centred in the bar, and the
/// note's folder path and extension fade in around it:
/// "Folder / Sub / Title.md". Everything follows the scroll position frame
/// by frame (nothing is toggled or animated on its own), and the title is
/// one element throughout, only moved and scaled, so it stays smooth.
///
/// In write mode the title is a field: tapping it (or the space it
/// scrolls over) edits it, and the file is renamed on Return or when focus
/// leaves, as on the Mac.
struct EditorTitleLayer: View {
    @Environment(VaultModel.self) private var model
    @Environment(EditorChrome.self) private var chrome
    @AppStorage("ios.readingMode") private var isReading = false
    let document: OpenDocument
    let width: CGFloat
    let safeTop: CGFloat

    @State private var draft = ""
    @FocusState private var isFocused: Bool
    @State private var titleWidth: CGFloat = 0
    @State private var prefixWidth: CGFloat = 0
    @State private var suffixWidth: CGFloat = 0

    private typealias M = EditorTitleMetrics

    var body: some View {
        // Where the title rests, and where it ends up in the bar.
        let expandedTop = safeTop + EditorChrome.barHeight + M.topPadding
        let collapsedTop = safeTop + (EditorChrome.barHeight - M.lineHeight * M.smallScale) / 2
        let travel = max(1, expandedTop - collapsedTop)
        let scroll = chrome.scroll
        let progress = min(1, max(0, scroll / travel))
        // 1:1 with the text until it reaches the bar (and down with a pull).
        let y = expandedTop - min(scroll, travel)
        let scale = 1 + (M.smallScale - 1) * progress

        // Widths at full size. The collapsed label must fit between the
        // bar's buttons; the path gives way first.
        let collapsedLimit = max(0, (width - 2 * M.sideReserve) / M.smallScale)
        let slot = max(60, min(width - 32, collapsedLimit - suffixWidth))
        let shownTitle = min(titleWidth, slot)
        let shownPrefix = min(prefixWidth, max(0, collapsedLimit - shownTitle - suffixWidth))
        let collapsedWidth = (shownPrefix + shownTitle + suffixWidth) * M.smallScale
        let collapsedX = (width - collapsedWidth) / 2 + shownPrefix * M.smallScale
        let x = 16 + (collapsedX - 16) * progress
        // The path and extension appear over the last part of the travel.
        let extras = Self.smoothstep(0.35, 1, progress)

        ZStack(alignment: .topLeading) {
            Color.clear

            if shownPrefix > 12 {
                Text(verbatim: prefix)
                    .font(M.font)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.head)
                    .frame(width: shownPrefix, height: M.lineHeight, alignment: .trailing)
                    .scaleEffect(scale, anchor: .topLeading)
                    .offset(x: x - shownPrefix * scale, y: y)
                    .opacity(extras)
                    .accessibilityHidden(true)
            }

            title
                .frame(width: slot, height: M.lineHeight, alignment: .leading)
                .scaleEffect(scale, anchor: .topLeading)
                .offset(x: x, y: y)

            Text(verbatim: suffix)
                .font(M.font)
                .foregroundStyle(.secondary)
                .fixedSize()
                .frame(height: M.lineHeight)
                .scaleEffect(scale, anchor: .topLeading)
                .offset(x: x + shownTitle * scale, y: y)
                .opacity(extras)
                .accessibilityHidden(true)

            // Once it's a label, tapping it goes back to the top.
            if progress > 0.6 {
                Color.clear
                    .contentShape(Rectangle())
                    .frame(width: collapsedWidth + 24, height: EditorChrome.barHeight)
                    .offset(x: (width - collapsedWidth - 24) / 2, y: safeTop)
                    .onTapGesture { chrome.scrollToTop?() }
                    .accessibilityLabel(Text(verbatim: prefix + displayedTitle + suffix))
                    .accessibilityHint("Scrolls to the top")
                    .accessibilityAddTraits(.isButton)
            }
        }
        .frame(width: width, alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(alignment: .topLeading) { measurements }
        .onAppear {
            draft = document.title
            focusIfRequested()
        }
        .onChange(of: document.title) { draft = document.title }
        .onChange(of: model.titleFocusRequest) { focusIfRequested() }
        .onChange(of: chrome.titleFocusRequest) { if !isReading { isFocused = true } }
        .onChange(of: isFocused) { _, focused in if !focused { commit() } }
        .onChange(of: isReading) { isFocused = false }
    }

    @ViewBuilder private var title: some View {
        if isReading {
            Text(verbatim: document.title)
                .font(M.font)
                .lineLimit(1)
                .truncationMode(.tail)
                .accessibilityAddTraits(.isHeader)
                .allowsHitTesting(false)
        } else {
            TextField("", text: $draft, prompt: Text(VaultModel.untitledName))
                .textFieldStyle(.plain)
                .font(M.font)
                .focused($isFocused)
                .submitLabel(.done)
                .onSubmit(commit)
                .accessibilityLabel("Title")
                // Drags that start on the title scroll the note: the field
                // only takes touches once it's being edited. A tap on it at
                // rest lands on the header underneath, which focuses it.
                .allowsHitTesting(isFocused)
        }
    }

    /// Natural widths at full size, measured off screen.
    private var measurements: some View {
        ZStack(alignment: .topLeading) {
            Text(verbatim: displayedTitle.isEmpty ? VaultModel.untitledName : displayedTitle)
                .font(M.font).fixedSize()
                .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { titleWidth = $0 }
            Text(verbatim: prefix)
                .font(M.font).fixedSize()
                .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { prefixWidth = $0 }
            Text(verbatim: suffix)
                .font(M.font).fixedSize()
                .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { suffixWidth = $0 }
        }
        .hidden()
        .accessibilityHidden(true)
    }

    private var displayedTitle: String { isReading ? document.title : draft }

    /// "Folder / Sub / ", or nothing for a note at the vault's root.
    private var prefix: String {
        let folders = document.path.split(separator: "/").dropLast()
        return folders.isEmpty ? "" : folders.joined(separator: " / ") + " / "
    }

    /// The file's extension, ".md" for a note.
    private var suffix: String {
        let name = document.path.split(separator: "/").last.map(String.init) ?? document.path
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return "" }
        return String(name[dot...])
    }

    private static func smoothstep(_ edge0: CGFloat, _ edge1: CGFloat, _ x: CGFloat) -> CGFloat {
        let t = min(1, max(0, (x - edge0) / (edge1 - edge0)))
        return t * t * (3 - 2 * t)
    }

    private func focusIfRequested() {
        guard model.titleFocusRequest == document.id, !isReading else { return }
        model.titleFocusRequest = nil
        isFocused = true
        // Select the placeholder name so typing replaces it.
        DispatchQueue.main.async { UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil) }
    }

    private func commit() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != document.title else { return }
        guard !trimmed.isEmpty else { draft = document.title; return }
        Task { await model.rename(document.id, to: trimmed) }
    }
}
