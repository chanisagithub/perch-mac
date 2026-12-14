import CoreLocation
import Foundation
import OSLog

/// Weather `IslandModule` backed by Open-Meteo (off by default).
///
/// Rules enforced:
/// - Zero background timers or periodic refreshes.
/// - Refreshes ONLY when the expanded island is viewed AND at least 30 minutes have elapsed since last fetch.
/// - Requests Location Services permission ONLY when enabled AND the user selects Current Location;
///   keeps working cleanly if refused (manual city fallback).
@MainActor
final class WeatherModule: NSObject, IslandModule, CLLocationManagerDelegate {
    nonisolated static let moduleID = "module.extras.weather"

    let id: String = WeatherModule.moduleID
    let displayName: String = "Weather"

    private let service: WeatherService
    private let settings: SettingsStore
    private let onStatusChanged: @MainActor (WeatherStatus) -> Void

    private var isStarted: Bool = false
    private var cachedSnapshot: WeatherSnapshot?
    private var locationManager: CLLocationManager?
    private var lastCoordinates: WeatherService.Coordinates?
    private var lastAttemptDate: Date?
    private var fetchTask: Task<Void, Never>?

    init(
        settings: SettingsStore,
        service: WeatherService = WeatherService(),
        onStatusChanged: @escaping @MainActor (WeatherStatus) -> Void
    ) {
        self.settings = settings
        self.service = service
        self.onStatusChanged = onStatusChanged
        super.init()
    }

    func start(publish: @escaping @MainActor (ModuleAction) -> Void) throws {
        guard !isStarted else { return }
        isStarted = true

        let service = self.service
        Task { [weak self] in
            let disk = await service.loadCached()
            await MainActor.run {
                guard let self, self.isStarted else { return }
                self.cachedSnapshot = disk
                if let disk, disk.locationKey == self.currentLocationKey() {
                    self.onStatusChanged(.ready(disk))
                } else {
                    self.emitIdleOrNeedsLocationStatus()
                }
            }
        }
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false

        fetchTask?.cancel()
        fetchTask = nil

        locationManager?.delegate = nil
        locationManager?.stopUpdatingLocation()
        locationManager = nil

        cachedSnapshot = nil
        lastCoordinates = nil
        lastAttemptDate = nil
        onStatusChanged(.off)
    }

    func handleConfigurationChanged() {
        guard isStarted else { return }
        lastAttemptDate = nil
        if settings.weatherUseCurrentLocation {
            ensureLocationManagerAndAuthorize()
        } else {
            teardownLocationManager()
            emitIdleOrNeedsLocationStatus()
        }
    }

    /// Invoked strictly when the user opens/views the expanded island.
    /// Enforces the <= once per 30 minutes refresh cap with zero background timers.
    func handleIslandViewed(now: Date = Date()) {
        guard isStarted else { return }

        let expectedKey = currentLocationKey()
        guard !expectedKey.isEmpty else {
            emitIdleOrNeedsLocationStatus()
            return
        }

        if let cached = cachedSnapshot,
           !WeatherRefreshPolicy.shouldRefresh(cached: cached, expectedLocationKey: expectedKey, now: now) {
            onStatusChanged(.ready(cached))
            return
        }

        // Prevent rapid retries on transient network failure (minimum 60 s between failed attempts).
        if let lastAttemptDate, now.timeIntervalSince(lastAttemptDate) < 60 {
            return
        }
        guard fetchTask == nil else { return }

        if settings.weatherUseCurrentLocation {
            requestCurrentLocationRefresh(now: now)
        } else {
            let city = settings.weatherCity.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !city.isEmpty else {
                onStatusChanged(.needsLocation)
                return
            }
            fetchCityWeather(city: city, locationKey: expectedKey, now: now)
        }
    }

    // MARK: - City & Location Fetching

    private func fetchCityWeather(city: String, locationKey: String, now: Date) {
        lastAttemptDate = now
        let service = self.service
        let existingCoords: WeatherService.Coordinates? = (cachedSnapshot?.locationKey == locationKey)
            ? cachedSnapshot.map { WeatherService.Coordinates(latitude: $0.latitude, longitude: $0.longitude, displayName: $0.locationName) }
            : nil

        fetchTask = Task { [weak self] in
            defer {
                Task { @MainActor [weak self] in self?.fetchTask = nil }
            }
            do {
                let coords: WeatherService.Coordinates
                if let existingCoords {
                    coords = existingCoords
                } else {
                    coords = try await service.geocodeCity(city)
                }
                guard !Task.isCancelled else { return }
                let snapshot = try await service.fetchWeather(coordinates: coords, locationKey: locationKey, now: now)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self, self.isStarted else { return }
                    self.cachedSnapshot = snapshot
                    self.onStatusChanged(.ready(snapshot))
                }
            } catch {
                if !Task.isCancelled {
                    PerchLog.modules.warning("Weather refresh failed: \(error.localizedDescription, privacy: .public)")
                    await MainActor.run {
                        guard let self, self.isStarted else { return }
                        if let cached = self.cachedSnapshot {
                            self.onStatusChanged(.ready(cached))
                        } else {
                            self.onStatusChanged(.error(error.localizedDescription))
                        }
                    }
                }
            }
        }
    }

    private func requestCurrentLocationRefresh(now: Date) {
        let manager = ensureLocationManagerAndAuthorize()
        let status = manager.authorizationStatus

        switch status {
        case .denied, .restricted:
            onStatusChanged(.locationDenied)
            return
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
            return
        case .authorizedAlways, .authorizedWhenInUse:
            if let coords = lastCoordinates {
                fetchCoordinatesWeather(coords: coords, now: now)
            } else {
                lastAttemptDate = now
                manager.requestLocation()
            }
        @unknown default:
            return
        }
    }

    private func fetchCoordinatesWeather(coords: WeatherService.Coordinates, now: Date) {
        lastAttemptDate = now
        let service = self.service
        let key = "gps"

        fetchTask = Task { [weak self] in
            defer {
                Task { @MainActor [weak self] in self?.fetchTask = nil }
            }
            do {
                let snapshot = try await service.fetchWeather(coordinates: coords, locationKey: key, now: now)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self, self.isStarted else { return }
                    self.cachedSnapshot = snapshot
                    self.onStatusChanged(.ready(snapshot))
                }
            } catch {
                if !Task.isCancelled {
                    PerchLog.modules.warning("Weather GPS refresh failed: \(error.localizedDescription, privacy: .public)")
                }
            }
        }
    }

    @discardableResult
    private func ensureLocationManagerAndAuthorize() -> CLLocationManager {
        if let existing = locationManager {
            return existing
        }
        let manager = CLLocationManager()
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        manager.delegate = self
        self.locationManager = manager
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
        return manager
    }

    private func teardownLocationManager() {
        locationManager?.delegate = nil
        locationManager?.stopUpdatingLocation()
        locationManager = nil
        lastCoordinates = nil
    }

    private func currentLocationKey() -> String {
        if settings.weatherUseCurrentLocation {
            return "gps"
        }
        let city = settings.weatherCity.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return city.isEmpty ? "" : "city:\(city)"
    }

    private func emitIdleOrNeedsLocationStatus() {
        if let cached = cachedSnapshot, cached.locationKey == currentLocationKey() {
            onStatusChanged(.ready(cached))
        } else if settings.weatherUseCurrentLocation {
            if let status = locationManager?.authorizationStatus, status == .denied || status == .restricted {
                onStatusChanged(.locationDenied)
            } else {
                onStatusChanged(.needsLocation)
            }
        } else {
            onStatusChanged(.needsLocation)
        }
    }

    // MARK: - CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            guard let self, self.isStarted, self.settings.weatherUseCurrentLocation else { return }
            switch status {
            case .denied, .restricted:
                self.onStatusChanged(.locationDenied)
            case .authorizedAlways, .authorizedWhenInUse:
                self.locationManager?.requestLocation()
            default:
                break
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        let lat = loc.coordinate.latitude
        let lon = loc.coordinate.longitude
        Task { @MainActor [weak self] in
            guard let self, self.isStarted, self.settings.weatherUseCurrentLocation else { return }
            let coords = WeatherService.Coordinates(latitude: lat, longitude: lon, displayName: "Local")
            self.lastCoordinates = coords
            if self.fetchTask == nil {
                self.fetchCoordinatesWeather(coords: coords, now: Date())
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        PerchLog.modules.warning("CoreLocation request failed: \(error.localizedDescription, privacy: .public)")
    }
}
