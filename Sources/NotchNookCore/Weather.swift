import Foundation

public enum WeatherCondition: String, Codable, CaseIterable, Sendable {
    case clear, partlyCloudy, cloudy, fog, drizzle, rain, snow, thunder

    /// WMO weather interpretation codes, as returned by Open-Meteo.
    public init(wmo code: Int) {
        switch code {
        case 0: self = .clear
        case 1, 2: self = .partlyCloudy
        case 3: self = .cloudy
        case 45, 48: self = .fog
        case 51...57: self = .drizzle
        case 61...67, 80...82: self = .rain
        case 71...77, 85, 86: self = .snow
        case 95...99: self = .thunder
        default: self = .partlyCloudy
        }
    }

    public var label: String {
        switch self {
        case .clear: "clear skies"
        case .partlyCloudy: "a few clouds"
        case .cloudy: "cloudy"
        case .fog: "misty"
        case .drizzle: "drizzle"
        case .rain: "rain"
        case .snow: "snow"
        case .thunder: "thunderstorm"
        }
    }

    /// SF Symbol for the header.
    public func symbol(night: Bool) -> String {
        switch self {
        case .clear: night ? "moon.stars.fill" : "sun.max.fill"
        case .partlyCloudy: night ? "cloud.moon.fill" : "cloud.sun.fill"
        case .cloudy: "cloud.fill"
        case .fog: "cloud.fog.fill"
        case .drizzle: "cloud.drizzle.fill"
        case .rain: "cloud.rain.fill"
        case .snow: "cloud.snow.fill"
        case .thunder: "cloud.bolt.rain.fill"
        }
    }

    /// How grey and heavy the sky looks, 0...1.
    public var gloom: Double {
        switch self {
        case .clear: 0
        case .partlyCloudy: 0.1
        case .cloudy: 0.45
        case .fog: 0.5
        case .drizzle: 0.5
        case .rain: 0.62
        case .snow: 0.4
        case .thunder: 0.8
        }
    }
}

/// Light of day for the painting.
public enum SkyPhase: String, Codable, Sendable {
    case day, golden, night

    /// `isDay` comes from the weather service. Early morning and late afternoon get the
    /// warm "golden" palette.
    public static func at(hour: Int, isDay: Bool) -> SkyPhase {
        guard isDay else { return .night }
        return (hour >= 17 || hour < 8) ? .golden : .day
    }

    /// Rough guess when there's no weather data yet.
    public static func guess(hour: Int) -> SkyPhase {
        at(hour: hour, isDay: (6..<20).contains(hour))
    }
}

/// What the painter needs to know. Built from live weather, optionally overridden by a mood.
public struct SceneState: Equatable, Sendable {
    public var condition: WeatherCondition
    public var phase: SkyPhase
    /// 0...1
    public var cloudCover: Double
    /// Colour washed over the painting (from a mood), as 0xRRGGBB.
    public var tint: UInt32?

    public init(condition: WeatherCondition, phase: SkyPhase, cloudCover: Double, tint: UInt32? = nil) {
        self.condition = condition
        self.phase = phase
        self.cloudCover = cloudCover
        self.tint = tint
    }

    /// Apply a mood's scene override, if it has one.
    public func applying(_ mood: Mood?) -> SceneState {
        guard let mood else { return self }
        var s = self
        if let hex = mood.tint { s.tint = parseHexColor(hex) }
        switch mood.scene {
        case .rain?: s.condition = .rain; s.cloudCover = 0.9
        case .snow?: s.condition = .snow; s.cloudCover = 0.8
        case .fog?: s.condition = .fog; s.cloudCover = 0.5
        case .clear?: s.condition = .clear; s.cloudCover = 0.25; s.phase = .day
        case .night?: s.condition = .clear; s.cloudCover = 0.25; s.phase = .night
        case .golden?: s.condition = .partlyCloudy; s.cloudCover = 0.4; s.phase = .golden
        case nil: break
        }
        return s
    }
}

/// "FFB46B" or "#ffb46b" → 0xFFB46B.
public func parseHexColor(_ string: String) -> UInt32? {
    var s = string.trimmingCharacters(in: .whitespaces)
    if s.hasPrefix("#") { s.removeFirst() }
    guard s.count == 6 else { return nil }
    return UInt32(s, radix: 16)
}
