import SwiftUI
import AndesiteCore

/// Every tab as a card, as in Obsidian's tab switcher: the note's opening
/// lines (or the graph), the active one outlined. Tap a card to go to it,
/// × (or swipe it up) to close it, + for a new tab.
struct TabOverview: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: sizeClass == .compact ? 150 : 200), spacing: 14)],
                          spacing: 14) {
                    ForEach(model.tabs) { tab in
                        TabCard(tab: tab, isActive: tab.id == model.activeTabID)
                            .modifier(TabReordering(tab: tab))
                            .id(tab.id)
                            .transition(.scale(scale: 0.8).combined(with: .opacity))
                    }
                    NewTabCard()
                }
                .padding(16)
                .animation(.smooth(duration: 0.25), value: model.tabs.map(\.id))
            }
            .onAppear {
                if let id = model.activeTabID { proxy.scrollTo(id, anchor: .center) }
            }
        }
        // A light tint of the page colour; the note behind is blurred, not hidden.
        .background(Color(uiColor: .systemBackground).opacity(0.15))
    }
}

private struct TabCard: View {
    @Environment(AppState.self) private var state
    @Environment(GraphStore.self) private var store
    @Environment(VaultModel.self) private var model
    let tab: EditorTab
    let isActive: Bool
    @State private var dragOffset: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: tab.graph != nil ? "point.3.connected.trianglepath.dotted" : "doc.text")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(tab.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button { close() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 38)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close \(tab.title)")
            }
            .padding(.leading, 12)
            .frame(height: 38)
            Divider()
            preview
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(12)
                .clipped()
        }
        .frame(height: 210)
        .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary.opacity(0.1)),
                              lineWidth: isActive ? 2.5 : 0.5)
        }
        .shadow(color: .black.opacity(0.06), radius: 8, y: 2)
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .offset(y: dragOffset)
        .opacity(1 - Double(min(1, abs(dragOffset) / 240)))
        .onTapGesture {
            model.activateTab(tab.id)
            state.showEditor()
        }
        // Swipe a card up to close it.
        .gesture(DragGesture(minimumDistance: 20)
            .onChanged { value in
                guard abs(value.translation.height) > abs(value.translation.width) else { return }
                dragOffset = min(0, value.translation.height)
            }
            .onEnded { value in
                if value.translation.height < -100 || value.predictedEndTranslation.height < -220 {
                    close()
                } else {
                    withAnimation(.smooth) { dragOffset = 0 }
                }
            })
        .hoverEffect(.lift)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(named: "Close") { close() }
    }

    @ViewBuilder private var preview: some View {
        if let graph = tab.graph {
            GraphThumbnail(session: store.session(for: tab.id, mode: graph.mode))
                // A graph tab never shown yet has no layout; load its data.
                .task { store.refresh(from: model) }
        } else if let document = tab.document {
            Text(Self.excerpt(document.text))
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            Text("Empty tab").font(.caption).foregroundStyle(.tertiary)
        }
    }

    private func close() {
        withAnimation(.smooth(duration: 0.25)) {
            model.requestCloseTab(tab.id)
        }
        dragOffset = 0
    }

    /// The note's first lines, without its frontmatter.
    static func excerpt(_ text: String) -> String {
        var body = Substring(text.prefix(1200))
        if body.hasPrefix("---\n"), let end = body.dropFirst(4).range(of: "\n---") {
            body = body[end.upperBound...].drop(while: { $0 == "\n" || $0 == "-" })
        }
        let trimmed = readable(String(body)).trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? String(localized: "Empty note") : trimmed
    }

    /// The text as the editor shows it, without Markdown's markers: a
    /// preview is for recognising the note, not for reading its syntax.
    static func readable(_ markdown: String) -> String {
        let rules: [(String, String)] = [
            (#"(?m)^[ \t]*(#{1,6}[ \t]+|>[ \t]?|[-*+][ \t]+\[[ xX]\][ \t]+|[-*+][ \t]+|\d+[.)][ \t]+)"#, ""),
            (#"(?m)^[ \t]*(```|~~~).*$"#, ""),
            (#"!?\[\[([^\]|]*\|)?([^\]]*)\]\]"#, "$2"),
            (#"!?\[([^\]]*)\]\([^)]*\)"#, "$1"),
            (#"(\*\*|__|==|~~|\*|`)"#, ""),
        ]
        var text = markdown
        for (pattern, template) in rules {
            text = text.replacingOccurrences(of: pattern, with: template, options: .regularExpression)
        }
        return text.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
    }
}

private struct NewTabCard: View {
    @Environment(AppState.self) private var state

    var body: some View {
        Button { state.newTab() } label: {
            VStack(spacing: 8) {
                Image(systemName: "plus").font(.system(size: 28, weight: .light))
                Text("New Tab").font(.subheadline)
            }
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .frame(height: 210)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.15), style: StrokeStyle(lineWidth: 1, dash: [6, 4]))
            }
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .hoverEffect(.lift)
    }
}
