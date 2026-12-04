import Foundation

/// Whether a coding agent is waiting on you, from the marker files its hooks leave
/// (one per session, touched when it stops or asks, removed when you reply).
public enum WaitingMarkers {
    /// Markers older than this are leftovers from sessions that ended without cleaning up.
    public static let staleAfter: TimeInterval = 6 * 3600

    public static func isWaiting(markerDates: [Date], now: Date) -> Bool {
        markerDates.contains { now.timeIntervalSince($0) < staleAfter }
    }

    /// The project folder a marker names (the hook writes the session's working directory into
    /// it), as a window title would show it: "/Users/me/code/notch-nook" -> "notch-nook".
    public static func folder(fromMarker contents: String) -> String? {
        let path = contents.trimmingCharacters(in: .whitespacesAndNewlines)
        guard path.hasPrefix("/") else { return nil }
        let name = path.split(separator: "/").last.map(String.init) ?? ""
        return name.isEmpty ? nil : name
    }

    /// Whether a window looks like it holds one of the waiting projects (editors and terminals
    /// put the folder name in their titles).
    public static func isWaiting(windowTitle: String?, folders: [String]) -> Bool {
        guard let title = windowTitle?.lowercased() else { return false }
        return folders.contains { title.contains($0.lowercased()) }
    }
}
