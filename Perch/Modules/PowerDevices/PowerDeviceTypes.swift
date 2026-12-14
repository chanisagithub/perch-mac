import CoreAudio
import Foundation

/// Snapshot of the Mac's internal battery reported by IOKit power-source notifications.
struct BatterySnapshot: Equatable, Sendable {
    let percentage: Int          // 0...100
    let isOnACPower: Bool
    let isCharging: Bool
    let isCharged: Bool
    let timeToFullMinutes: Int?  // nil when unavailable or <= 0
    let timeToEmptyMinutes: Int? // nil when unavailable or <= 0

    var normalizedLevel: Double {
        Double(min(max(percentage, 0), 100)) / 100.0
    }

    var symbolName: String {
        if isCharging {
            return "battery.100percent.bolt"
        }
        if isOnACPower && isCharged {
            return "battery.100percent"
        }
        switch percentage {
        case 88...100: return "battery.100percent"
        case 63..<88: return "battery.75percent"
        case 38..<63: return "battery.50percent"
        case 16..<38: return "battery.25percent"
        default: return "battery.0percent"
        }
    }

    var shortTimeRemaining: String? {
        let minutes = isCharging ? timeToFullMinutes : timeToEmptyMinutes
        guard let minutes, minutes > 0, minutes < 24 * 60 else { return nil }
        let hours = minutes / 60
        let mins = minutes % 60
        if hours > 0 {
            return "\(hours)h \(mins)m"
        }
        return "\(mins)m"
    }
}

/// Pure, unit-testable detector deciding which power state transitions deserve a transient peek notice.
struct PowerTransitionDetector: Sendable {
    struct PowerNotice: Equatable, Sendable {
        let title: String
        let detail: String
        let isCharging: Bool
        let isLowBattery: Bool
        let level: Double
    }

    private var previous: BatterySnapshot?
    private var notifiedLow20: Bool = false
    private var notifiedLow10: Bool = false

    init() {}

    mutating func process(_ current: BatterySnapshot) -> PowerNotice? {
        defer { previous = current }

        guard let prev = previous else {
            // Prime thresholds on startup without firing a spurious peek on launch.
            if !current.isOnACPower {
                notifiedLow20 = current.percentage <= 20
                notifiedLow10 = current.percentage <= 10
            }
            return nil
        }

        if current.isOnACPower {
            notifiedLow20 = false
            notifiedLow10 = false
        }

        // 1) AC power plugged in or unplugged
        if current.isOnACPower != prev.isOnACPower {
            if current.isOnACPower {
                let title = current.isCharging ? "Charging" : (current.isCharged ? "Fully Charged" : "Power Connected")
                let detail = formatDetail(percentage: current.percentage, time: current.shortTimeRemaining, suffix: current.isCharging ? "to full" : nil)
                return PowerNotice(title: title, detail: detail, isCharging: true, isLowBattery: false, level: current.normalizedLevel)
            } else {
                let detail = formatDetail(percentage: current.percentage, time: current.shortTimeRemaining, suffix: "left")
                return PowerNotice(title: "On Battery", detail: detail, isCharging: false, isLowBattery: current.percentage <= 20, level: current.normalizedLevel)
            }
        }

        // 2) Started charging while already on AC (e.g. optimized charging resumed)
        if current.isCharging && !prev.isCharging {
            let detail = formatDetail(percentage: current.percentage, time: current.shortTimeRemaining, suffix: "to full")
            return PowerNotice(title: "Charging", detail: detail, isCharging: true, isLowBattery: false, level: current.normalizedLevel)
        }

        // 3) Reached full charge from charging
        if current.isOnACPower && !prev.isCharged && (current.isCharged || (prev.isCharging && !current.isCharging && current.percentage >= 99)) {
            return PowerNotice(title: "Fully Charged", detail: "\(current.percentage)%", isCharging: true, isLowBattery: false, level: current.normalizedLevel)
        }

        // 4) Low battery threshold crossings (once per discharge)
        if !current.isOnACPower {
            if current.percentage <= 10 && !notifiedLow10 {
                notifiedLow10 = true
                notifiedLow20 = true
                return PowerNotice(title: "Critical Battery", detail: "\(current.percentage)%", isCharging: false, isLowBattery: true, level: current.normalizedLevel)
            }
            if current.percentage <= 20 && !notifiedLow20 {
                notifiedLow20 = true
                return PowerNotice(title: "Low Battery", detail: "\(current.percentage)%", isCharging: false, isLowBattery: true, level: current.normalizedLevel)
            }
        }

        return nil
    }

    mutating func reset() {
        previous = nil
        notifiedLow20 = false
        notifiedLow10 = false
    }

    private func formatDetail(percentage: Int, time: String?, suffix: String?) -> String {
        if let time, let suffix {
            return "\(percentage)% · \(time) \(suffix)"
        }
        return "\(percentage)%"
    }
}

/// Classification of the active CoreAudio output device.
enum AudioOutputKind: Equatable, Sendable {
    case airPodsPro
    case airPodsMax
    case airPods
    case bluetoothAudio
    case wiredOrBuiltIn

    var isBluetooth: Bool {
        switch self {
        case .airPodsPro, .airPodsMax, .airPods, .bluetoothAudio:
            return true
        case .wiredOrBuiltIn:
            return false
        }
    }

    var symbolName: String {
        switch self {
        case .airPodsPro:
            return "airpodspro"
        case .airPodsMax:
            return "airpodsmax"
        case .airPods:
            return "airpods.gen3"
        case .bluetoothAudio:
            return "headphones"
        case .wiredOrBuiltIn:
            return "speaker.wave.2.fill"
        }
    }
}

/// Active default audio output device metadata.
struct AudioOutputDevice: Equatable, Sendable {
    let deviceID: AudioObjectID
    let name: String
    let transportType: UInt32
    let kind: AudioOutputKind

    static func classify(name: String, transportType: UInt32) -> AudioOutputKind {
        let lower = name.lowercased()
        let isBT = (transportType == kAudioDeviceTransportTypeBluetooth)
            || (transportType == kAudioDeviceTransportTypeBluetoothLE)

        if lower.contains("airpods max") {
            return .airPodsMax
        }
        if lower.contains("airpods pro") || lower.contains("airpod pro") {
            return .airPodsPro
        }
        if lower.contains("airpods") || lower.contains("airpod") {
            return .airPods
        }
        if isBT {
            return .bluetoothAudio
        }
        return .wiredOrBuiltIn
    }
}

/// Volume and mute snapshot for the current CoreAudio output device.
struct VolumeSnapshot: Equatable, Sendable {
    let deviceName: String
    let deviceKind: AudioOutputKind
    let volume: Double // 0...1
    let isMuted: Bool

    var percentage: Int {
        Int((min(max(volume, 0), 1) * 100.0).rounded())
    }

    var symbolName: String {
        if isMuted || percentage == 0 {
            return "speaker.slash.fill"
        }
        if deviceKind.isBluetooth {
            return deviceKind.symbolName
        }
        switch percentage {
        case 67...100: return "speaker.wave.3.fill"
        case 34..<67: return "speaker.wave.2.fill"
        default: return "speaker.wave.1.fill"
        }
    }
}
