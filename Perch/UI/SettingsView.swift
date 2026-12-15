import SwiftUI

/// Lightweight preferences window backed by `SettingsStore` and `SMAppService`.
struct SettingsView: View {
    @Bindable var settings: SettingsStore
    @Bindable var viewModel: IslandViewModel
    @State private var launchAtLoginEnabled: Bool
    @State private var launchAtLoginStatus: String
    @State private var launchAtLoginError: String?
    @State private var mediaTestStatus: String?
    @State private var isTestingMedia: Bool = false

    @State private var claudeHooksInstalled: Bool
    @State private var codexHooksInstalled: Bool
    @State private var hooksStatusMessage: String?

    private let systemHapticsDisabled: Bool
    private let onToggleLaunchAtLogin: @MainActor (Bool) throws -> LaunchAtLoginSnapshot
    private let onPreviewPeek: @MainActor () -> Void
    private let onRunMediaSelfTest: @MainActor () async -> Bool

    init(
        settings: SettingsStore,
        viewModel: IslandViewModel,
        initialLaunchAtLogin: LaunchAtLoginSnapshot,
        systemHapticsDisabled: Bool,
        onToggleLaunchAtLogin: @escaping @MainActor (Bool) throws -> LaunchAtLoginSnapshot,
        onPreviewPeek: @escaping @MainActor () -> Void,
        onRunMediaSelfTest: @escaping @MainActor () async -> Bool
    ) {
        self.settings = settings
        self.viewModel = viewModel
        self._launchAtLoginEnabled = State(initialValue: initialLaunchAtLogin.isEnabled)
        self._launchAtLoginStatus = State(initialValue: initialLaunchAtLogin.statusLabel)
        self._claudeHooksInstalled = State(initialValue: AgentHookConfigManager.isInstalled(at: AgentHookConfigManager.defaultClaudeSettingsURL))
        self._codexHooksInstalled = State(initialValue: AgentHookConfigManager.isInstalled(at: AgentHookConfigManager.defaultCodexHooksURL))
        self.systemHapticsDisabled = systemHapticsDisabled
        self.onToggleLaunchAtLogin = onToggleLaunchAtLogin
        self.onPreviewPeek = onPreviewPeek
        self.onRunMediaSelfTest = onRunMediaSelfTest
    }

    var body: some View {
        Form {
            Section("Coding Agents") {
                Toggle("Enable Coding Agents listener", isOn: $settings.enableCodingAgents)

                HStack {
                    Text("Loopback listener")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(settings.enableCodingAgents ? viewModel.agentListenerHealth.label : "Off (not allocated)")
                        .foregroundStyle(.secondary)
                }
                .font(.caption)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Claude Code hooks")
                        Text(claudeHooksInstalled ? "Installed in ~/.claude/settings.json" : "Not installed")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if claudeHooksInstalled {
                        Button("Uninstall") {
                            uninstallHooks(for: .claudeCode)
                        }
                    } else {
                        Button("Install") {
                            installHooks(for: .claudeCode)
                        }
                    }
                }

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Codex hooks (optional)")
                        Text(codexHooksInstalled ? "Installed in ~/.codex/hooks.json — trust via /hooks" : "Not installed (~/.codex/hooks.json)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if codexHooksInstalled {
                        Button("Uninstall") {
                            uninstallHooks(for: .codex)
                        }
                    } else {
                        Button("Install") {
                            installHooks(for: .codex)
                        }
                    }
                }

                if let hooksStatusMessage {
                    Text(hooksStatusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Power & Devices") {
                Toggle("Enable battery, charging & Bluetooth audio notices", isOn: $settings.enablePowerAndDevices)
                Toggle("Show volume change peek", isOn: $settings.showVolumePeek)
                    .disabled(!settings.enablePowerAndDevices)

                HStack {
                    Text("Battery status")
                        .foregroundStyle(.secondary)
                    Spacer()
                    if !settings.enablePowerAndDevices {
                        Text("Off (not allocated)")
                            .foregroundStyle(.secondary)
                    } else if let batt = viewModel.battery {
                        Text("\(batt.percentage)% · \(batt.isCharging ? "Charging" : (batt.isOnACPower ? "AC Power" : "Battery"))")
                            .foregroundStyle(.secondary)
                    } else {
                        Text("No internal battery")
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.caption)
            }

            Section("Now Playing") {
                Toggle("Enable Now Playing", isOn: $settings.enableNowPlaying)
                Toggle("Peek briefly on track change", isOn: $settings.peekOnTrackChange)
                    .disabled(!settings.enableNowPlaying)

                HStack {
                    Text("Adapter status")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(settings.enableNowPlaying ? viewModel.mediaProviderHealth.label : "Off (not allocated)")
                        .foregroundStyle(.secondary)
                }
                .font(.caption)

                HStack {
                    Text(mediaTestStatus ?? "Verify mediaremote-adapter on this Mac")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(isTestingMedia ? "Testing…" : "Test Adapter") {
                        isTestingMedia = true
                        mediaTestStatus = nil
                        Task {
                            let ok = await onRunMediaSelfTest()
                            isTestingMedia = false
                            mediaTestStatus = ok ? "Adapter test passed (exit 0)" : "Adapter test failed"
                        }
                    }
                    .disabled(isTestingMedia)
                }
            }

            Section("Extras (Off by Default)") {
                Toggle("Line-synced lyrics (LRCLIB)", isOn: $settings.enableLyrics)
                if settings.enableLyrics {
                    Text("Fetches once per track and caches locally. Sends track metadata only.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Toggle("Weather (Open-Meteo)", isOn: $settings.enableWeather)
                if settings.enableWeather {
                    Toggle("Use current location", isOn: $settings.weatherUseCurrentLocation)
                    if !settings.weatherUseCurrentLocation {
                        TextField("City (e.g. Colombo, London)", text: $settings.weatherCity)
                    }
                    Picker("Units", selection: $settings.weatherTemperatureUnit) {
                        ForEach(TemperatureUnit.allCases) { unit in
                            Text(unit.label).tag(unit)
                        }
                    }
                    HStack {
                        Text("Weather status")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(viewModel.weatherStatus.statusLine)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .font(.caption)
                }

                Toggle("Rounded bottom screen corners", isOn: $settings.enableRoundedBottomCorners)
                if settings.enableRoundedBottomCorners {
                    HStack {
                        Text("Corner radius")
                        Spacer()
                        Slider(
                            value: Binding(
                                get: { Double(settings.bottomCornerRadius) },
                                set: { settings.bottomCornerRadius = Int($0.rounded()) }
                            ),
                            in: 8...20,
                            step: 1
                        )
                        .frame(width: 150)
                        Text("\(settings.bottomCornerRadius) pt")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .trailing)
                    }
                }

                HStack {
                    Text("Focus status")
                    Spacer()
                    Text("Unavailable (needs Apple provisioning profile)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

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

                Toggle("Match active app colors & icon", isOn: $settings.matchActiveAppAppearance)
                    .help("Adapts island accent colors and replaces the header icon with the active app's native icon (e.g. Spotify, Music, Safari).")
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
        .frame(width: 480, height: 560)
    }

    private func installHooks(for agent: CodingAgentKind) {
        let url = (agent == .claudeCode)
            ? AgentHookConfigManager.defaultClaudeSettingsURL
            : AgentHookConfigManager.defaultCodexHooksURL
        let events = (agent == .claudeCode)
            ? AgentHookConfigManager.claudeEvents
            : AgentHookConfigManager.codexEvents

        do {
            let result = try AgentHookConfigManager.installHooks(configURL: url, events: events, agent: agent)
            refreshHookStates()
            if let backup = result.backupURL {
                hooksStatusMessage = "Installed \(agent.displayName) hooks (backup: \(backup.lastPathComponent))"
            } else {
                hooksStatusMessage = "Installed \(agent.displayName) hooks in \(url.lastPathComponent)"
            }
        } catch {
            hooksStatusMessage = "Install failed: \(error.localizedDescription)"
        }
    }

    private func uninstallHooks(for agent: CodingAgentKind) {
        let url = (agent == .claudeCode)
            ? AgentHookConfigManager.defaultClaudeSettingsURL
            : AgentHookConfigManager.defaultCodexHooksURL
        let otherURL = (agent == .claudeCode)
            ? AgentHookConfigManager.defaultCodexHooksURL
            : AgentHookConfigManager.defaultClaudeSettingsURL
        let removeHelper = !AgentHookConfigManager.isInstalled(at: otherURL)

        do {
            _ = try AgentHookConfigManager.uninstallHooks(configURL: url, removeHelperScriptIfUnused: removeHelper)
            refreshHookStates()
            hooksStatusMessage = "Removed Perch hooks from \(url.lastPathComponent)"
        } catch {
            hooksStatusMessage = "Uninstall failed: \(error.localizedDescription)"
        }
    }

    private func refreshHookStates() {
        claudeHooksInstalled = AgentHookConfigManager.isInstalled(at: AgentHookConfigManager.defaultClaudeSettingsURL)
        codexHooksInstalled = AgentHookConfigManager.isInstalled(at: AgentHookConfigManager.defaultCodexHooksURL)
    }
}
