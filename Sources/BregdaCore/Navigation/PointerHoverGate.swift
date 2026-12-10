import Foundation

public struct PointerPoint: Equatable, Sendable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public struct PointerHoverGate: Equatable, Sendable {
    public let movementThreshold: Double
    public private(set) var lockedLocation: PointerPoint?

    public init(movementThreshold: Double = 2.5) {
        self.movementThreshold = movementThreshold
    }

    public mutating func lock(at point: PointerPoint) {
        lockedLocation = point
    }

    public mutating func unlock() {
        lockedLocation = nil
    }

    public mutating func shouldAcceptHover(at point: PointerPoint) -> Bool {
        guard let lockedLocation else { return true }

        let dx = point.x - lockedLocation.x
        let dy = point.y - lockedLocation.y
        let distance = hypot(dx, dy)

        if distance > movementThreshold {
            self.lockedLocation = nil
            return true
        }
        return false
    }
}