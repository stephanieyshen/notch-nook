import Foundation
import CoreLocation
import NotchNookCore

/// Live weather from Open-Meteo (free, no API key). Location comes from CoreLocation when
/// allowed, else from the fallback in config.json. Refreshes every 15 minutes.
@MainActor
final class WeatherService: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var condition: WeatherCondition = .partlyCloudy
    @Published private(set) var isDay: Bool?
    @Published private(set) var cloudCover = 0.35
    @Published private(set) var temperature: Double?

    var fallback: (latitude: Double, longitude: Double) = (NookConfig.default.latitude, NookConfig.default.longitude)
    var fahrenheitOverride: Bool?

    private let manager = CLLocationManager()
    private var coordinate: CLLocationCoordinate2D?
    private var timer: Timer?
    private var lastFetch: Date = .distantPast

    var useFahrenheit: Bool { fahrenheitOverride ?? (Locale.current.measurementSystem == .us) }

    /// Painting inputs from the live weather.
    func sceneState(now: Date = Date()) -> SceneState {
        let hour = Calendar.current.component(.hour, from: now)
        let phase = isDay.map { SkyPhase.at(hour: hour, isDay: $0) } ?? SkyPhase.guess(hour: hour)
        return SceneState(condition: condition, phase: phase, cloudCover: cloudCover)
    }

    func start() {
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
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

    /// Fetch now unless we fetched very recently.
    func refreshIfStale() {
        if Date().timeIntervalSince(lastFetch) > 10 * 60 { refresh() }
    }

    func refresh() {
        lastFetch = Date()
        let lat = coordinate?.latitude ?? fallback.latitude
        let lon = coordinate?.longitude ?? fallback.longitude
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        components?.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.2f", lat)),
            URLQueryItem(name: "longitude", value: String(format: "%.2f", lon)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day,cloud_cover"),
            URLQueryItem(name: "temperature_unit", value: useFahrenheit ? "fahrenheit" : "celsius"),
        ]
        guard let url = components?.url else { return }
        // URLSession does the waiting off the main thread; only the assignment hops back.
        URLSession.shared.dataTask(with: url) { data, _, _ in
            guard let data, let decoded = try? JSONDecoder().decode(Response.self, from: data) else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self.apply(decoded.current) }
            }
        }.resume()
    }

    private func apply(_ c: Response.Current) {
        condition = WeatherCondition(wmo: c.weather_code)
        isDay = c.is_day == 1
        cloudCover = max(0, min(1, c.cloud_cover / 100))
        temperature = c.temperature_2m
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                let status = self.manager.authorizationStatus
                if status == .authorized || status == .authorizedAlways { self.manager.requestLocation() }
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last?.coordinate else { return }
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.coordinate = loc
                self.refresh()
            }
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
