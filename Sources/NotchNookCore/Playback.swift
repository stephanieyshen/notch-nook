import Foundation

public enum PlayerState: String, Equatable, Sendable {
    case playing, paused, stopped
}

public struct Track: Equatable, Sendable {
    public var title: String
    public var artist: String
    public var album: String
    public var artworkURL: URL?
    /// Seconds.
    public var duration: TimeInterval

    public init(title: String, artist: String, album: String, artworkURL: URL?, duration: TimeInterval) {
        self.title = title
        self.artist = artist
        self.album = album
        self.artworkURL = artworkURL
        self.duration = duration
    }
}

/// One reading of the player. We poll about once a second and interpolate the
/// position in between, so the progress bar moves smoothly.
public struct PlaybackSnapshot: Equatable, Sendable {
    public var state: PlayerState
    public var track: Track?
    /// Seconds into the track when the snapshot was taken.
    public var position: TimeInterval
    public var sampledAt: Date

    public init(state: PlayerState, track: Track?, position: TimeInterval, sampledAt: Date) {
        self.state = state
        self.track = track
        self.position = position
        self.sampledAt = sampledAt
    }

    /// Estimated position at `date`, clamped to the track.
    public func position(at date: Date) -> TimeInterval {
        let duration = track?.duration ?? 0
        var estimate = position
        if state == .playing {
            estimate += max(0, date.timeIntervalSince(sampledAt))
        }
        if duration > 0 { estimate = min(estimate, duration) }
        return max(0, estimate)
    }

    /// 0...1 progress through the track at `date`.
    public func progress(at date: Date) -> Double {
        guard let duration = track?.duration, duration > 0 else { return 0 }
        return position(at: date) / duration
    }
}

/// "3:07", or "1:02:09" for long tracks.
public func formatTime(_ seconds: TimeInterval) -> String {
    let total = max(0, Int(seconds.rounded(.down)))
    let h = total / 3600, m = (total % 3600) / 60, s = total % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}
