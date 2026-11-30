import Foundation

/// A mood button: starts a Spotify playlist and repaints the scene.
public struct Mood: Codable, Identifiable, Hashable, Sendable {
    public enum Scene: String, Codable, Sendable {
        case rain, snow, fog, clear, night, golden
    }

    public var id: String
    public var name: String
    /// SF Symbol shown on the chip.
    public var symbol: String
    /// Spotify URI, e.g. "spotify:playlist:37i9dQZF1DWWQRwui0ExPn". Empty = don't touch the music.
    public var playlist: String
    /// Scene override while the mood is on. nil = live weather.
    public var scene: Scene?
    /// Hex tint washed over the painting, e.g. "FFB46B".
    public var tint: String?

    public init(id: String, name: String, symbol: String, playlist: String, scene: Scene? = nil, tint: String? = nil) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.playlist = playlist
        self.scene = scene
        self.tint = tint
    }
}

/// User settings, stored as JSON in ~/Library/Application Support/NotchNook/config.json.
public struct NookConfig: Codable, Equatable, Sendable {
    public var moods: [Mood]
    /// Used when Location Services is off or denied.
    public var latitude: Double
    public var longitude: Double
    /// nil = follow the system's measurement setting.
    public var fahrenheit: Bool?
    /// Minutes without music before the little spirit dozes off.
    public var sleepAfterMinutes: Double
    /// Length of one focus session.
    public var focusMinutes: Double

    public static let `default` = NookConfig(
        moods: [
            Mood(id: "rainy", name: "Rainy", symbol: "umbrella.fill",
                 playlist: "spotify:playlist:37i9dQZF1DWV7EzJMK2FUI", scene: .rain, tint: "8FA8D6"),
            Mood(id: "meadow", name: "Meadow", symbol: "leaf.fill",
                 playlist: "spotify:playlist:37i9dQZF1DWZeKCadgRdKQ", scene: .clear, tint: "B7E08A"),
            Mood(id: "cozy", name: "Cozy", symbol: "cup.and.saucer.fill",
                 playlist: "spotify:playlist:37i9dQZF1DWWQRwui0ExPn", scene: .golden, tint: "FFB46B"),
            Mood(id: "starry", name: "Starry", symbol: "moon.stars.fill",
                 playlist: "spotify:playlist:37i9dQZF1DX4sWSpwq3LiO", scene: .night, tint: "B79CFF"),
        ],
        latitude: 37.7749, longitude: -122.4194,
        fahrenheit: nil,
        sleepAfterMinutes: 0.5,
        focusMinutes: 25
    )

    public init(moods: [Mood], latitude: Double, longitude: Double, fahrenheit: Bool?,
                sleepAfterMinutes: Double, focusMinutes: Double) {
        self.moods = moods
        self.latitude = latitude
        self.longitude = longitude
        self.fahrenheit = fahrenheit
        self.sleepAfterMinutes = sleepAfterMinutes
        self.focusMinutes = focusMinutes
    }

    /// Missing keys fall back to the defaults, so hand-edited or older files keep working.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = NookConfig.default
        moods = try c.decodeIfPresent([Mood].self, forKey: .moods) ?? d.moods
        latitude = try c.decodeIfPresent(Double.self, forKey: .latitude) ?? d.latitude
        longitude = try c.decodeIfPresent(Double.self, forKey: .longitude) ?? d.longitude
        fahrenheit = try c.decodeIfPresent(Bool.self, forKey: .fahrenheit)
        sleepAfterMinutes = try c.decodeIfPresent(Double.self, forKey: .sleepAfterMinutes) ?? d.sleepAfterMinutes
        focusMinutes = max(1, try c.decodeIfPresent(Double.self, forKey: .focusMinutes) ?? d.focusMinutes)
    }
}

public enum SpotifyURI {
    /// Keeps only characters that can appear in a Spotify URI, so a config value can never
    /// break out of the AppleScript string it's pasted into. Returns nil if it isn't a URI.
    public static func sanitized(_ raw: String) -> String? {
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789:._-")
        let cleaned = String(raw.trimmingCharacters(in: .whitespaces).filter { allowed.contains($0) })
        return cleaned.hasPrefix("spotify:") && cleaned.count > "spotify:".count ? cleaned : nil
    }
}
