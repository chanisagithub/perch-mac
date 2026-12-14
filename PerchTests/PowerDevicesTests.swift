import CoreAudio
import IOKit.ps
import XCTest
@testable import Perch

final class PowerDevicesTests: XCTestCase {
    func testPowerSourceDescriptionParsing() throws {
        let chargingDict: [String: Any] = [
            kIOPSCurrentCapacityKey as String: 62,
            kIOPSMaxCapacityKey as String: 100,
            kIOPSPowerSourceStateKey as String: kIOPSACPowerValue,
            kIOPSIsChargingKey as String: true,
            kIOPSIsChargedKey as String: false,
            kIOPSTimeToFullChargeKey as String: 48,
            kIOPSTimeToEmptyKey as String: -1,
        ]
        let snap = try XCTUnwrap(PowerSourceMonitor.parsePowerSourceDescription(chargingDict))
        XCTAssertEqual(snap.percentage, 62)
        XCTAssertTrue(snap.isOnACPower)
        XCTAssertTrue(snap.isCharging)
        XCTAssertEqual(snap.shortTimeRemaining, "48m")
        XCTAssertEqual(snap.symbolName, "battery.100percent.bolt")

        let invalidDict: [String: Any] = [
            kIOPSCurrentCapacityKey as String: 50,
            kIOPSMaxCapacityKey as String: 0,
        ]
        XCTAssertNil(PowerSourceMonitor.parsePowerSourceDescription(invalidDict))
    }

    func testPowerTransitionDetectorFiresOnKeyTransitionsWithoutSpam() {
        var detector = PowerTransitionDetector()

        // Startup snapshot must not trigger a spurious peek.
        let startup = BatterySnapshot(percentage: 85, isOnACPower: false, isCharging: false, isCharged: false, timeToFullMinutes: nil, timeToEmptyMinutes: 300)
        XCTAssertNil(detector.process(startup))

        // Normal 1% discharge does not peek.
        let tick = BatterySnapshot(percentage: 84, isOnACPower: false, isCharging: false, isCharged: false, timeToFullMinutes: nil, timeToEmptyMinutes: 295)
        XCTAssertNil(detector.process(tick))

        // Plugging in AC triggers Charging notice.
        let pluggedIn = BatterySnapshot(percentage: 84, isOnACPower: true, isCharging: true, isCharged: false, timeToFullMinutes: 35, timeToEmptyMinutes: nil)
        let chargeNotice = detector.process(pluggedIn)
        XCTAssertEqual(chargeNotice?.title, "Charging")
        XCTAssertEqual(chargeNotice?.isCharging, true)

        // Reaching full charge triggers Fully Charged once.
        let full = BatterySnapshot(percentage: 100, isOnACPower: true, isCharging: false, isCharged: true, timeToFullMinutes: nil, timeToEmptyMinutes: nil)
        XCTAssertEqual(detector.process(full)?.title, "Fully Charged")
        XCTAssertNil(detector.process(full))

        // Unplugging triggers On Battery.
        let unplugged = BatterySnapshot(percentage: 99, isOnACPower: false, isCharging: false, isCharged: false, timeToFullMinutes: nil, timeToEmptyMinutes: 420)
        XCTAssertEqual(detector.process(unplugged)?.title, "On Battery")

        // Crossing 20% fires Low Battery once; 19% does not repeat.
        let low20 = BatterySnapshot(percentage: 20, isOnACPower: false, isCharging: false, isCharged: false, timeToFullMinutes: nil, timeToEmptyMinutes: 60)
        XCTAssertEqual(detector.process(low20)?.title, "Low Battery")
        let low19 = BatterySnapshot(percentage: 19, isOnACPower: false, isCharging: false, isCharged: false, timeToFullMinutes: nil, timeToEmptyMinutes: 55)
        XCTAssertNil(detector.process(low19))

        // Crossing 10% fires Critical Battery once.
        let low10 = BatterySnapshot(percentage: 10, isOnACPower: false, isCharging: false, isCharged: false, timeToFullMinutes: nil, timeToEmptyMinutes: 25)
        XCTAssertEqual(detector.process(low10)?.title, "Critical Battery")
        let low9 = BatterySnapshot(percentage: 9, isOnACPower: false, isCharging: false, isCharged: false, timeToFullMinutes: nil, timeToEmptyMinutes: 20)
        XCTAssertNil(detector.process(low9))
    }

    func testAudioOutputClassificationAndVolumeSnapshot() {
        XCTAssertEqual(
            AudioOutputDevice.classify(name: "Chanisa’s AirPods Pro", transportType: kAudioDeviceTransportTypeBluetooth),
            .airPodsPro
        )
        XCTAssertEqual(
            AudioOutputDevice.classify(name: "AirPods Max", transportType: kAudioDeviceTransportTypeBluetooth),
            .airPodsMax
        )
        XCTAssertEqual(
            AudioOutputDevice.classify(name: "AirPods", transportType: kAudioDeviceTransportTypeBluetoothLE),
            .airPods
        )
        XCTAssertEqual(
            AudioOutputDevice.classify(name: "ACTON III", transportType: kAudioDeviceTransportTypeBluetooth),
            .bluetoothAudio
        )
        XCTAssertEqual(
            AudioOutputDevice.classify(name: "MacBook Pro Speakers", transportType: kAudioDeviceTransportTypeBuiltIn),
            .wiredOrBuiltIn
        )

        let btVol = VolumeSnapshot(deviceName: "Chanisa’s AirPods Pro", deviceKind: .airPodsPro, volume: 0.64, isMuted: false)
        XCTAssertEqual(btVol.percentage, 64)
        XCTAssertEqual(btVol.symbolName, "airpodspro")

        let muted = VolumeSnapshot(deviceName: "Chanisa’s AirPods Pro", deviceKind: .airPodsPro, volume: 0.5, isMuted: true)
        XCTAssertEqual(muted.symbolName, "speaker.slash.fill")
    }

    func testRepeatedVolumeUpdatesDoNotSpamPeekHaptics() {
        var machine = IslandStateMachine()
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        let v1 = IslandEvent(
            id: PowerDevicesModule.volumeEventID,
            moduleID: PowerDevicesModule.moduleID,
            priority: .deviceOrPower,
            kind: .device(title: "Volume", detail: "50%", symbolName: "airpodspro"),
            prefersPeek: true,
            peekDuration: 2.0,
            expiresAt: t0.addingTimeInterval(2.0),
            timestamp: t0
        )
        let e1 = machine.publish(v1, now: t0)
        XCTAssertEqual(e1.triggerHaptic, .peek)

        let v2 = IslandEvent(
            id: PowerDevicesModule.volumeEventID,
            moduleID: PowerDevicesModule.moduleID,
            priority: .deviceOrPower,
            kind: .device(title: "Volume", detail: "56%", symbolName: "airpodspro"),
            prefersPeek: true,
            peekDuration: 2.0,
            expiresAt: t0.addingTimeInterval(2.2),
            timestamp: t0.addingTimeInterval(0.2)
        )
        let e2 = machine.publish(v2, now: t0.addingTimeInterval(0.2))
        XCTAssertNil(e2.triggerHaptic, "Rapid volume ticks must not re-fire peek haptic")
        XCTAssertEqual(e2.nextDeadline, t0.addingTimeInterval(2.2))
    }
}
