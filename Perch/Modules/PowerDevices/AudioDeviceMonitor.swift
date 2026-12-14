import AudioToolbox
import CoreAudio
import Foundation
import OSLog

/// Event-driven CoreAudio monitor for default output device changes (AirPods / Bluetooth connect)
/// and live output volume / mute notifications.
/// Uses 100% public CoreAudio APIs — zero polling, zero Bluetooth TCC permission prompts.
final class AudioDeviceMonitor: @unchecked Sendable {
    struct Callbacks: Sendable {
        var onBluetoothDeviceConnected: @Sendable (AudioOutputDevice) -> Void
        var onOutputDeviceChanged: @Sendable (AudioOutputDevice) -> Void
        var onVolumeChanged: @Sendable (VolumeSnapshot) -> Void
    }

    private let queue = DispatchQueue(label: "com.perch.audio.monitor", qos: .utility)

    // Strictly confined to `queue`.
    private var isStarted: Bool = false
    private var callbacks: Callbacks?
    private var defaultDeviceListenerBlock: AudioObjectPropertyListenerBlock?
    private var observedDeviceID: AudioObjectID = kAudioObjectUnknown
    private var observedDevice: AudioOutputDevice?
    private var devicePropertyListenerBlock: AudioObjectPropertyListenerBlock?
    private var lastReportedVolume: Double?
    private var lastReportedMute: Bool?

    init() {}

    deinit {
        stop()
    }

    func start(callbacks: Callbacks) {
        queue.async { [weak self] in
            guard let self, !self.isStarted else { return }
            self.isStarted = true
            self.callbacks = callbacks

            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )

            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                self?.handleDefaultOutputChangedLocked(isInitial: false)
            }
            self.defaultDeviceListenerBlock = block

            let status = AudioObjectAddPropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject),
                &addr,
                self.queue,
                block
            )
            if status != noErr {
                PerchLog.modules.error("CoreAudio default-output listener failed (OSStatus=\(status, privacy: .public))")
            }

            self.handleDefaultOutputChangedLocked(isInitial: true)
        }
    }

    func stop() {
        queue.sync {
            guard self.isStarted else { return }
            self.isStarted = false

            if let block = self.defaultDeviceListenerBlock {
                var addr = AudioObjectPropertyAddress(
                    mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                    mScope: kAudioObjectPropertyScopeGlobal,
                    mElement: kAudioObjectPropertyElementMain
                )
                AudioObjectRemovePropertyListenerBlock(
                    AudioObjectID(kAudioObjectSystemObject),
                    &addr,
                    self.queue,
                    block
                )
                self.defaultDeviceListenerBlock = nil
            }

            self.detachDeviceListenersLocked()
            self.observedDevice = nil
            self.lastReportedVolume = nil
            self.lastReportedMute = nil
            self.callbacks = nil
        }
    }

    // MARK: - Device & Volume Observation (queue only)

    private func handleDefaultOutputChangedLocked(isInitial: Bool) {
        guard isStarted else { return }
        guard let device = readDefaultOutputDevice() else { return }

        let previousID = observedDeviceID
        if previousID == device.deviceID && !isInitial {
            return
        }

        detachDeviceListenersLocked()
        observedDeviceID = device.deviceID
        observedDevice = device
        attachDeviceListenersLocked(deviceID: device.deviceID)

        // Seed initial volume/mute baseline so switching output devices doesn't double-fire a volume peek.
        let initialVolume = readVolume(for: device.deviceID)
        let initialMute = readMute(for: device.deviceID)
        lastReportedVolume = initialVolume
        lastReportedMute = initialMute

        callbacks?.onOutputDeviceChanged(device)

        if !isInitial && device.kind.isBluetooth {
            PerchLog.modules.info("Bluetooth audio output connected: \(device.name, privacy: .public)")
            callbacks?.onBluetoothDeviceConnected(device)
        }
    }

    private func attachDeviceListenersLocked(deviceID: AudioObjectID) {
        guard deviceID != kAudioObjectUnknown else { return }

        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.handleVolumeOrMuteChangedLocked()
        }
        self.devicePropertyListenerBlock = block

        for addr in Self.volumeAndMuteAddresses() {
            var mutableAddr = addr
            if AudioObjectHasProperty(deviceID, &mutableAddr) {
                AudioObjectAddPropertyListenerBlock(deviceID, &mutableAddr, queue, block)
            }
        }
    }

    private func detachDeviceListenersLocked() {
        guard observedDeviceID != kAudioObjectUnknown, let block = devicePropertyListenerBlock else {
            observedDeviceID = kAudioObjectUnknown
            devicePropertyListenerBlock = nil
            return
        }

        for addr in Self.volumeAndMuteAddresses() {
            var mutableAddr = addr
            if AudioObjectHasProperty(observedDeviceID, &mutableAddr) {
                AudioObjectRemovePropertyListenerBlock(observedDeviceID, &mutableAddr, queue, block)
            }
        }

        observedDeviceID = kAudioObjectUnknown
        devicePropertyListenerBlock = nil
    }

    private func handleVolumeOrMuteChangedLocked() {
        guard isStarted, let device = observedDevice else { return }
        guard let volume = readVolume(for: device.deviceID) else { return }
        let isMuted = readMute(for: device.deviceID) ?? false

        let volumeDelta = abs((lastReportedVolume ?? -1) - volume)
        let muteChanged = (lastReportedMute != isMuted)
        guard volumeDelta >= 0.005 || muteChanged else { return }

        lastReportedVolume = volume
        lastReportedMute = isMuted

        callbacks?.onVolumeChanged(VolumeSnapshot(
            deviceName: device.name,
            deviceKind: device.kind,
            volume: volume,
            isMuted: isMuted
        ))
    }

    // MARK: - CoreAudio Property Readers

    private func readDefaultOutputDevice() -> AudioOutputDevice? {
        var devID = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &addr,
            0,
            nil,
            &size,
            &devID
        )
        guard status == noErr, devID != kAudioObjectUnknown else { return nil }

        let name = readDeviceName(devID) ?? "Audio Output"
        let transport = readTransportType(devID)
        let kind = AudioOutputDevice.classify(name: name, transportType: transport)

        return AudioOutputDevice(deviceID: devID, name: name, transportType: transport, kind: kind)
    }

    private func readDeviceName(_ deviceID: AudioObjectID) -> String? {
        var unmanaged: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = withUnsafeMutablePointer(to: &unmanaged) { ptr in
            AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, ptr)
        }
        guard status == noErr, let cfString = unmanaged?.takeRetainedValue() else {
            return nil
        }
        return cfString as String
    }

    private func readTransportType(_ deviceID: AudioObjectID) -> UInt32 {
        var transport: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &transport)
        return status == noErr ? transport : 0
    }

    private func readVolume(for deviceID: AudioObjectID) -> Double? {
        // Prefer VirtualMainVolume (unified scalar across stereo channels), falling back to channel 0/1 scalar.
        let candidates: [AudioObjectPropertyAddress] = [
            AudioObjectPropertyAddress(
                mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            ),
            AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            ),
            AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: 1
            ),
        ]

        for candidate in candidates {
            var addr = candidate
            guard AudioObjectHasProperty(deviceID, &addr) else { continue }
            var scalar: Float32 = 0
            var size = UInt32(MemoryLayout<Float32>.size)
            let status = AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &scalar)
            if status == noErr, scalar.isFinite {
                return Double(min(max(scalar, 0), 1))
            }
        }
        return nil
    }

    private func readMute(for deviceID: AudioObjectID) -> Bool? {
        for element: UInt32 in [kAudioObjectPropertyElementMain, 1] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: element
            )
            guard AudioObjectHasProperty(deviceID, &addr) else { continue }
            var muted: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            let status = AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &muted)
            if status == noErr {
                return muted != 0
            }
        }
        return nil
    }

    private static func volumeAndMuteAddresses() -> [AudioObjectPropertyAddress] {
        [
            AudioObjectPropertyAddress(
                mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            ),
            AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            ),
            AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: 1
            ),
            AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            ),
            AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: 1
            ),
        ]
    }
}
