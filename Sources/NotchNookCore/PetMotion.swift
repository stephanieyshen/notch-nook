import Foundation

/// Where the pet is along the progress bar, and how high it is off the bar.
///
/// It rides the playhead as the song plays. When the playhead jumps (a skip, a seek, a new
/// track) it hops there instead of teleporting. `hop(at:)` makes it jump in place, for
/// button presses and pokes.
public struct PetMotion: Sendable {
    public static let hopDuration: TimeInterval = 0.5
    /// Jumps of the playhead bigger than this (in points) become a travelling hop.
    public static let leapThreshold: Double = 6

    public private(set) var x: Double
    private var hopStart: Date?
    private var hopFrom: Double = 0
    private var hopHeight: Double = 0

    public init(x: Double = 0) {
        self.x = x
    }

    public var isHopping: Bool { hopStart != nil }

    /// Jump in place (it still follows the playhead while in the air).
    public mutating func hop(at now: Date, height: Double = 9) {
        hopStart = now
        hopFrom = x
        hopHeight = height
    }

    /// Advance to `now`, following `targetX`. Returns the pet's position and lift (>= 0).
    public mutating func update(targetX: Double, now: Date) -> (x: Double, lift: Double) {
        if hopStart == nil, abs(targetX - x) > Self.leapThreshold {
            // Playhead jumped: leap over, higher for longer distances.
            hop(at: now, height: min(16, 7 + abs(targetX - x) * 0.05))
        }
        guard let start = hopStart else {
            x = targetX
            return (x, 0)
        }
        let p = min(1, max(0, now.timeIntervalSince(start) / Self.hopDuration))
        // Ease the travel so it pushes off and lands softly.
        let eased = p * p * (3 - 2 * p)
        x = hopFrom + (targetX - hopFrom) * eased
        let lift = 4 * hopHeight * p * (1 - p)
        if p >= 1 {
            hopStart = nil
            x = targetX
        }
        return (x, lift)
    }
}
