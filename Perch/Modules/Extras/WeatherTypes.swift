import Foundation

enum TemperatureUnit: String, CaseIterable, Identifiable, Codable, Sendable {
    case celsius
    case fahrenheit

    var id: String { rawValue }

    var label: String {
        switch self {
        case .celsius: return "Celsius (°C)"
        case .fahrenheit: return "Fahrenheit (°F)"
        }
    }

    func format(_ celsius: Double) -> String {
        switch self {
        case .celsius:
            return "\(Int(celsius.rounded()))°C"
        case .fahrenheit:
            let f = (celsius * 9.0 / 5.0) + 32.0
            return "\(Int(f.rounded()))°F"
        }
    }
}

/// Cached weather reading fetched from Open-Meteo.
struct WeatherSnapshot: Codable, Equatable, Sendable {
    let locationKey: String
    let locationName: String
    let latitude: Double
    let longitude: Double
    let temperatureC: Double
    let apparentTemperatureC: Double
    let weatherCode: Int
    let isDay: Bool
    let fetchedAt: Date

    var condition: WeatherCondition {
        WeatherCondition.from(wmoCode: weatherCode, isDay: isDay)
    }
}

struct WeatherCondition: Equatable, Sendable {
    let label: String
    let symbolName: String

    /// Maps WMO Weather Interpretation Codes (used by Open-Meteo) to concise labels and SF Symbols.
    static func from(wmoCode: Int, isDay: Bool) -> WeatherCondition {
        switch wmoCode {
        case 0:
            return WeatherCondition(label: "Clear", symbolName: isDay ? "sun.max.fill" : "moon.stars.fill")
        case 1, 2:
            return WeatherCondition(label: "Partly Cloudy", symbolName: isDay ? "cloud.sun.fill" : "cloud.moon.fill")
        case 3:
            return WeatherCondition(label: "Overcast", symbolName: "cloud.fill")
        case 45, 48:
            return WeatherCondition(label: "Fog", symbolName: "cloud.fog.fill")
        case 51, 53, 55, 56, 57:
            return WeatherCondition(label: "Drizzle", symbolName: "cloud.drizzle.fill")
        case 61, 63, 65, 66, 67:
            return WeatherCondition(label: "Rain", symbolName: "cloud.rain.fill")
        case 71, 73, 75, 77:
            return WeatherCondition(label: "Snow", symbolName: "cloud.snow.fill")
        case 80, 81, 82:
            return WeatherCondition(label: "Showers", symbolName: "cloud.heavyrain.fill")
        case 85, 86:
            return WeatherCondition(label: "Snow Showers", symbolName: "cloud.snow.fill")
        case 95, 96, 99:
            return WeatherCondition(label: "Thunderstorm", symbolName: "cloud.bolt.rain.fill")
        default:
            return WeatherCondition(label: "Weather", symbolName: isDay ? "cloud.sun.fill" : "cloud.moon.fill")
        }
    }
}

/// Pure refresh policy guaranteeing weather refreshes at most once every 30 minutes.
enum WeatherRefreshPolicy {
    static let minimumRefreshInterval: TimeInterval = 30 * 60

    static func shouldRefresh(
        cached: WeatherSnapshot?,
        expectedLocationKey: String,
        now: Date,
        minInterval: TimeInterval = minimumRefreshInterval
    ) -> Bool {
        guard let cached else { return true }
        guard cached.locationKey == expectedLocationKey else { return true }
        return now.timeIntervalSince(cached.fetchedAt) >= minInterval
    }
}

enum WeatherStatus: Equatable, Sendable {
    case off
    case needsLocation
    case locationDenied
    case ready(WeatherSnapshot)
    case error(String)

    var statusLine: String {
        switch self {
        case .off:
            return "Off (not allocated)"
        case .needsLocation:
            return "Enter a city name or enable Current Location"
        case .locationDenied:
            return "Location permission denied — enter a city name instead"
        case let .ready(snap):
            return "\(snap.locationName) · \(snap.condition.label)"
        case let .error(msg):
            return msg
        }
    }
}
