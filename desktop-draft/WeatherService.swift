import Foundation
import CoreLocation

enum WeatherCondition: String {
    case clear, partlyCloudy, cloudy, fog, drizzle, rain, snow, thunder

    /// WMO weather interpretation codes, as returned by Open-Meteo.
    init(wmo code: Int) {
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

    var label: String {
        switch self {
        case .clear: "clear"
        case .partlyCloudy: "a few clouds"
        case .cloudy: "cloudy"
        case .fog: "foggy"
        case .drizzle: "drizzle"
        case .rain: "rain"
        case .snow: "snow"
        case .thunder: "thunderstorm"
        }
    }

    func symbol(night: Bool) -> String {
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
}

/// Live weather from Open-Meteo (free, no API key). Location from CoreLocation, else the config fallback.
@MainActor
final class WeatherService: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var condition: WeatherCondition = .partlyCloudy
    @Published private(set) var isDay = true
    @Published private(set) var cloudCover = 0.35
    @Published private(set) var temperature: Double?
    @Published private(set) var hasData = false

    var fallback: (Double, Double) = (37.7749, -122.4194)
    var fahrenheitOverride: Bool?

    private let manager = CLLocationManager()
    private var coordinate: CLLocationCoordinate2D?
    private var timer: Timer?

    var useFahrenheit: Bool { fahrenheitOverride ?? (Locale.current.measurementSystem == .us) }

    func start() {
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorized, .authorizedAlways: manager.requestLocation()
        default: break
        }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 15 * 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func refresh() {
        let lat = coordinate?.latitude ?? fallback.0
        let lon = coordinate?.longitude ?? fallback.1
        let unit = useFahrenheit ? "fahrenheit" : "celsius"
        let string = String(format: "https://api.open-meteo.com/v1/forecast?latitude=%.3f&longitude=%.3f&current=temperature_2m,weather_code,is_day,cloud_cover&temperature_unit=%@", lat, lon, unit)
        guard let url = URL(string: string) else { return }
        Task {
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let decoded = try? JSONDecoder().decode(Response.self, from: data) else { return }
            let c = decoded.current
            self.condition = WeatherCondition(wmo: c.weather_code)
            self.isDay = c.is_day == 1
            self.cloudCover = c.cloud_cover / 100
            self.temperature = c.temperature_2m
            self.hasData = true
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            let status = self.manager.authorizationStatus
            if status == .authorized || status == .authorizedAlways { self.manager.requestLocation() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last?.coordinate else { return }
        Task { @MainActor in
            self.coordinate = loc
            self.refresh()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    private struct Response: Decodable {
        struct Current: Decodable {
            let temperature_2m: Double
            let weather_code: Int
            let is_day: Int
            let cloud_cover: Double
        }
        let current: Current
    }
}
