import SwiftUI

/// Applies the remembered display, force and filter settings to a graph
/// session, now and whenever they change (in any graph's panel).
struct GraphPreferences: ViewModifier {
    let session: GraphSession
    @AppStorage("graph.nodeSize") private var nodeSize = 1.0
    @AppStorage("graph.linkDistance") private var linkDistance = 70.0
    @AppStorage("graph.repulsion") private var repulsion = 260.0
    @AppStorage("graph.centerForce") private var centerForce = 0.05
    @AppStorage("graph.showIsolated") private var showIsolated = true
    @AppStorage("graph.showAttachments") private var showAttachments = false
    @AppStorage("graph.showTags") private var showTags = false
    @AppStorage("graph.showUnresolved") private var showUnresolved = true
    @AppStorage("graph.localDepth") private var localDepth = 1

    func body(content: Content) -> some View {
        content
            .onAppear(perform: apply)
            .onChange(of: settingsKey) { apply() }
    }

    /// Everything stored that the session needs, to notice any change.
    private var settingsKey: [Double] {
        [nodeSize, linkDistance, repulsion, centerForce, showIsolated ? 1 : 0, showAttachments ? 1 : 0,
         showTags ? 1 : 0, showUnresolved ? 1 : 0, Double(localDepth)]
    }

    private func apply() {
        session.nodeScale = Float(nodeSize)
        session.settings = ForceSettings(linkDistance: Float(linkDistance), repulsion: Float(repulsion), centerStrength: Float(centerForce))
        session.filter.showIsolated = showIsolated
        session.filter.showAttachments = showAttachments
        session.filter.showTags = showTags
        session.filter.showUnresolved = showUnresolved
        session.depth = localDepth
    }
}

extension VaultModel {
    /// What clicking a graph node does: a note opens (beside a graph tab,
    /// which `open` keeps); a tag lists its notes in the sidebar; an
    /// unresolved link creates its note, as clicking it in the editor does.
    func openGraphNode(_ node: GraphData.Node, inNewTab: Bool) {
        switch node.kind {
        case .note: open(node.id, inNewTab: inNewTab)
        case .attachment: openInDefaultApp(node.path)
        case .tag: tagFilter = node.path
        case .unresolved: Task { await openWikiLink(node.path, inNewTab: inNewTab) }
        }
    }
}
