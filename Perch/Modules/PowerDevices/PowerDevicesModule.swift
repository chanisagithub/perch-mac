import Foundation

/// Power & Devices `IslandModule` combining IOKit battery/charging notifications
/// with CoreAudio Bluetooth/AirPods connection and volume notices.
///
/// AirPods battery was evaluated on macOS 27.2 and intentionally omitted:
/// `Bluetooth.plist` and `ioreg` expose no AirPods battery keys, `IOPSCopyPowerSourcesInfo`
/// exposes only the internal Mac battery, and `IOBluetoothDevice` private selectors would
/// trigger a Bluetooth permission prompt without reliable verification.
@MainActor
final class PowerDevicesModule: IslandModule {
    nonisolated static let moduleID = "module.powerDevices"
    nonisolated static let powerEventID = "module.powerDevices.power"
    nonisolated static let deviceEventID = "module.powerDevices.device"
    nonisolated static let volumeEventID = "module.powerDevices.volume"

    let id: String = PowerDevicesModule.moduleID
    let displayName: String = "Power & Devices"

    private let powerMonitor: PowerSourceMonitor
    private let audioMonitor: AudioDeviceMonitor
    private var powerDetector = PowerTransitionDetector()
    private let shouldShowVolumePeek: () -> Bool
    private let onBatteryChanged: @MainActor (BatterySnapshot?) -> Void
    private let onVolumeChanged: @MainActor (VolumeSnapshot?) -> Void

    private var publishAction: (@MainActor (ModuleAction) -> Void)?
    private var isStarted: Bool = false

    init(
        powerMonitor: PowerSourceMonitor = PowerSourceMonitor(),
        audioMonitor: AudioDeviceMonitor = AudioDeviceMonitor(),
        shouldShowVolumePeek: @escaping () -> Bool,
        onBatteryChanged: @escaping @MainActor (BatterySnapshot?) -> Void,
        onVolumeChanged: @escaping @MainActor (VolumeSnapshot?) -> Void
    ) {
        self.powerMonitor = powerMonitor
        self.audioMonitor = audioMonitor
        self.shouldShowVolumePeek = shouldShowVolumePeek
        self.onBatteryChanged = onBatteryChanged
        self.onVolumeChanged = onVolumeChanged
    }

    func start(publish: @escaping @MainActor (ModuleAction) -> Void) throws {
        guard !isStarted else { return }
        isStarted = true
        self.publishAction = publish

        powerMonitor.start { [weak self] snapshot in
            self?.handleBatterySnapshot(snapshot)
        }

        audioMonitor.start(callbacks: AudioDeviceMonitor.Callbacks(
            onBluetoothDeviceConnected: { [weak self] device in
                Task { @MainActor [weak self] in
                    self?.handleBluetoothConnected(device)
                }
            },
            onOutputDeviceChanged: { _ in },
            onVolumeChanged: { [weak self] volume in
                Task { @MainActor [weak self] in
                    self?.handleVolumeChanged(volume)
                }
            }
        ))
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false

        powerMonitor.stop()
        audioMonitor.stop()
        powerDetector.reset()
        publishAction = nil

        onBatteryChanged(nil)
        onVolumeChanged(nil)
    }

    private func handleBatterySnapshot(_ snapshot: BatterySnapshot) {
        guard isStarted else { return }
        onBatteryChanged(snapshot)

        guard let notice = powerDetector.process(snapshot) else { return }
        let now = Date()
        let duration: TimeInterval = notice.isLowBattery ? 3.5 : 3.0
        let event = IslandEvent(
            id: Self.powerEventID,
            moduleID: Self.moduleID,
            priority: .deviceOrPower,
            kind: .power(
                title: notice.title,
                detail: notice.detail,
                level: notice.level,
                isCharging: notice.isCharging
            ),
            prefersPeek: true,
            peekDuration: duration,
            expiresAt: now.addingTimeInterval(duration),
            timestamp: now
        )
        publishAction?(.publish(event))
    }

    private func handleBluetoothConnected(_ device: AudioOutputDevice) {
        guard isStarted else { return }
        let now = Date()
        let event = IslandEvent(
            id: Self.deviceEventID,
            moduleID: Self.moduleID,
            priority: .deviceOrPower,
            kind: .device(
                title: device.name,
                detail: "Connected",
                symbolName: device.kind.symbolName
            ),
            prefersPeek: true,
            peekDuration: 3.0,
            expiresAt: now.addingTimeInterval(3.0),
            timestamp: now
        )
        publishAction?(.publish(event))
    }

    private func handleVolumeChanged(_ snapshot: VolumeSnapshot) {
        guard isStarted else { return }
        onVolumeChanged(snapshot)
        guard shouldShowVolumePeek() else { return }

        let now = Date()
        let detail = snapshot.isMuted ? "Muted" : "\(snapshot.percentage)%"
        let event = IslandEvent(
            id: Self.volumeEventID,
            moduleID: Self.moduleID,
            priority: .deviceOrPower,
            kind: .device(
                title: snapshot.isMuted ? "Muted" : "Volume",
                detail: detail,
                symbolName: snapshot.symbolName
            ),
            prefersPeek: true,
            peekDuration: 2.0,
            expiresAt: now.addingTimeInterval(2.0),
            timestamp: now
        )
        publishAction?(.publish(event))
    }
}
