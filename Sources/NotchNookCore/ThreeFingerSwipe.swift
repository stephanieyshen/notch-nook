/// Spots a three-finger swipe up or down from raw trackpad touches.
///
/// Feed it every touch frame: how many fingers are down and their average position, normalised
/// so 0...1 spans the trackpad with y = 1 at the top. It fires once per gesture, when three
/// fingers have travelled far enough, mostly vertically. Any fourth finger spoils the gesture
/// (that's Mission Control's), and nothing fires again until every finger has lifted.
/// Given frame times, it also ignores a second swipe right after one fires: the trackpad
/// sometimes reports one swipe as two (the fingers' trailing drift while lifting).
public struct ThreeFingerSwipe {
    public enum Direction: Equatable { case up, down }

    public var distance: Double
    /// Seconds after a swipe during which another one is ignored.
    public var cooldown: Double
    private var start: (x: Double, y: Double)?
    private var done = false
    private var firedAt: Double?

    public init(distance: Double = 0.1, cooldown: Double = 0.8) {
        self.distance = distance
        self.cooldown = cooldown
    }

    public mutating func feed(fingers: Int, x: Double, y: Double, time: Double? = nil) -> Direction? {
        if fingers == 0 { start = nil; done = false; return nil }
        if fingers > 3 { done = true; return nil }
        guard !done else { return nil }
        guard fingers == 3 else {
            // Fingers landing one by one, or lifting after a gesture that didn't count.
            start = nil
            return nil
        }
        guard let start else { self.start = (x, y); return nil }
        let dx = x - start.x, dy = y - start.y
        guard abs(dy) >= distance, abs(dy) > abs(dx) * 1.5 else { return nil }
        done = true
        if let time {
            // The trackpad's clock can restart (after sleep); a time before the last swipe isn't a repeat.
            if let firedAt, time >= firedAt, time - firedAt < cooldown { return nil }
            firedAt = time
        }
        return dy > 0 ? .up : .down
    }
}
