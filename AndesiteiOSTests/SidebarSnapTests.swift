import CoreFoundation
import Testing
@testable import Andesite

struct SidebarSnapTests {
    @Test func dragsSettleByPositionAndFlicksRespectTheirFinalDirection() {
        #expect(!SidebarSnap.opens(progress: 0.25, velocity: 0, width: 322))
        #expect(SidebarSnap.opens(progress: 0.75, velocity: 0, width: 322))
        #expect(SidebarSnap.opens(progress: 0.1, velocity: 600, width: 322))
        #expect(!SidebarSnap.opens(progress: 0.9, velocity: -600, width: 322))
        #expect(SidebarSnap.opens(progress: 0.48, velocity: 100, width: 322))
        #expect(!SidebarSnap.opens(progress: 0.52, velocity: -100, width: 322))
    }
}
