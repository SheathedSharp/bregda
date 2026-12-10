import Foundation
import Testing
@testable import BregdaCore

@Suite struct PointerHoverGateTests {
    @Test func unlockedAcceptsHover() {
        var gate = PointerHoverGate()
        #expect(gate.shouldAcceptHover(at: PointerPoint(x: 10, y: 10)) == true)
    }

    @Test func lockedRejectsStationaryAndJitter() {
        var gate = PointerHoverGate(movementThreshold: 2.5)
        gate.lock(at: PointerPoint(x: 100, y: 100))

        #expect(gate.shouldAcceptHover(at: PointerPoint(x: 100, y: 100)) == false)
        #expect(gate.shouldAcceptHover(at: PointerPoint(x: 102, y: 100)) == false)
        #expect(gate.shouldAcceptHover(at: PointerPoint(x: 100, y: 102.5)) == false)
    }

    @Test func movementBeyondThresholdUnlocks() {
        var gate = PointerHoverGate(movementThreshold: 2.5)
        gate.lock(at: PointerPoint(x: 0, y: 0))

        #expect(gate.shouldAcceptHover(at: PointerPoint(x: 3.1, y: 0)) == true)
        #expect(gate.lockedLocation == nil)
    }

    @Test func subsequentHoverAcceptedUntilRelocked() {
        var gate = PointerHoverGate(movementThreshold: 2.5)
        gate.lock(at: PointerPoint(x: 0, y: 0))
        #expect(gate.shouldAcceptHover(at: PointerPoint(x: 10, y: 0)) == true)

        #expect(gate.shouldAcceptHover(at: PointerPoint(x: 11, y: 0)) == true)

        gate.lock(at: PointerPoint(x: 11, y: 0))
        #expect(gate.shouldAcceptHover(at: PointerPoint(x: 11, y: 0)) == false)
    }
}