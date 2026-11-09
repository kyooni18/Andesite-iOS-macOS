import SwiftUI

/// The canvas and the input layer over it, sized together.
struct GraphView: View {
    let session: GraphSession
    let open: (GraphData.Node, Bool) -> Void

    var body: some View {
        GeometryReader { proxy in
            GraphCanvas(session: session)
                .overlay { GraphInteractionLayer(session: session, open: open) }
                .onAppear {
                    session.size = proxy.size
                    session.resume()
                }
                .onChange(of: proxy.size) { _, size in session.size = size }
                .onDisappear { session.pause() }
        }
        .clipped()
        .accessibilityElement()
        .accessibilityLabel("Graph of \(session.nodeCount) notes and \(session.edgeCount) links")
    }
}
