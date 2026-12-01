import SwiftUI
import AndesiteCore

/// State shared by the main column's floating bars, the note's title and
/// the editor under them. `scroll` changes on every frame of scrolling, so
/// only the title layer reads it; everything else reads the other fields.
@MainActor @Observable
final class EditorChrome {
    /// Height of each bar's button row, past the safe area.
    static let barHeight: CGFloat = 44

    /// How far the note is scrolled below its resting top (negative while
    /// pulled down), held at the point where the title has fully collapsed.
    /// Drives the title's collapse.
    private(set) var scroll: CGFloat = 0
    /// The in-note find panel.
    var showsFind = false
    /// Bumped to put the caret in the title.
    var titleFocusRequest = 0
    /// A software keyboard (or its accessory bar) covers the bottom of the
    /// screen: the bottom bar steps aside.
    private(set) var isKeyboardVisible = false

    /// Set by the open note; scrolls it back to the top.
    @ObservationIgnored var scrollToTop: (() -> Void)?

    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIResponder.keyboardWillChangeFrameNotification,
                                            object: nil, queue: .main) { [weak self] note in
            let frame = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue ?? .zero
            MainActor.assumeIsolated {
                let windowMaxY = Self.windowBounds.maxY
                let visible = frame.height > 0 && frame.minY < windowMaxY - 1
                self?.setKeyboard(visible)
            }
        })
        observers.append(center.addObserver(forName: UIResponder.keyboardWillHideNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.setKeyboard(false) }
        })
    }

    /// Takes the live scroll position. Past the collapse nothing that reads
    /// `scroll` changes, so it stops updating there: scrolling through a
    /// note no longer re-renders the title on every frame.
    func setScroll(_ value: CGFloat) {
        let held = min(value, EditorTitleMetrics.collapseTravel + 1)
        if held != scroll { scroll = held }
    }

    private static var windowBounds: CGRect {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        return (windows.first(where: \.isKeyWindow) ?? windows.first)?.bounds ?? .zero
    }
    private func setKeyboard(_ visible: Bool) {
        guard visible != isKeyboardVisible else { return }
        withAnimation(.snappy(duration: 0.22)) { isKeyboardVisible = visible }
    }
}

/// Top left the sidebar; top right a new note, then the note's menu. No bar
/// background: the progressive blur under it and a soft halo keep the
/// buttons legible over the text.
struct EditorTopBar: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    let isSidebarPersistent: Bool

    var body: some View {
        HStack(spacing: 0) {
            let hides = state.showsSidebar && isSidebarPersistent
            BarButton(systemImage: "sidebar.leading", label: hides ? "Hide Sidebar" : "Show Sidebar") {
                withAnimation(WorkspaceView.panel) { state.showsSidebar = !hides }
            }
            Spacer(minLength: 0)
            if !state.showsTabOverview {
                BarButton(systemImage: "square.and.pencil", label: "New Note") {
                    Task {
                        await model.createUntitledDocument(in: model.currentFolder)
                        state.showEditor()
                    }
                }
                .disabled(model.vaultURL == nil)
                if model.openDocument != nil && model.activeTab?.graph == nil {
                    NoteMenu()
                }
            }
        }
        .padding(.horizontal, 6)
        .frame(height: EditorChrome.barHeight)
        .modifier(ChromeHalo())
    }
}

/// Bottom, left to right: back and forward (each only while it can go
/// somewhere), the tabs, a new tab, find in note, the inspector, grouped
/// and centred, so the row grows and shrinks as navigation comes and goes.
/// Under it, in the space above the home indicator, the note's counts.
struct EditorBottomBar: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    @Environment(EditorChrome.self) private var chrome
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The screen's bottom inset; the counts sit inside it when it's tall enough.
    let bottomInset: CGFloat

    static let statsHeight: CGFloat = 14
    /// How far the counts reach down into the bottom safe area, clear of the home indicator.
    static func statsOverlap(bottomInset: CGFloat) -> CGFloat {
        max(0, min(statsHeight + 2, bottomInset - 16))
    }

    var body: some View {
        let overview = state.showsTabOverview
        let showsStats = !overview && model.openDocument != nil && model.activeTab?.graph == nil
        let canGoBack = model.canGoBack && !overview
        let canGoForward = model.canGoForward && !overview
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                if canGoBack {
                    BarButton(systemImage: "chevron.backward", label: "Back") { model.goBack() }
                        .keyboardShortcut("[")
                        .transition(.opacity.combined(with: .scale(scale: 0.6)))
                }
                if canGoForward {
                    BarButton(systemImage: "chevron.forward", label: "Forward") { model.goForward() }
                        .keyboardShortcut("]")
                        .transition(.opacity.combined(with: .scale(scale: 0.6)))
                }
                TabCountButton()
                BarButton(systemImage: "plus", label: "New Tab") { state.newTab() }
                    .disabled(model.vaultURL == nil)
                if !overview {
                    BarButton(systemImage: "magnifyingglass", label: "Find in Note") {
                        chrome.showsFind.toggle()
                    }
                    .keyboardShortcut("f")
                    .accessibilityAddTraits(chrome.showsFind ? .isSelected : [])
                    .disabled(model.openDocument == nil || model.activeTab?.graph != nil)
                    BarButton(systemImage: "loupe", label: state.showsInspector ? "Hide Inspector" : "Show Inspector") {
                        state.showsInspector.toggle()
                    }
                    .disabled(sizeClass == .compact && model.openDocument == nil)
                }
            }
            .padding(.horizontal, 6)
            .frame(height: EditorChrome.barHeight)
            .frame(maxWidth: .infinity)
            if showsStats {
                // Not read while typing (the bar is hidden then), so counting
                // never runs per keystroke.
                NoteStats(text: chrome.isKeyboardVisible ? nil : model.openDocument?.text)
                    .frame(height: Self.statsHeight)
                    .transition(.opacity)
            }
        }
        .padding(.bottom, showsStats ? -Self.statsOverlap(bottomInset: bottomInset) : 0)
        .modifier(ChromeHalo())
        .animation(reduceMotion ? nil : .snappy(duration: 0.28), value: [canGoBack, canGoForward, overview])
    }
}

/// "1,204 words · 6,880 characters" for the open note.
struct NoteStats: View {
    let text: String?

    var body: some View {
        Group {
            if let text {
                let counts = Self.counts(text)
                Text("\(counts.words) words · \(counts.characters) characters")
            } else {
                Text(verbatim: " ")
            }
        }
        .font(.caption2.monospacedDigit())
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    /// Words are runs of non-whitespace; characters are what the reader sees
    /// (grapheme clusters), spaces and line breaks excluded. One pass.
    nonisolated static func counts(_ text: String) -> (words: Int, characters: Int) {
        var words = 0, characters = 0, inWord = false
        for character in text {
            if character.isWhitespace {
                inWord = false
            } else {
                characters += 1
                if !inWord { words += 1; inWord = true }
            }
        }
        return (words, characters)
    }
}

/// A soft glow in the page's colour behind the glyphs: over blurred text it
/// separates them from what's underneath, in light and dark alike. One
/// composited layer for the whole row.
private struct ChromeHalo: ViewModifier {
    func body(content: Content) -> some View {
        content
            .compositingGroup()
            .shadow(color: Color(uiColor: .systemBackground).opacity(0.9), radius: 6)
            .shadow(color: .black.opacity(0.08), radius: 1, y: 0.5)
    }
}

/// The number of tabs in a rounded square (as in Safari and Obsidian):
/// switches between the open tab and all tabs as cards.
struct TabCountButton: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model

    var body: some View {
        Button {
            state.showsTabOverview.toggle()
            if state.showsTabOverview { state.showsSidebar = state.isSidebarPersistent && state.showsSidebar }
        } label: {
            Group {
                if state.showsTabOverview {
                    Text("Done").font(.body.weight(.semibold)).padding(.horizontal, 8)
                } else {
                    Text("\(model.tabs.count)")
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .frame(minWidth: 22, minHeight: 22)
                        .padding(.horizontal, model.tabs.count > 9 ? 3 : 0)
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.primary, lineWidth: 1.6))
                }
            }
            .frame(minWidth: 44, minHeight: EditorChrome.barHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel(state.showsTabOverview ? "Done" : "Show All Tabs, \(model.tabs.count)")
    }
}

/// The open note's actions, read/write mode first.
struct NoteMenu: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    @Environment(EditorChrome.self) private var chrome
    @AppStorage("ios.readingMode") private var isReading = false

    var body: some View {
        Menu {
            if let document = model.openDocument {
                Button {
                    // Only the mode changes; the page switches at once.
                    chrome.showsFind = false
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    isReading.toggle()
                } label: {
                    Label(isReading ? "Write Mode" : "Read Mode", systemImage: isReading ? "square.and.pencil" : "book")
                }
                Section(document.title) {
                    let isBookmarked = model.bookmarks.bookmark(forFile: document.path) != nil
                    Button { model.bookmarks.toggleFile(document.path) } label: {
                        Label(isBookmarked ? "Remove Bookmark" : "Bookmark", systemImage: isBookmarked ? "bookmark.slash" : "bookmark")
                    }
                    Button { model.renamingPath = document.path } label: { Label("Rename", systemImage: "pencil") }
                    Button { state.movingPath = document.path } label: { Label("Move…", systemImage: "folder") }
                    if let url = model.fileURL(document.path) {
                        ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
                    }
                    Button { state.showLocalGraph(document.id) } label: {
                        Label("Local Graph", systemImage: "point.3.connected.trianglepath.dotted")
                    }
                    Button(role: .destructive) { model.deletionRequest = document.path } label: { Label("Delete", systemImage: "trash") }
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 17, weight: .medium))
                .frame(width: 44, height: EditorChrome.barHeight)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel("Note Actions")
        .accessibilityValue(isReading ? Text("Read Mode") : Text("Write Mode"))
    }
}

/// A plain icon button sized for a finger, for the bars.
struct BarButton: View {
    let systemImage: String
    let label: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .contentTransition(.symbolEffect(.replace))
                .font(.system(size: 17))
                .frame(width: 44, height: EditorChrome.barHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel(label)
    }
}
