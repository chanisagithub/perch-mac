import Foundation
import OSLog
import ServiceManagement

struct LaunchAtLoginSnapshot: Equatable, Sendable {
    let isEnabled: Bool
    let statusLabel: String
}

/// Wrapper around `SMAppService.mainApp` for launch-at-login management.
@MainActor
enum LaunchAtLogin {
    static func snapshot() -> LaunchAtLoginSnapshot {
        let status = SMAppService.mainApp.status
        switch status {
        case .enabled:
            return LaunchAtLoginSnapshot(isEnabled: true, statusLabel: "Enabled")
        case .requiresApproval:
            return LaunchAtLoginSnapshot(isEnabled: true, statusLabel: "Requires approval in System Settings → Login Items")
        case .notRegistered:
            return LaunchAtLoginSnapshot(isEnabled: false, statusLabel: "Off")
        case .notFound:
            return LaunchAtLoginSnapshot(isEnabled: false, statusLabel: "App bundle not registered")
        @unknown default:
            return LaunchAtLoginSnapshot(isEnabled: false, statusLabel: "Unknown")
        }
    }

    @discardableResult
    static func setEnabled(_ enabled: Bool) throws -> LaunchAtLoginSnapshot {
        if enabled {
            try SMAppService.mainApp.register()
            PerchLog.app.info("Registered launch-at-login via SMAppService")
        } else {
            try SMAppService.mainApp.unregister()
            PerchLog.app.info("Unregistered launch-at-login via SMAppService")
        }
        return snapshot()
    }
}
