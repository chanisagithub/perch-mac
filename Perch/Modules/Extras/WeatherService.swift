import Foundation
import OSLog

/// Background Open-Meteo client and disk cache.
/// Never performs network or disk work on the main thread.
actor WeatherService {
    struct Coordinates: Equatable, Sendable {
        let latitude: Double
        let longitude: Double
        let displayName: String
    }

    private struct ForecastResponse: Decodable {
        struct Current: Decodable {
            let temperature_2m: Double
            let apparent_temperature: Double
            let weather_code: Int
            let is_day: Int
        }
        let current: Current
    }

    private struct GeocodingResponse: Decodable {
        struct Result: Decodable {
            let name: String
            let country: String?
            let latitude: Double
            let longitude: Double
        }
        let results: [Result]?
    }

    private let session: URLSession
    private let cacheFileURL: URL

    static var defaultCacheFileURL: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Caches", isDirectory: true)
        return caches
            .appendingPathComponent("com.perch.mac", isDirectory: true)
            .appendingPathComponent("weather.json")
    }

    init(
        session: URLSession? = nil,
        cacheFileURL: URL = WeatherService.defaultCacheFileURL
    ) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.httpShouldSetCookies = false
            config.timeoutIntervalForRequest = 8
            config.timeoutIntervalForResource = 12
            config.httpAdditionalHeaders = ["User-Agent": "Perch/0.1 (macOS)"]
            self.session = URLSession(configuration: config)
        }
        self.cacheFileURL = cacheFileURL
    }

    func loadCached() -> WeatherSnapshot? {
        guard let data = try? Data(contentsOf: cacheFileURL),
              let snap = try? JSONDecoder().decode(WeatherSnapshot.self, from: data) else {
            return nil
        }
        return snap
    }

    func fetchWeather(
        coordinates: Coordinates,
        locationKey: String,
        now: Date = Date()
    ) async throws -> WeatherSnapshot {
        guard let url = Self.buildForecastURL(latitude: coordinates.latitude, longitude: coordinates.longitude) else {
            throw NSError(domain: "Perch.Weather", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid coordinates"])
        }

        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw NSError(domain: "Perch.Weather", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"])
        }

        let decoded = try JSONDecoder().decode(ForecastResponse.self, from: data)
        let snapshot = WeatherSnapshot(
            locationKey: locationKey,
            locationName: coordinates.displayName,
            latitude: coordinates.latitude,
            longitude: coordinates.longitude,
            temperatureC: decoded.current.temperature_2m,
            apparentTemperatureC: decoded.current.apparent_temperature,
            weatherCode: decoded.current.weather_code,
            isDay: decoded.current.is_day != 0,
            fetchedAt: now
        )
        saveCached(snapshot)
        return snapshot
    }

    func geocodeCity(_ city: String) async throws -> Coordinates {
        let trimmed = city.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = Self.buildGeocodingURL(city: trimmed) else {
            throw NSError(domain: "Perch.Weather", code: 2, userInfo: [NSLocalizedDescriptionKey: "Invalid city name"])
        }

        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw NSError(domain: "Perch.Weather", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "Geocoding HTTP \(http.statusCode)"])
        }

        let decoded = try JSONDecoder().decode(GeocodingResponse.self, from: data)
        guard let first = decoded.results?.first else {
            throw NSError(domain: "Perch.Weather", code: 3, userInfo: [NSLocalizedDescriptionKey: "City not found"])
        }
        return Coordinates(
            latitude: first.latitude,
            longitude: first.longitude,
            displayName: first.name
        )
    }

    static func buildForecastURL(latitude: Double, longitude: Double) -> URL? {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        components?.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.4f", latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.4f", longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,weather_code,is_day"),
            URLQueryItem(name: "timezone", value: "auto"),
        ]
        return components?.url
    }

    static func buildGeocodingURL(city: String) -> URL? {
        guard !city.isEmpty else { return nil }
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")
        components?.queryItems = [
            URLQueryItem(name: "name", value: city),
            URLQueryItem(name: "count", value: "1"),
            URLQueryItem(name: "language", value: "en"),
            URLQueryItem(name: "format", value: "json"),
        ]
        return components?.url
    }

    private func saveCached(_ snapshot: WeatherSnapshot) {
        let fm = FileManager.default
        try? fm.createDirectory(at: cacheFileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(snapshot) {
            try? data.write(to: cacheFileURL, options: .atomic)
        }
    }
}
