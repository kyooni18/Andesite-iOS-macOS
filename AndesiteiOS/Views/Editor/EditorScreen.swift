import SwiftUI
import AndesiteCore
import AndesiteMarkdownUI

/// The active tab's note, edge to edge: the text scrolls under the main
/// column's floating bars (see `EditorChrome`), with room kept at the top
/// for the title, which floats above it (`EditorTitleLayer`). A conflict
/// or missing-file notice scrolls with the text, under the title. An
/// empty tab shows a start page.
struct EditorScreen: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    @Environment(InspectorModel.self) private var inspector
    @Environment(EditorChrome.self) private var chrome
    @AppStorage("ios.readingMode") private var isReading = false
    @State private var navigator = MarkdownEditorNavigator()
    @State private var replacesText = false
    @State private var findQuery = ""
    @State private var replacement = ""
    @State private var safeArea = EdgeInsets()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var usesTopTabBar = false

    var body: some View {
        Group {
            if let document = model.openDocument {
                if usesTopTabBar {
                    VStack(spacing: 0) {
                        iPadPathBar(document: document)
                        ZStack {
                            MarkdownEditor(header: iPadHeader(document),
                                           text: text, isEditable: !isReading, allowsReadOnlyTaskCheckboxToggling: true,
                                           navigator: navigator,
                                           openWikiLink: openWikiLink,
                                           previewWikiLink: { [path = document.path] in model.wikiLinkPreview($0, from: path) }, openTag: { state.tagSheet = $0 },
                                           reveal: model.revealRequest?.documentID == document.id ? model.revealRequest : nil,
                                           didReveal: { model.revealRequest = nil },
                                           onTopLineChange: { inspector.visibleLine = $0 },
                                           initialScrollOffset: model.scrollOffsets[model.scrollKey(document: document)],
                                           onScrollOffsetChange: { [key = model.scrollKey(document: document)] in model.scrollOffsets[key] = $0 },
                                           embeds: model.embedResolver(from: document.path))
                                .id(model.scrollKey(document: document))
                                .ignoresSafeArea(edges: .bottom)
                                .onGeometryChange(for: EdgeInsets.self, of: { $0.safeAreaInsets }) { safeArea = $0 }
                        }
                        .overlay(alignment: .topTrailing) {
                            if chrome.showsFind {
                                NoteFindPanel(navigator: navigator, query: $findQuery, replacement: $replacement,
                                              replacesText: $replacesText, isReading: isReading,
                                              noteText: document.text, reservesBottomSpace: false,
                                              close: { chrome.showsFind = false })
                                    .transition(.move(edge: .top).combined(with: .opacity))
                            }
                        }
                        .animation(reduceMotion ? nil : .snappy(duration: 0.24), value: chrome.showsFind)
                        .background(Color(uiColor: .systemBackground))
                        .onAppear { attachChrome(document) }
                        .onChange(of: chromeInsets, initial: true) { _, insets in
                            navigator.setChromeInsets(top: insets.top, bottom: insets.bottom)
                        }
                    }
                } else {
                    ZStack {
                        MarkdownEditor(header: header(document),
                                       text: text, isEditable: !isReading, allowsReadOnlyTaskCheckboxToggling: true,
                                       navigator: navigator,
                                       openWikiLink: openWikiLink,
                                       previewWikiLink: { [path = document.path] in model.wikiLinkPreview($0, from: path) }, openTag: { state.tagSheet = $0 },
                                       reveal: model.revealRequest?.documentID == document.id ? model.revealRequest : nil,
                                       didReveal: { model.revealRequest = nil },
                                       onTopLineChange: { inspector.visibleLine = $0 },
                                       initialScrollOffset: model.scrollOffsets[model.scrollKey(document: document)],
                                       onScrollOffsetChange: { [key = model.scrollKey(document: document)] in model.scrollOffsets[key] = $0 },
                                       embeds: model.embedResolver(from: document.path))
                            // A fresh editor per note: undo history never crosses notes.
                            .id(model.scrollKey(document: document))
                            // Under the bars, and under the keyboard's toolbar while
                            // typing (so its blur has text to blur); the insets below
                            // keep the text clear of both.
                            .ignoresSafeArea(edges: .vertical)
                            .onGeometryChange(for: EdgeInsets.self, of: { $0.safeAreaInsets }) { safeArea = $0 }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if chrome.showsFind {
                            NoteFindPanel(navigator: navigator, query: $findQuery, replacement: $replacement,
                                          replacesText: $replacesText, isReading: isReading,
                                          noteText: document.text, close: { chrome.showsFind = false })
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    .animation(reduceMotion ? nil : .snappy(duration: 0.24), value: chrome.showsFind)
                    .background(Color(uiColor: .systemBackground))
                    .onAppear { attachChrome(document) }
                    .onChange(of: chromeInsets, initial: true) { _, insets in
                        navigator.setChromeInsets(top: insets.top, bottom: insets.bottom)
                    }
                }
            } else {
                StartPage()
            }
        }
        .background(InspectorUpdater())
        .onChange(of: model.openDocument?.id) {
            chrome.showsFind = false
            if let document = model.openDocument { attachChrome(document) }
        }
        .onChange(of: isReading) { chrome.showsFind = false }
    }

    /// What covers the text: the safe area, which includes the bars' rows,
    /// and while typing the keyboard with its toolbar (the bottom bar steps
    /// aside then).
    private var chromeInsets: EdgeInsets {
        EdgeInsets(top: usesTopTabBar ? 0 : safeArea.top, leading: 0, bottom: safeArea.bottom, trailing: 0)
    }
    /// Hands the scroll position to the floating title as it changes, frame
    /// by frame, starting from where this note was left.
    private func attachChrome(_ document: OpenDocument) {
        let stored = model.scrollOffsets[model.scrollKey(document: document)]
        chrome.setScroll(stored.map { $0 + safeArea.top } ?? 0)
        navigator.onLiveScroll = { [weak chrome] in chrome?.setScroll($0) }
        chrome.scrollToTop = { [weak navigator] in navigator?.scrollToTop() }
    }

    private var text: Binding<String> {
        Binding(get: { model.openDocument?.text ?? "" }, set: { model.edit($0) })
    }

    private func openWikiLink(_ target: String) {
        Task { await model.openWikiLink(target) }
    }

    /// Blank space the floating title sits over at rest (a tap there edits
    /// the title), then any notice about the file.
    private func header(_ document: OpenDocument) -> AnyView {
        AnyView(VStack(spacing: 0) {
            Color.clear
                .frame(height: EditorTitleMetrics.headerHeight)
                .contentShape(Rectangle())
                .onTapGesture { [chrome, isReading] in if !isReading { chrome.titleFocusRequest += 1 } }
                .accessibilityHidden(true)
            if document.hasConflict {
                ConflictBanner()
            } else if document.isMissing {
                MissingDocumentBanner()
            }
        }
        .environment(model))
    }

    /// Title and notices scrolling with the note under the iPad tab/path bar.
    private func iPadHeader(_ document: OpenDocument) -> AnyView {
        AnyView(VStack(spacing: 0) {
            TitleField(document: document, isEditable: !isReading)
            if document.hasConflict {
                ConflictBanner()
            } else if document.isMissing {
                MissingDocumentBanner()
            }
        }
        .environment(model))
    }
}

/// An empty tab: recent notes to pick up, or a new one.
private struct StartPage: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model

    var body: some View {
        let recent = state.openVault.map { vault in
            state.recents.ids(in: vault).compactMap { id in model.documents.first { $0.id == id } }
        } ?? []
        VStack(spacing: 18) {
            Spacer(minLength: 0)
            Image(systemName: "doc.text").font(.system(size: 40, weight: .light)).foregroundStyle(.tertiary)
            Text(model.isOpening || model.indexState == .indexing && model.documents.isEmpty ? "Opening…" : "No Note Open")
                .font(.title3.weight(.semibold))
            HStack(spacing: 10) {
                Button {
                    Task {
                        await model.createUntitledDocument(in: model.currentFolder)
                        state.showEditor()
                    }
                } label: { Label("New Note", systemImage: "square.and.pencil") }
                .buttonStyle(.borderedProminent)
                Button {
                    withAnimation(WorkspaceView.panel) { state.showsSidebar = true }
                } label: { Label("Browse", systemImage: "sidebar.leading") }
                .buttonStyle(.bordered)
            }
            .disabled(model.vaultURL == nil)
            Button { state.showGraph() } label: {
                Label("Open Graph", systemImage: "point.3.connected.trianglepath.dotted")
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tint)
            .disabled(model.vaultURL == nil)
            if !recent.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Recent").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.bottom, 4)
                    ForEach(recent.prefix(6), id: \.id) { document in
                        Button { state.openDocument(document.id) } label: {
                            NoteRowLabel(title: document.displayTitle, folder: document.folder)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(RowButtonStyle())
                    }
                }
                .frame(maxWidth: 360)
                .padding(.top, 8)
            }
            Spacer(minLength: 0)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
