import AppKit
import SwiftUI

/// Ordered steps in Perch's short first-launch setup walkthrough.
enum OnboardingStep: Int, CaseIterable, Identifiable, Sendable {
    case welcome = 0
    case codingAgents = 1
    case notificationGlow = 2
    case ready = 3

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .welcome: "Welcome to Perch"
        case .codingAgents: "Coding Agents"
        case .notificationGlow: "Notification Glow"
        case .ready: "You're All Set"
        }
    }

    var shortLabel: String {
        switch self {
        case .welcome: "Welcome"
        case .codingAgents: "Agents"
        case .notificationGlow: "Glow"
        case .ready: "Ready"
        }
    }

    var symbolName: String {
        switch self {
        case .welcome: "bird.fill"
        case .codingAgents: "terminal.fill"
        case .notificationGlow: "bell.badge.fill"
        case .ready: "checkmark.seal.fill"
        }
    }

    var next: OnboardingStep? {
        OnboardingStep(rawValue: rawValue + 1)
    }

    var previous: OnboardingStep? {
        OnboardingStep(rawValue: rawValue - 1)
    }

    var isLast: Bool {
        self == .ready
    }
}

/// Short, optional first-launch walkthrough guiding users through Coding Agents hooks,
/// Notification Glow Accessibility access, Launch at Login, and Shortcuts actions.
struct OnboardingView: View {
    @Bindable var settings: SettingsStore
    @Bindable var viewModel: IslandViewModel

    @State private var step: OnboardingStep = .welcome
    @State private var claudeHooksInstalled: Bool
    @State private var codexHooksInstalled: Bool
    @State private var hooksStatusMessage: String?
    @State private var accessibilityGranted: Bool
    @State private var launchAtLoginEnabled: Bool
    @State private var launchAtLoginStatus: String
    @State private var launchAtLoginError: String?

    private let onToggleLaunchAtLogin: @MainActor (Bool) throws -> LaunchAtLoginSnapshot
    private let onPreviewPeek: @MainActor () -> Void
    private let onPreviewNotificationGlow: @MainActor () -> Void
    private let onRecheckNotificationPermission: @MainActor () -> Void
    private let onOpenSettings: @MainActor () -> Void
    private let onFinish: @MainActor () -> Void

    init(
        settings: SettingsStore,
        viewModel: IslandViewModel,
        initialLaunchAtLogin: LaunchAtLoginSnapshot,
        onToggleLaunchAtLogin: @escaping @MainActor (Bool) throws -> LaunchAtLoginSnapshot,
        onPreviewPeek: @escaping @MainActor () -> Void,
        onPreviewNotificationGlow: @escaping @MainActor () -> Void,
        onRecheckNotificationPermission: @escaping @MainActor () -> Void,
        onOpenSettings: @escaping @MainActor () -> Void,
        onFinish: @escaping @MainActor () -> Void
    ) {
        self.settings = settings
        self.viewModel = viewModel
        self._claudeHooksInstalled = State(initialValue: AgentHookConfigManager.isInstalled(at: AgentHookConfigManager.defaultClaudeSettingsURL))
        self._codexHooksInstalled = State(initialValue: AgentHookConfigManager.isInstalled(at: AgentHookConfigManager.defaultCodexHooksURL))
        self._accessibilityGranted = State(initialValue: NotificationCenterObserver.isAccessibilityTrusted())
        self._launchAtLoginEnabled = State(initialValue: initialLaunchAtLogin.isEnabled)
        self._launchAtLoginStatus = State(initialValue: initialLaunchAtLogin.statusLabel)
        self.onToggleLaunchAtLogin = onToggleLaunchAtLogin
        self.onPreviewPeek = onPreviewPeek
        self.onPreviewNotificationGlow = onPreviewNotificationGlow
        self.onRecheckNotificationPermission = onRecheckNotificationPermission
        self.onOpenSettings = onOpenSettings
        self.onFinish = onFinish
    }

    var body: some View {
        let usesGlass = viewModel.usesLiquidGlass

        VStack(spacing: 0) {
            stepHeader
                .padding(.horizontal, 24)
                .padding(.top, 18)
                .padding(.bottom, 14)

            Divider().opacity(0.35)

            ScrollView(.vertical, showsIndicators: false) {
                stepBody
                    .padding(.horizontal, 24)
                    .padding(.vertical, 18)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider().opacity(0.35)

            footerBar
                .padding(.horizontal, 24)
                .padding(.vertical, 14)
        }
        .frame(width: 520, height: 500)
        .background {
            if usesGlass {
                ZStack {
                    Rectangle().fill(.ultraThinMaterial)
                    LinearGradient(
                        colors: [IslandTheme.accentCoral.opacity(0.08), Color.clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
                .ignoresSafeArea()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshLiveStates()
        }
    }

    // MARK: - Header

    private var stepHeader: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(IslandTheme.accentCoral.opacity(0.18))
                    if step == .welcome {
                        PerchLogoBadge(size: 22)
                    } else {
                        Image(systemName: step.symbolName)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(IslandTheme.accentCoral)
                    }
                }
                .frame(width: 42, height: 42)
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(IslandTheme.accentCoral.opacity(0.30), lineWidth: 0.7)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(step.title)
                        .font(.system(size: 17, weight: .semibold))
                    Text("Step \(step.rawValue + 1) of \(OnboardingStep.allCases.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }

            HStack(spacing: 6) {
                ForEach(OnboardingStep.allCases) { candidate in
                    Button {
                        withAnimation(viewModel.reduceMotion ? .none : .easeOut(duration: 0.18)) {
                            step = candidate
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(candidate == step ? IslandTheme.accentCoral : Color.secondary.opacity(0.35))
                                .frame(width: 6, height: 6)
                            Text(candidate.shortLabel)
                                .font(.system(size: 11, weight: candidate == step ? .semibold : .regular))
                                .foregroundStyle(candidate == step ? .primary : .secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(
                            candidate == step ? IslandTheme.accentCoral.opacity(0.14) : Color.primary.opacity(0.04),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Step \(candidate.rawValue + 1): \(candidate.title)")
                }
            }
        }
    }

    // MARK: - Step Content

    @ViewBuilder
    private var stepBody: some View {
        switch step {
        case .welcome:
            welcomeStep
        case .codingAgents:
            codingAgentsStep
        case .notificationGlow:
            notificationGlowStep
        case .ready:
            readyStep
        }
    }

    private var welcomeStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Perch lives cleanly in your MacBook notch (or as a floating pill on external displays) with near-zero idle CPU and no extra permissions for core features.")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 8) {
                featureRow(
                    symbol: "waveform",
                    tint: IslandTheme.accentCoral,
                    title: "Now Playing",
                    detail: "Hover the notch for album art, playback controls, and scrubbing."
                )
                featureRow(
                    symbol: "dot.radiowaves.left.and.right",
                    tint: IslandTheme.accentCoral,
                    title: "AirDrop Drop Zone & Shelf",
                    detail: "Drag files, folders, links, or images toward the notch to AirDrop or hold temporarily."
                )
                featureRow(
                    symbol: "bolt.fill",
                    tint: IslandTheme.accentMint,
                    title: "Power, Devices & Shortcuts",
                    detail: "Charging and audio notices, plus Apple Shortcuts actions for timers and messages."
                )
            }

            HStack {
                Text("Try a live island peek right now:")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Preview Peek") {
                    onPreviewPeek()
                }
                .buttonStyle(.glass)
            }
            .padding(.top, 4)
        }
    }

    private var codingAgentsStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Track concurrent Claude Code and Codex sessions (working, needs input, done) directly from the notch. Perch listens strictly on 127.0.0.1 and reads project folder names only—never your prompts or code.")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Toggle("Enable Coding Agents listener", isOn: $settings.enableCodingAgents)

            VStack(spacing: 10) {
                hookInstallRow(
                    title: "Claude Code",
                    subtitle: claudeHooksInstalled
                        ? "Installed in ~/.claude/settings.json"
                        : "Adds non-blocking hooks to ~/.claude/settings.json (creates a backup first)",
                    isInstalled: claudeHooksInstalled
                ) {
                    if claudeHooksInstalled {
                        uninstallHooks(for: .claudeCode)
                    } else {
                        installHooks(for: .claudeCode)
                    }
                }

                hookInstallRow(
                    title: "Codex (optional)",
                    subtitle: codexHooksInstalled
                        ? "Installed in ~/.codex/hooks.json — approve once via /hooks"
                        : "Adds hooks to ~/.codex/hooks.json (approve once via /hooks inside Codex)",
                    isInstalled: codexHooksInstalled
                ) {
                    if codexHooksInstalled {
                        uninstallHooks(for: .codex)
                    } else {
                        installHooks(for: .codex)
                    }
                }
            }
            .disabled(!settings.enableCodingAgents)
            .opacity(settings.enableCodingAgents ? 1.0 : 0.55)

            if let hooksStatusMessage {
                Text(hooksStatusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var notificationGlowStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Notification Glow wraps your notch in the notifying app's color when a banner arrives. It is opt-in because macOS requires Accessibility access to observe Notification Center. Only app names are read in memory—notification text is never read or stored.")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Toggle("Enable Notification Glow", isOn: $settings.enableNotificationGlow)

            HStack(spacing: 10) {
                Circle()
                    .fill(accessibilityGranted ? IslandTheme.accentMint : IslandTheme.accentAmber)
                    .frame(width: 8, height: 8)

                VStack(alignment: .leading, spacing: 2) {
                    Text(accessibilityGranted ? "Accessibility access granted" : "Accessibility access not granted")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text(
                        accessibilityGranted
                            ? "Perch can watch incoming Notification Center banners."
                            : "Required only if you turn on Notification Glow."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                if !accessibilityGranted {
                    Button("Grant Access…") {
                        accessibilityGranted = NotificationCenterObserver.requestAccessibilityPermissionPrompt()
                        if !accessibilityGranted {
                            NotificationCenterObserver.openAccessibilitySettings()
                        }
                        onRecheckNotificationPermission()
                    }
                    .buttonStyle(.glass)
                }
            }
            .padding(12)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            HStack(spacing: 8) {
                Button("Open Accessibility Settings") {
                    NotificationCenterObserver.openAccessibilitySettings()
                }
                .buttonStyle(.glass)

                Button("Recheck") {
                    refreshLiveStates()
                    onRecheckNotificationPermission()
                }
                .buttonStyle(.glass)

                Spacer()

                Button("Preview Glow") {
                    onPreviewNotificationGlow()
                }
                .buttonStyle(.glass)
            }
        }
    }

    private var readyStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Everything is ready. You can adjust modules, display placement, or rerun this walkthrough anytime from the Perch menu bar icon.")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 6) {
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
                Text("Login item status: \(launchAtLoginStatus)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let launchAtLoginError {
                    Text(launchAtLoginError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            .padding(12)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(spacing: 8) {
                summaryRow(
                    title: "Coding Agents hooks",
                    status: (claudeHooksInstalled || codexHooksInstalled) ? "Installed" : "Skipped (optional)",
                    isActive: claudeHooksInstalled || codexHooksInstalled
                )
                summaryRow(
                    title: "Notification Glow",
                    status: settings.enableNotificationGlow
                        ? (accessibilityGranted ? "Enabled" : "Needs Accessibility")
                        : "Off (optional)",
                    isActive: settings.enableNotificationGlow && accessibilityGranted
                )
                summaryRow(
                    title: "Apple Shortcuts",
                    status: "Start Island Timer · Show Island Message",
                    isActive: true
                )
            }

            HStack {
                Button("Open Full Settings…") {
                    onOpenSettings()
                }
                .buttonStyle(.glass)
                Spacer()
            }
            .padding(.top, 2)
        }
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack {
            if let prev = step.previous {
                Button("Back") {
                    withAnimation(viewModel.reduceMotion ? .none : .easeOut(duration: 0.18)) {
                        step = prev
                    }
                }
                .buttonStyle(.glass)
            } else {
                Button("Skip") {
                    onFinish()
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }

            Spacer()

            if let next = step.next {
                Button("Continue") {
                    withAnimation(viewModel.reduceMotion ? .none : .easeOut(duration: 0.18)) {
                        step = next
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(IslandTheme.accentCoral)
                .keyboardShortcut(.defaultAction)
            } else {
                Button("Get Started") {
                    onFinish()
                }
                .buttonStyle(.borderedProminent)
                .tint(IslandTheme.accentCoral)
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    // MARK: - Helpers

    private func featureRow(symbol: String, tint: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private func hookInstallRow(
        title: String,
        subtitle: String,
        isInstalled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: isInstalled ? "checkmark.circle.fill" : "terminal.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isInstalled ? IslandTheme.accentMint : .secondary)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Button(isInstalled ? "Uninstall" : "Install", action: action)
                .buttonStyle(.glass)
        }
        .padding(11)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func summaryRow(title: String, status: String, isActive: Bool) -> some View {
        HStack {
            Circle()
                .fill(isActive ? IslandTheme.accentMint : Color.secondary.opacity(0.4))
                .frame(width: 7, height: 7)
            Text(title)
                .font(.system(size: 12.5, weight: .medium))
            Spacer()
            Text(status)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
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
            refreshLiveStates()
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
            refreshLiveStates()
            hooksStatusMessage = "Removed Perch hooks from \(url.lastPathComponent)"
        } catch {
            hooksStatusMessage = "Uninstall failed: \(error.localizedDescription)"
        }
    }

    private func refreshLiveStates() {
        claudeHooksInstalled = AgentHookConfigManager.isInstalled(at: AgentHookConfigManager.defaultClaudeSettingsURL)
        codexHooksInstalled = AgentHookConfigManager.isInstalled(at: AgentHookConfigManager.defaultCodexHooksURL)
        accessibilityGranted = NotificationCenterObserver.isAccessibilityTrusted()
    }
}
