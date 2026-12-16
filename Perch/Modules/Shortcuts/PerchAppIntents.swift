import AppIntents
import Foundation

/// Unit selector exposed in Apple Shortcuts for `StartIslandTimerIntent`.
enum TimerDurationUnit: String, AppEnum, Sendable {
    case seconds
    case minutes
    case hours

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Duration Unit")

    static let caseDisplayRepresentations: [TimerDurationUnit: DisplayRepresentation] = [
        .seconds: DisplayRepresentation(title: "Seconds"),
        .minutes: DisplayRepresentation(title: "Minutes"),
        .hours: DisplayRepresentation(title: "Hours"),
    ]

    var multiplierSeconds: TimeInterval {
        switch self {
        case .seconds: 1
        case .minutes: 60
        case .hours: 3600
        }
    }
}

/// Curated SF Symbol picker exposed in Apple Shortcuts for `ShowIslandMessageIntent`.
enum IslandMessageIcon: String, AppEnum, Sendable {
    case sparkles
    case bell
    case checkmark
    case clock
    case bolt
    case warning
    case terminal
    case heart
    case flag

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Island Icon")

    static let caseDisplayRepresentations: [IslandMessageIcon: DisplayRepresentation] = [
        .sparkles: DisplayRepresentation(title: "Sparkles", image: .init(systemName: "sparkles")),
        .bell: DisplayRepresentation(title: "Bell", image: .init(systemName: "bell.fill")),
        .checkmark: DisplayRepresentation(title: "Checkmark", image: .init(systemName: "checkmark.circle.fill")),
        .clock: DisplayRepresentation(title: "Clock", image: .init(systemName: "clock.fill")),
        .bolt: DisplayRepresentation(title: "Bolt", image: .init(systemName: "bolt.fill")),
        .warning: DisplayRepresentation(title: "Warning", image: .init(systemName: "exclamationmark.triangle.fill")),
        .terminal: DisplayRepresentation(title: "Terminal", image: .init(systemName: "terminal.fill")),
        .heart: DisplayRepresentation(title: "Heart", image: .init(systemName: "heart.fill")),
        .flag: DisplayRepresentation(title: "Flag", image: .init(systemName: "flag.fill")),
    ]

    var sfSymbolName: String {
        switch self {
        case .sparkles: "sparkles"
        case .bell: "bell.fill"
        case .checkmark: "checkmark.circle.fill"
        case .clock: "clock.fill"
        case .bolt: "bolt.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .terminal: "terminal.fill"
        case .heart: "heart.fill"
        case .flag: "flag.fill"
        }
    }
}

enum PerchIntentError: Error, CustomLocalizedStringResourceConvertible {
    case invalidDuration
    case emptyMessage

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .invalidDuration:
            "Duration must be greater than zero."
        case .emptyMessage:
            "Enter a title to display in the Perch island."
        }
    }
}

/// Starts a live countdown timer inside the Perch notch island.
struct StartIslandTimerIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Island Timer"
    static let description = IntentDescription(
        "Starts a countdown timer in the Perch notch island.",
        categoryName: "Timer"
    )
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Duration", default: 5, inclusiveRange: (1, 1440))
    var duration: Int

    @Parameter(title: "Unit", default: .minutes)
    var unit: TimerDurationUnit

    @Parameter(title: "Label", default: "Timer")
    var label: String

    static var parameterSummary: some ParameterSummary {
        Summary("Start \(\.$duration) \(\.$unit) timer \(\.$label)")
    }

    init() {}

    init(duration: Int, unit: TimerDurationUnit = .minutes, label: String = "Timer") {
        self.duration = duration
        self.unit = unit
        self.label = label
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard duration > 0 else {
            throw PerchIntentError.invalidDuration
        }

        let totalSeconds = IslandTimerState.clampDuration(TimeInterval(duration) * unit.multiplierSeconds)
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedLabel = trimmedLabel.isEmpty ? "Timer" : trimmedLabel

        ShortcutsActionBridge.shared.dispatch(.startTimer(label: resolvedLabel, duration: totalSeconds))

        let spoken = IslandTimerFormatter.spokenDuration(totalSeconds)
        return .result(dialog: "Started \(spoken) timer “\(resolvedLabel)” in Perch.")
    }
}

/// Stops any active Perch countdown timer.
struct StopIslandTimerIntent: AppIntent {
    static let title: LocalizedStringResource = "Stop Island Timer"
    static let description = IntentDescription(
        "Stops the active countdown timer in the Perch island.",
        categoryName: "Timer"
    )
    static let openAppWhenRun: Bool = false

    static var parameterSummary: some ParameterSummary {
        Summary("Stop active Perch timer")
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let stopped = ShortcutsActionBridge.shared.dispatch(.stopTimer)
        if stopped {
            return .result(dialog: "Stopped the Perch timer.")
        }
        return .result(dialog: "No active timer in Perch.")
    }
}

/// Shows a temporary status message banner in the Perch notch island.
struct ShowIslandMessageIntent: AppIntent {
    static let title: LocalizedStringResource = "Show Island Message"
    static let description = IntentDescription(
        "Displays a temporary message banner in the Perch notch island.",
        categoryName: "Messages"
    )
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Title")
    var title: String

    @Parameter(title: "Detail", default: "")
    var detail: String

    @Parameter(title: "Icon", default: .sparkles)
    var icon: IslandMessageIcon

    @Parameter(title: "Duration (Seconds)", default: 4, inclusiveRange: (1, 30))
    var durationSeconds: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Show “\(\.$title)” in Perch for \(\.$durationSeconds) seconds") {
            \.$detail
            \.$icon
        }
    }

    init() {}

    init(
        title: String,
        detail: String = "",
        icon: IslandMessageIcon = .sparkles,
        durationSeconds: Int = 4
    ) {
        self.title = title
        self.detail = detail
        self.icon = icon
        self.durationSeconds = durationSeconds
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else {
            throw PerchIntentError.emptyMessage
        }

        let request = ShortcutsMessageRequest(
            title: cleanTitle,
            detail: detail,
            symbolName: icon.sfSymbolName,
            duration: TimeInterval(durationSeconds)
        )
        ShortcutsActionBridge.shared.dispatch(.showMessage(request))
        return .result(dialog: "Shown “\(request.title)” in Perch.")
    }
}

/// Surfaces Perch's Shortcuts actions automatically in macOS Shortcuts and Spotlight.
struct PerchAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartIslandTimerIntent(),
            phrases: [
                "Start a timer in \(.applicationName)",
                "Start an island timer in \(.applicationName)",
            ],
            shortTitle: "Start Island Timer",
            systemImageName: "timer"
        )
        AppShortcut(
            intent: StopIslandTimerIntent(),
            phrases: [
                "Stop the timer in \(.applicationName)",
                "Cancel timer in \(.applicationName)",
            ],
            shortTitle: "Stop Island Timer",
            systemImageName: "stop.circle"
        )
        AppShortcut(
            intent: ShowIslandMessageIntent(),
            phrases: [
                "Show a message in \(.applicationName)",
                "Display a notice in \(.applicationName)",
            ],
            shortTitle: "Show Island Message",
            systemImageName: "sparkles"
        )
    }
}
