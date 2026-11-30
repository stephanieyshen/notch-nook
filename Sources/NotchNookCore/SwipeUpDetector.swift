import CoreGraphics

/// Turns trackpad scroll events into a single "fingers swiped up" signal.
///
/// macOS reports scroll deltas after applying natural scrolling, so the sign of
/// `scrollingDeltaY` depends on the user's setting. `directionInverted`
/// (`NSEvent.isDirectionInvertedFromDevice`) undoes that, so this always
/// measures physical finger movement.
public struct SwipeUpDetector {
    public var threshold: CGFloat
    private var travel: CGFloat = 0
    private var fired = false

    public init(threshold: CGFloat = 40) {
        self.threshold = threshold
    }

    /// Feed one scroll event. Returns true once per gesture, when upward finger
    /// travel passes the threshold.
    /// - Parameters:
    ///   - began: the event's phase is `.began` (a new gesture starts)
    ///   - isMomentum: the event is inertial scrolling after the fingers lifted (ignored)
    public mutating func feed(deltaY: CGFloat, directionInverted: Bool, began: Bool, isMomentum: Bool) -> Bool {
        if began {
            travel = 0
            fired = false
        }
        guard !isMomentum, !fired else { return false }
        let fingerUp = directionInverted ? -deltaY : deltaY
        travel += fingerUp
        if travel >= threshold {
            fired = true
            return true
        }
        return false
    }
}
