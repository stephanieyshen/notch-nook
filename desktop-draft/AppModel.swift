import SwiftUI
import AppKit

/// A mood button: plays a Spotify playlist and repaints the scene.
struct Mood: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    /// SF Symbol shown on the chip.
    var symbol: String
    /// Spotify URI, e.g. "spotify:playlist:37i9dQZF1DWWQRwui0ExPn". Empty = don't touch music.
    var playlist: String
    /// Optional scene override: "rain", "snow", "fog", "clear", "night". nil = live weather.
    var scene: String?
    /// Hex tint washed over the painting, e.g. "FFB46B".
    var tint: String?
}

struct NookConfig: Codable {
    var moods: [Mood]
    /// Fallback location if Location Services is off or denied.
    var latitude: Double
    var longitude: Double
    /// nil = follow the system's measurement setting.
    var fahrenheit: Bool?
    /// Minutes without music before the sprite dozes off.
    var sleepAfterMinutes: Double

    static let `default` = NookConfig(
        moods: [
            Mood(id: "cozy", name: "Cozy", symbol: "cup.and.saucer.fill",
                 playlist: "spotify:playlist:37i9dQZF1DWWQRwui0ExPn", scene: nil, tint: "FFB46B"),
            Mood(id: "focus", name: "Focus", symbol: "leaf.fill",
                 playlist: "spotify:playlist:37i9dQZF1DWZeKCadgRdKQ", scene: "fog", tint: "7FD1C1"),
            Mood(id: "rainy", name: "Rainy", symbol: "cloud.rain.fill",
                 playlist: "spotify:playlist:37i9dQZF1DWV7EzJMK2FUI", scene: "rain", tint: "8FA8D6"),
            Mood(id: "dreamy", name: "Dreamy", symbol: "moon.stars.fill",
                 playlist: "spotify:playlist:37i9dQZF1DX4sWSpwq3LiO", scene: "night", tint: "B79CFF"),
            Mood(id: "sunny", name: "Sunny", symbol: "sun.max.fill",
                 playlist: "spotify:playlist:37i9dQZF1DXdPec7aLTmlC", scene: "clear", tint: "FFE08A"),
        ],
        latitude: 37.7749, longitude: -122.4194,
        fahrenheit: nil,
        sleepAfterMinutes: 0.5
    )
}

@MainActor
enum ConfigStore {
    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("NotchNook", isDirectory: true)
    }
    static var file: URL { directory.appendingPathComponent("config.json") }

    static func load() -> NookConfig {
        if let data = try? Data(contentsOf: file),
           let config = try? JSONDecoder().decode(NookConfig.self, from: data) {
            return config
        }
        save(.default)
        return .default
    }

    static func save(_ config: NookConfig) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(config) { try? data.write(to: file) }
    }
}

/// UI-level state shared by the drawer views.
@MainActor
final class AppModel: ObservableObject {
    @Published var isExpanded = false
    @Published var isEditing = false
    @Published var activeMoodID: String?
    @Published var pokedAt: Date = .distantPast
    @Published var config: NookConfig

    var notchSize = CGSize(width: 200, height: 32)
    let expandedSize = CGSize(width: 680, height: 254)

    let spotify = SpotifyController()
    let weather = WeatherService()
    let note = DailyNoteStore()

    init() {
        config = ConfigStore.load()
        weather.fallback = (config.latitude, config.longitude)
        weather.fahrenheitOverride = config.fahrenheit
    }

    func start() {
        spotify.start()
        weather.start()
    }

    var activeMood: Mood? { config.moods.first { $0.id == activeMoodID } }

    func select(_ mood: Mood) {
        if activeMoodID == mood.id {
            activeMoodID = nil   // tap again to go back to live weather
            return
        }
        activeMoodID = mood.id
        if !mood.playlist.isEmpty { spotify.play(uri: mood.playlist) }
    }

    func poke() { pokedAt = Date() }

    func reloadConfig() {
        config = ConfigStore.load()
        weather.fallback = (config.latitude, config.longitude)
        weather.fahrenheitOverride = config.fahrenheit
        weather.refresh()
    }

    func openConfig() {
        _ = ConfigStore.load()
        NSWorkspace.shared.open(ConfigStore.file)
    }
}
