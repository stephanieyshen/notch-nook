import Foundation

/// What the pet is up to.
public enum CreatureMood: Equatable, Sendable {
    /// Bobbing along to the music.
    case dancing
    /// Awake, music just stopped.
    case idle
    /// Napping after a while without music.
    case sleeping
    /// Just got poked.
    case happy

    public static let happyDuration: TimeInterval = 2.5

    /// - Parameters:
    ///   - lastPlayingAt: last time music was heard; nil if not since launch.
    ///   - cheeredAt: last poke.
    public static func at(
        _ now: Date,
        isPlaying: Bool,
        lastPlayingAt: Date?,
        cheeredAt: Date?,
        sleepAfter: TimeInterval
    ) -> CreatureMood {
        if let cheeredAt, now >= cheeredAt, now.timeIntervalSince(cheeredAt) < happyDuration { return .happy }
        if isPlaying { return .dancing }
        guard let lastPlayingAt else { return .sleeping }
        return now.timeIntervalSince(lastPlayingAt) > sleepAfter ? .sleeping : .idle
    }
}
