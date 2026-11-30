import Foundation

/// Keeps an optimistic play/pause flip on screen until Spotify agrees with it.
///
/// Pressing play/pause flips the button straight away. But a poll that was already queued
/// (or one Spotify answers before it has applied the command) still reports the old state,
/// which made the button flicker: paused, playing, paused. While a hold is active, fetched
/// snapshots that disagree with the expected state are dropped. The hold ends as soon as a
/// fetch agrees, or when it times out (so a command Spotify ignored can't freeze the UI).
public struct PlayStateHold: Sendable {
    public private(set) var expected: PlayerState?
    private var deadline: Date = .distantPast

    public init() {}

    /// Call right after sending a command that should land Spotify in `state`.
    public mutating func expect(_ state: PlayerState, until deadline: Date) {
        expected = state
        self.deadline = deadline
    }

    /// Returns the snapshot to show, or nil to keep showing the optimistic one.
    public mutating func filter(_ fetched: PlaybackSnapshot, now: Date) -> PlaybackSnapshot? {
        guard let expected else { return fetched }
        if fetched.state == expected || now >= deadline {
            self.expected = nil
            return fetched
        }
        return nil
    }
}
