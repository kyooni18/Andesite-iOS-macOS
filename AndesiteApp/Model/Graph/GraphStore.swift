import Foundation
import Observation
import simd
import AndesiteCore

/// The open vault's graph, shared by every graph view: one snapshot from
/// the index, reloaded when the index changes while a graph is shown, and
/// the layout positions of the vault graph so reopening it starts where it
/// left off. The graph tabs' sessions live here too, so a tab keeps its
/// view and filters while another tab is in front.
@MainActor @Observable
final class GraphStore {
    private(set) var data: GraphData?
    private(set) var isLoading = false
    private(set) var failure: String?

    @ObservationIgnored private var loadedGeneration: Int?
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var sessions: [UUID: GraphSession] = [:]
    /// The vault graph's layout by node ID, from the last time it was shown.
    @ObservationIgnored var savedPositions: [Data: SIMD2<Float>] = [:]

    /// Loads the graph if the index changed since it was last loaded. A
    /// reload while one is shown waits briefly, so a burst of saves while
    /// typing costs one reload.
    func refresh(from model: VaultModel) {
        guard model.indexState == .ready, model.indexGeneration != loadedGeneration else { return }
        let generation = model.indexGeneration
        let vaultSession = model.vaultSession
        let delay: Duration = data == nil ? .zero : .milliseconds(600)
        loading?.cancel()
        isLoading = true
        loading = Task {
            if delay > .zero {
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled else { return }
            }
            do {
                guard let graph = try await model.graph() else { return }
                let built = await Task.detached(priority: .userInitiated) { GraphData(graph) }.value
                guard !Task.isCancelled, model.vaultSession == vaultSession else { return }
                data = built
                failure = nil
                loadedGeneration = generation
                for session in sessions.values { session.show(built) }
            } catch is CancellationError {
                return
            } catch VaultRuntimeError.indexNotReady {
                // The next index change (the first scan ending) loads it.
            } catch {
                guard !Task.isCancelled else { return }
                failure = "The graph couldn’t be loaded. (\(error))"
            }
            if !Task.isCancelled { isLoading = false }
        }
    }

    /// The session of graph tab `tab`, made the first time it is asked for.
    func session(for tab: UUID, mode: GraphTab.Mode) -> GraphSession {
        if let session = sessions[tab] { return session }
        let session = GraphSession(mode: mode, store: self)
        sessions[tab] = session
        if let data { session.show(data) }
        return session
    }

    /// Ends the sessions of tabs that were closed.
    func keepSessions(for tabs: [UUID]) {
        let open = Set(tabs)
        for (id, session) in sessions where !open.contains(id) {
            session.stop()
            sessions[id] = nil
        }
    }

    /// Forgets everything (another vault was opened).
    func reset() {
        loading?.cancel()
        for session in sessions.values { session.stop() }
        sessions = [:]
        data = nil
        isLoading = false
        failure = nil
        loadedGeneration = nil
        savedPositions = [:]
    }
}
