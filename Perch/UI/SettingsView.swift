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
    private let onPreviewNotificationGlow: @MainActor (String?, String?, GlowRGBColor?) -> Void
    private let onClearNotificationGlow: @MainActor () -> Void
    private let onRecheckNotificationPermission: @MainActor () -> Void
    private let onSendViaAirDrop: @MainActor () -> Void
    private let onClearShelf: @MainActor () -> Void
    private let onOpenOnboarding: @MainActor () -> Void
    private let onRunMediaSelfTest: @MainActor () async -> Bool

    private let shelfExpiryChoices: [Int] = [1, 6, 12, 24, 48]

    init(
        settings: SettingsStore,
        viewModel: IslandViewModel,
        initialLaunchAtLogin: LaunchAtLoginSnapshot,
        systemHapticsDisabled: Bool,
        onToggleLaunchAtLogin: @escaping @MainActor (Bool) throws -> LaunchAtLoginSnapshot,
        onPreviewPeek: @escaping @MainActor () -> Void,
        onPreviewNotificationGlow: @escaping @MainActor (String?, String?, GlowRGBColor?) -> Void = { _, _, _ in },
        onClearNotificationGlow: @escaping @MainActor () -> Void = {},
        onRecheckNotificationPermission: @escaping @MainActor () -> Void = {},
        onSendViaAirDrop: @escaping @MainActor () -> Void = {},
        onClearShelf: @escaping @MainActor () -> Void = {},
        onOpenOnboarding: @escaping @MainActor () -> Void = {},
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
        self.onPreviewNotificationGlow = onPreviewNotificationGlow
        self.onClearNotificationGlow = onClearNotificationGlow
        self.onRecheckNotificationPermission = onRecheckNotificationPermission
        self.onSendViaAirDrop = onSendViaAirDrop
        self.onClearShelf = onClearShelf
        self.onOpenOnboarding = onOpenOnboarding
        self.onRunMediaSelfTest = onRunMediaSelfTest
    }

    var body: some View {
        let usesGlass = viewModel.usesLiquidGlass
        let activePalette = viewModel.activeAppPalette

        VStack(spacing: 0) {
            settingsHeaderBanner(usesGlass: usesGlass, palette: activePalette)
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 6)

            Form {
                Section("Appearance") {
                    Picker("Notch style", selection: $settings.islandStylePreference) {
                        ForEach(IslandStylePreference.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }

                    Text(settings.islandStylePreference.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Toggle("Liquid Glass appearance", isOn: $settings.enableLiquidGlass)
                        .help("Applies native macOS Liquid Glass & frosted glassmorphism across the island and Settings. Automatically respects macOS Reduce transparency.")

                    if settings.enableLiquidGlass && viewModel.reduceTransparency {
                        Text("macOS Reduce transparency is currently enabled in System Settings → Accessibility.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Toggle("Match active app colors & icon", isOn: $settings.matchActiveAppAppearance)
                        .help("Adapts island accent colors and replaces the header icon with the active app's native icon (e.g. Spotify, Music, Safari).")
                }

                Section("AirDrop & Shelf") {
                    Toggle("Enable AirDrop drop zone & shelf", isOn: $settings.enableAirDropZone)
                        .help("Drag files, folders, links, text, or images to the island to AirDrop or hold temporarily on the Shelf.")

                    HStack {
                        Text("Drag detector")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(settings.enableAirDropZone ? viewModel.dropZoneHealth.label : "Off (not allocated)")
                            .foregroundStyle(.secondary)
                    }
                    .font(.caption)

                    if settings.enableAirDropZone {
                        Picker("Show drop targets", selection: $settings.dropZoneTriggerMode) {
                            ForEach(DropZoneTriggerMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }

                        Text(settings.dropZoneTriggerMode.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Picker("Shelf auto-expiry", selection: $settings.shelfExpiryHours) {
                            ForEach(shelfExpiryChoices, id: \.self) { hours in
                                Text(hours == 1 ? "1 hour" : "\(hours) hours").tag(hours)
                            }
                        }
                    }

                    HStack {
                        Text("Uses macOS AirDrop picker (no recipient preselection)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if !viewModel.shelfItems.isEmpty {
                            Button("Clear Shelf (\(viewModel.shelfItems.count))") {
                                onClearShelf()
                            }
                            .buttonStyle(.glass)
                        }
                        Button("Send via AirDrop…") {
                            onSendViaAirDrop()
                        }
                        .buttonStyle(.glass)
                    }
                }

                NotificationGlowSettingsSection(
                    settings: settings,
                    viewModel: viewModel,
                    onPreviewGlow: onPreviewNotificationGlow,
                    onClearGlow: onClearNotificationGlow,
                    onRecheckPermission: onRecheckNotificationPermission
                )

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
                        .buttonStyle(.glass)
                    } else {
                        Button("Install") {
                            installHooks(for: .claudeCode)
                        }
                        .buttonStyle(.glass)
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
                        .buttonStyle(.glass)
                    } else {
                        Button("Install") {
                            installHooks(for: .codex)
                        }
                        .buttonStyle(.glass)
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
                    .buttonStyle(.glass)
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
                Toggle("Hide island & previews over full-screen apps", isOn: $settings.hideInFullScreenOnNotchless)
                    .help("Hides Perch, peeks, and hover previews whenever an app is full-screen on the active display.")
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

            Section("Shortcuts & Diagnostics") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Apple Shortcuts")
                        Text("Start Island Timer, Stop Island Timer, Show Island Message")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Open Shortcuts") {
                        if let url = URL(string: "shortcuts://") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(.glass)
                }

                HStack {
                    Text("Guided setup for Coding Agents & Notification Glow")
                    Spacer()
                    Button("Setup Walkthrough…") {
                        onOpenOnboarding()
                    }
                    .buttonStyle(.glass)
                }

                HStack {
                    Text("Test peek notification & haptic")
                    Spacer()
                    Button("Preview Peek") {
                        onPreviewPeek()
                    }
                    .buttonStyle(.glass)
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(usesGlass ? .hidden : .visible)
        }
        .frame(width: 500, height: 600)
        .background {
            if usesGlass {
                ZStack {
                    Rectangle().fill(.ultraThinMaterial)
                    LinearGradient(
                        colors: [activePalette.accent.opacity(0.08), Color.clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
                .ignoresSafeArea()
            }
        }
    }

    @ViewBuilder
    private func settingsHeaderBanner(usesGlass: Bool, palette: AppColorPalette) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let displaySubtitle: String = {
            guard let layout = viewModel.layout else { return "No active display" }
            return "\(layout.displayName) · \(layout.geometryModeLabel)"
        }()

        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(palette.accent.opacity(0.18))
                    if settings.matchActiveAppAppearance,
                       let activeIcon = activeBannerIcon {
                        Image(nsImage: activeIcon)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 24, height: 24)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    } else {
                        PerchLogoBadge(size: 20)
                    }
                }
                .frame(width: 38, height: 38)
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(palette.accent.opacity(0.28), lineWidth: 0.6)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Perch")
                        .font(.system(size: 14, weight: .semibold))
                    Text(displaySubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: 8)

                Button("Preview") {
                    onPreviewPeek()
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .help("Preview island peek & haptic feedback")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .modifier(SettingsBannerGlassModifier(usesGlass: usesGlass, tint: palette.accent, shape: shape))
        }
    }

    private var activeBannerIcon: NSImage? {
        switch viewModel.snapshot.activeEvent?.kind {
        case .nowPlaying:
            return viewModel.nowPlaying?.appIcon
        case .agent:
            return viewModel.activeAgentAppIcon
        default:
            return nil
        }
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

private struct SettingsBannerGlassModifier: ViewModifier {
    let usesGlass: Bool
    let tint: Color
    let shape: RoundedRectangle

    func body(content: Content) -> some View {
        if usesGlass {
            content
                .glassEffect(.regular.tint(tint.opacity(0.14)), in: shape)
                .overlay {
                    shape.strokeBorder(
                        IslandTheme.specularRimGradient(accent: tint, topOpacity: 0.28, bottomOpacity: 0.08),
                        lineWidth: 0.7
                    )
                }
        } else {
            content
                .background(.regularMaterial, in: shape)
                .overlay {
                    shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                }
        }
    }
}
