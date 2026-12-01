import Foundation

/// Whether a coding agent is waiting on you, from the marker files its hooks leave
/// (one per session, touched when it stops or asks, removed when you reply).
public enum WaitingMarkers {
    /// Markers older than this are leftovers from sessions that ended without cleaning up.
    public static let staleAfter: TimeInterval = 6 * 3600

    public static func isWaiting(markerDates: [Date], now: Date) -> Bool {
        markerDates.contains { now.timeIntervalSince($0) < staleAfter }
    }
}
