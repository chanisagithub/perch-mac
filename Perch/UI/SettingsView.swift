import SwiftUI

/// Lightweight preferences window backed by `SettingsStore` and `SMAppService`.
struct SettingsView: View {
    @Bindable var settings: SettingsStore
    @State private var launchAtLoginEnabled: Bool
    @State private var launchAtLoginStatus: String
    @State private var launchAtLoginError: String?

    private let systemHapticsDisabled: Bool
    private let onToggleLaunchAtLogin: @MainActor (Bool) throws -> LaunchAtLoginSnapshot
    private let onPreviewPeek: @MainActor () -> Void

    init(
        settings: SettingsStore,
        initialLaunchAtLogin: LaunchAtLoginSnapshot,
        systemHapticsDisabled: Bool,
        onToggleLaunchAtLogin: @escaping @MainActor (Bool) throws -> LaunchAtLoginSnapshot,
        onPreviewPeek: @escaping @MainActor () -> Void
    ) {
        self.settings = settings
        self._launchAtLoginEnabled = State(initialValue: initialLaunchAtLogin.isEnabled)
        self._launchAtLoginStatus = State(initialValue: initialLaunchAtLogin.statusLabel)
        self.systemHapticsDisabled = systemHapticsDisabled
        self.onToggleLaunchAtLogin = onToggleLaunchAtLogin
        self.onPreviewPeek = onPreviewPeek
    }

    var body: some View {
        Form {
            Section("Display") {
                Picker("Island display", selection: $settings.displayPreference) {
                    ForEach(DisplayPreference.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }

                Toggle("Show subtle resting pill on notchless displays", isOn: $settings.showIdlePillOnNotchless)
                Toggle("Hide over full-screen apps on notchless displays", isOn: $settings.hideInFullScreenOnNotchless)
            }

            Section("Interaction & Motion") {
                HStack {
                    Text("Hover delay")
                    Spacer()
                    Slider(
                        value: Binding(
                            get: { Double(settings.hoverDelayMilliseconds) },
                            set: { settings.hoverDelayMilliseconds = Int($0.rounded()) }
                        ),
                        in: 80...450,
                        step: 10
                    )
                    .frame(width: 150)
                    Text("\(settings.hoverDelayMilliseconds) ms")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 54, alignment: .trailing)
                }

                Toggle("Haptic tap on expand & alerts", isOn: $settings.enableHaptics)

                if settings.enableHaptics && systemHapticsDisabled {
                    Text("macOS Force Click & haptic feedback is currently off in System Settings → Trackpad.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                Toggle("Always reduce motion", isOn: $settings.alwaysReduceMotion)
                    .help("Perch always respects macOS System Settings → Accessibility → Reduce motion automatically.")
            }

            Section("Startup") {
                Toggle("Launch Perch at login", isOn: Binding(
                    get: { launchAtLoginEnabled },
                    set: { newValue in
                        launchAtLoginError = nil
                        do {
                            let updated = try onToggleLaunchAtLogin(newValue)
                            launchAtLoginEnabled = updated.isEnabled
                            launchAtLoginStatus = updated.statusLabel
                        } catch {
                            launchAtLoginError = error.localizedDescription
                        }
                    }
                ))

                HStack {
                    Text("Login item status")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(launchAtLoginStatus)
                        .foregroundStyle(.secondary)
                }
                .font(.caption)

                if let launchAtLoginError {
                    Text(launchAtLoginError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Section("Diagnostics") {
                HStack {
                    Text("Test peek notification & haptic")
                    Spacer()
                    Button("Preview Peek") {
                        onPreviewPeek()
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 452, height: 420)
    }
}
