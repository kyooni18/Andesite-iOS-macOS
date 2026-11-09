import Foundation
import Synchronization
import simd

/// Runs a `ForceSimulation` off the main actor, one step per frame until it
/// settles, and hands each frame's positions to the main actor. Only the
/// newest frame is ever waiting there, so a busy main actor skips frames
/// instead of queueing them.
actor GraphLayoutEngine {
    private var simulation: ForceSimulation
    private let frames: FrameMailbox
    private var isRunning = false

    /// `deliver` receives positions on the main actor.
    init(_ simulation: ForceSimulation, deliver: @escaping @MainActor ([SIMD2<Float>]) -> Void) {
        self.simulation = simulation
        frames = FrameMailbox(deliver: deliver)
    }

    /// Steps until the layout settles or the task is cancelled. Calling it
    /// while it runs does nothing.
    func run() async {
        guard !isRunning else { return }
        isRunning = true
        defer { isRunning = false }
        let clock = ContinuousClock()
        while !Task.isCancelled && !simulation.isSettled {
            let started = clock.now
            simulation.tick()
            frames.post(simulation.positions)
            // About 60 steps a second: a gradual animation, however small the graph.
            let remaining = .milliseconds(16) - (clock.now - started)
            if remaining > .zero {
                try? await Task.sleep(for: remaining)
            } else {
                await Task.yield()
            }
        }
        frames.post(simulation.positions)
    }

    var isSettled: Bool { simulation.isSettled }

    /// Holds a node at `position` (while it is dragged) and keeps the
    /// layout moving around it.
    func pin(_ index: Int, at position: SIMD2<Float>) {
        guard simulation.positions.indices.contains(index) else { return }
        simulation.pinned[index] = position
        simulation.alphaTarget = 0.3
        simulation.reheat(0.3)
    }

    func unpin(_ index: Int) {
        simulation.pinned[index] = nil
        simulation.alphaTarget = 0
    }

    func update(_ settings: ForceSettings) {
        guard settings != simulation.settings else { return }
        simulation.settings = settings
        simulation.reheat(0.5)
    }

    func reheat(_ alpha: Float) { simulation.reheat(alpha) }

    var positions: [SIMD2<Float>] { simulation.positions }
}

/// One slot for the newest frame, and at most one main-actor task to pick it up.
private nonisolated final class FrameMailbox: Sendable {
    private let slot = Mutex<(frame: [SIMD2<Float>]?, scheduled: Bool)>((nil, false))
    private let deliver: @MainActor ([SIMD2<Float>]) -> Void

    init(deliver: @escaping @MainActor ([SIMD2<Float>]) -> Void) {
        self.deliver = deliver
    }

    func post(_ frame: [SIMD2<Float>]) {
        let schedule = slot.withLock { state -> Bool in
            state.frame = frame
            defer { state.scheduled = true }
            return !state.scheduled
        }
        guard schedule else { return }
        Task { @MainActor in
            let frame = self.slot.withLock { state -> [SIMD2<Float>]? in
                defer { state = (nil, false) }
                return state.frame
            }
            if let frame { self.deliver(frame) }
        }
    }
}
