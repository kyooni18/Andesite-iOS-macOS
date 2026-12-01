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
    /// How far the note scrolls while the title travels from its resting
    /// place into the bar (the same at any safe-area inset).
    static var collapseTravel: CGFloat {
        max(1, EditorChrome.barHeight + topPadding - (EditorChrome.barHeight - lineHeight * smallScale) / 2)
    }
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
    let safeTop: CGFloat

    @State private var width: CGFloat = 0
    @State private var draft = ""
    @FocusState private var isFocused: Bool
    @State private var titleWidth: CGFloat = 0
    private typealias M = EditorTitleMetrics

    var body: some View {
        // Widths at full size. The collapsed label must fit between the
        // bar's buttons.
        let collapsedLimit = max(0, (width - 2 * M.sideReserve) / M.smallScale)
        let slot = max(60, min(max(60, width - 32), collapsedLimit))
        let collapsedWidth = min(titleWidth, slot) * M.smallScale

        ZStack(alignment: .topLeading) {
            Color.clear

            // Only this reads the scroll position, so a scroll frame moves
            // and scales the title without rebuilding the field in it.
            CollapsingTitle(width: width, slot: slot, collapsedWidth: collapsedWidth, safeTop: safeTop) {
                title
            } label: {
                // Once it's a label, tapping it goes back to the top.
                Color.clear
                    .contentShape(Rectangle())
                    .frame(width: collapsedWidth + 24, height: EditorChrome.barHeight)
                    .offset(x: (width - collapsedWidth - 24) / 2, y: safeTop)
                    .onTapGesture { chrome.scrollToTop?() }
                    .accessibilityLabel(Text(verbatim: displayedTitle))
                    .accessibilityHint("Scrolls to the top")
                    .accessibilityAddTraits(.isButton)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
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
        }
        .hidden()
        .accessibilityHidden(true)
    }

    private var displayedTitle: String { isReading ? document.title : draft }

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

/// The title's position and size for the scroll position. It leaves its
/// resting place moving with the text, then slows and settles into the bar
/// rather than stopping dead; the shrink and the slide to the centre ease
/// in and out over the same stretch.
private struct CollapsingTitle<Title: View, Label: View>: View {
    @Environment(EditorChrome.self) private var chrome
    let width: CGFloat
    let slot: CGFloat
    let collapsedWidth: CGFloat
    let safeTop: CGFloat
    @ViewBuilder let title: Title
    @ViewBuilder let label: Label
    private typealias M = EditorTitleMetrics

    var body: some View {
        let expandedTop = safeTop + EditorChrome.barHeight + M.topPadding
        let travel = M.collapseTravel
        let scroll = chrome.scroll
        let p = min(1, max(0, scroll / travel))
        // Starts at the text's speed (slope 1) and lands with none; a pull
        // down still moves it 1:1.
        let rise = scroll < 0 ? scroll : travel * (p + p * p - p * p * p)
        let ease = p * p * (3 - 2 * p)
        let scale = 1 + (M.smallScale - 1) * ease
        let collapsedX = (width - collapsedWidth) / 2
        let x = 16 + (collapsedX - 16) * ease

        title
            .frame(width: slot, height: M.lineHeight, alignment: .leading)
            .scaleEffect(scale, anchor: .topLeading)
            .offset(x: x, y: expandedTop - rise)
        if p > 0.6 { label }
    }
}
