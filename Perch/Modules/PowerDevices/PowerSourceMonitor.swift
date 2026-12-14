import Foundation
import IOKit.ps
import OSLog

/// Event-driven battery and charging observer using public IOKit power-source notifications
/// (`IOPSNotificationCreateRunLoopSource`). Zero polling, zero permissions required.
@MainActor
final class PowerSourceMonitor {
    private var runLoopSource: CFRunLoopSource?
    private var onChange: (@MainActor (BatterySnapshot) -> Void)?
    private var isStarted: Bool = false

    init() {}

    func start(onChange: @escaping @MainActor (BatterySnapshot) -> Void) {
        guard !isStarted else { return }
        isStarted = true
        self.onChange = onChange

        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource(
            { ctx in
                guard let ctx else { return }
                let monitor = Unmanaged<PowerSourceMonitor>.fromOpaque(ctx).takeUnretainedValue()
                Task { @MainActor [weak monitor] in
                    monitor?.emitCurrentSnapshot()
                }
            },
            context
        )?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            self.runLoopSource = source
            PerchLog.modules.info("Started IOKit power-source run loop notifications")
        } else {
            PerchLog.modules.error("Failed to create IOKit power-source run loop source")
        }

        emitCurrentSnapshot()
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false

        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
            runLoopSource = nil
        }
        onChange = nil
    }

    func emitCurrentSnapshot() {
        guard isStarted, let snapshot = Self.readInternalBatterySnapshot() else { return }
        onChange?(snapshot)
    }

    nonisolated static func readInternalBatterySnapshot() -> BatterySnapshot? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else {
            return nil
        }

        for ps in list {
            guard let desc = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            if let type = desc[kIOPSTypeKey as String] as? String, type != kIOPSInternalBatteryType {
                continue
            }
            return parsePowerSourceDescription(desc)
        }
        return nil
    }

    nonisolated static func parsePowerSourceDescription(_ desc: [String: Any]) -> BatterySnapshot? {
        guard let currentCap = desc[kIOPSCurrentCapacityKey as String] as? Int,
              let maxCap = desc[kIOPSMaxCapacityKey as String] as? Int,
              maxCap > 0 else {
            return nil
        }

        let percentage = min(max(Int((Double(currentCap) / Double(maxCap) * 100.0).rounded()), 0), 100)
        let state = (desc[kIOPSPowerSourceStateKey as String] as? String) ?? ""
        let isOnAC = (state == kIOPSACPowerValue)
        let isCharging = (desc[kIOPSIsChargingKey as String] as? Bool) ?? false
        let isCharged = (desc[kIOPSIsChargedKey as String] as? Bool) ?? false

        let rawToFull = desc[kIOPSTimeToFullChargeKey as String] as? Int
        let rawToEmpty = desc[kIOPSTimeToEmptyKey as String] as? Int
        let timeToFull = rawToFull.flatMap { $0 > 0 ? $0 : nil }
        let timeToEmpty = rawToEmpty.flatMap { $0 > 0 ? $0 : nil }

        return BatterySnapshot(
            percentage: percentage,
            isOnACPower: isOnAC,
            isCharging: isCharging,
            isCharged: isCharged,
            timeToFullMinutes: timeToFull,
            timeToEmptyMinutes: timeToEmpty
        )
    }
}
