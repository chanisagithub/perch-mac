import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Dedicated Settings section for configuring ambient Notification Glow rules,
/// per-app colors, animation style, intensity, and Accessibility permission.
struct NotificationGlowSettingsSection: View {
    @Bindable var settings: SettingsStore
    @Bindable var viewModel: IslandViewModel
    let onPreviewGlow: @MainActor (String?, String?, GlowRGBColor?) -> Void
    let onClearGlow: @MainActor () -> Void
    let onRecheckPermission: @MainActor () -> Void

    @State private var suggestedInstalledApps: [InstalledAppDescriptor] = []
    @State private var appIcons: [String: NSImage] = [:]
    @State private var autoColors: [String: GlowRGBColor] = [:]
    @State private var hasLoadedSuggestions: Bool = false

    private let durationChoices: [Int] = [3, 5, 8, 12]

    private var availableSuggestions: [InstalledAppDescriptor] {
        let existingIDs = Set(settings.watchedNotificationApps.map { $0.bundleIdentifier.lowercased() })
        return suggestedInstalledApps.filter { !existingIDs.contains($0.bundleIdentifier.lowercased()) }
    }

    var body: some View {
        Section("Notification Glow") {
            Toggle("Enable Notification Glow", isOn: $settings.enableNotificationGlow)
                .help("Subtly illuminates the MacBook notch contour with an app's color when a notification arrives.")

            statusRow

            if settings.enableNotificationGlow && viewModel.notificationGlowHealth.needsPermission {
                permissionGuidanceRow
            }

            if settings.enableNotificationGlow {
                Picker("Glow for", selection: $settings.notificationGlowScope) {
                    ForEach(NotificationGlowScope.allCases) { scope in
                        Text(scope.title).tag(scope)
                    }
                }

                watchedAppsBlock

                Picker("Glow style", selection: $settings.notificationGlowStyle) {
                    ForEach(NotificationGlowStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                .pickerStyle(.segmented)

                Text(settings.notificationGlowStyle.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Picker("Intensity", selection: $settings.notificationGlowIntensity) {
                    ForEach(NotificationGlowIntensity.allCases) { level in
                        Text(level.title).tag(level)
                    }
                }
                .pickerStyle(.segmented)

                Picker("Pulse duration", selection: $settings.notificationGlowDurationSeconds) {
                    ForEach(durationChoices, id: \.self) { seconds in
                        Text("\(seconds) seconds").tag(seconds)
                    }
                }

                Toggle("Keep subtle glow until app is opened", isOn: $settings.notificationGlowKeepUntilOpened)
                if settings.notificationGlowKeepUntilOpened {
                    Text("Settles into a calm, zero-CPU rim light after the initial pulse and auto-clears the moment you switch to that app.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Toggle("Haptic tap on notification glow", isOn: $settings.notificationGlowHaptic)
                    .disabled(!settings.enableHaptics)
            }

            HStack {
                Text("Test the ambient notch glow live")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if viewModel.hasActiveNotificationGlow {
                    Button("Clear") {
                        onClearGlow()
                    }
                    .buttonStyle(.glass)
                }
                Button("Preview Glow") {
                    onPreviewGlow(nil, nil, nil)
                }
                .buttonStyle(.glass)
            }
        }
        .task {
            await loadSuggestionsAndMetadata()
        }
        .onChange(of: settings.watchedNotificationApps) { _, apps in
            Task {
                await hydrateMetadata(for: apps)
            }
        }
    }

    // MARK: - Status & Permission

    private var statusRow: some View {
        let health = settings.enableNotificationGlow ? viewModel.notificationGlowHealth : .stopped
        let dotColor: Color = {
            switch health {
            case .watching:
                return IslandTheme.accentMint
            case .waitingForPermission:
                return IslandTheme.accentAmber
            case .failed:
                return IslandTheme.accentCoral
            case .stopped, .notificationCenterUnavailable:
                return Color.secondary.opacity(0.6)
            }
        }()

        return HStack(spacing: 6) {
            Text("Monitor status")
                .foregroundStyle(.secondary)
            Spacer()
            Circle()
                .fill(dotColor)
                .frame(width: 6.5, height: 6.5)
            Text(health.label)
                .foregroundStyle(.secondary)
        }
        .font(.caption)
    }

    private var permissionGuidanceRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Grant Accessibility access so Perch can detect when a watched app posts a notification banner. Perch reads only the app name — message contents are never logged or stored.")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Button("Grant Accessibility Access") {
                    _ = NotificationCenterObserver.requestAccessibilityPermissionPrompt()
                    NotificationCenterObserver.openAccessibilitySettings()
                }
                .buttonStyle(.glass)

                Button("Re-check") {
                    onRecheckPermission()
                }
                .buttonStyle(.glass)
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: - Watched Apps List & Picker

    @ViewBuilder
    private var watchedAppsBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(settings.notificationGlowScope == .selectedApps ? "Watched apps" : "App rules (custom colors & mutes)")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Button("Choose App…") {
                    presentApplicationPicker()
                }
                .buttonStyle(.glass)
                .controlSize(.small)
            }

            if settings.watchedNotificationApps.isEmpty {
                Text(
                    settings.notificationGlowScope == .selectedApps
                        ? "Add one or more apps below to trigger a subtle notch glow when they notify you."
                        : "All apps will glow using their matched brand or icon color. Add an app here to override its color or mute it."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 6) {
                    ForEach(settings.watchedNotificationApps) { app in
                        watchedAppRow(app)
                    }
                }
            }

            if !availableSuggestions.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Quick add installed apps")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(availableSuggestions) { suggestion in
                                Button {
                                    let entry = WatchedNotificationApp(
                                        bundleIdentifier: suggestion.bundleIdentifier,
                                        displayName: suggestion.displayName
                                    )
                                    settings.addWatchedNotificationApp(entry)
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "plus")
                                            .font(.system(size: 9, weight: .bold))
                                        Text(suggestion.displayName)
                                            .font(.caption)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3.5)
                                }
                                .buttonStyle(.glass)
                                .controlSize(.small)
                            }
                        }
                        .padding(.vertical, 1)
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func watchedAppRow(_ app: WatchedNotificationApp) -> some View {
        let key = app.bundleIdentifier.lowercased()
        let effectiveColor = app.customColor ?? autoColors[key] ?? GlowRGBColor(palette: AppAppearanceResolver.palette(forBundleIdentifier: app.bundleIdentifier))

        let colorBinding = Binding<Color>(
            get: { effectiveColor.swiftUIColor },
            set: { newColor in
                let nsColor = NSColor(newColor)
                settings.setWatchedNotificationAppColor(
                    bundleIdentifier: app.bundleIdentifier,
                    customColor: GlowRGBColor(nsColor: nsColor)
                )
            }
        )

        let enabledBinding = Binding<Bool>(
            get: { app.isEnabled },
            set: { newValue in
                settings.setWatchedNotificationAppEnabled(
                    bundleIdentifier: app.bundleIdentifier,
                    isEnabled: newValue
                )
            }
        )

        return HStack(spacing: 8) {
            if let icon = appIcons[key] {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 20, height: 20)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .opacity(app.isEnabled ? 1.0 : 0.45)
            } else {
                Image(systemName: "app.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(effectiveColor.swiftUIColor)
                    .frame(width: 20, height: 20)
                    .opacity(app.isEnabled ? 1.0 : 0.45)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(app.displayName)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(app.isEnabled ? .primary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Text(app.customColor != nil ? "Custom color" : "Auto color")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 4)

            if app.customColor != nil {
                Button("Auto") {
                    settings.setWatchedNotificationAppColor(bundleIdentifier: app.bundleIdentifier, customColor: nil)
                }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .help("Reset to automatic app color")
            }

            ColorPicker("", selection: colorBinding, supportsOpacity: false)
                .labelsHidden()
                .frame(width: 24)
                .help("Customize glow color for \(app.displayName)")

            Button {
                onPreviewGlow(app.bundleIdentifier, app.displayName, app.customColor)
            } label: {
                Image(systemName: "sparkles")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(effectiveColor.swiftUIColor)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help("Preview \(app.displayName) glow on the notch")

            Toggle("", isOn: enabledBinding)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .help(app.isEnabled ? "Disable glow for \(app.displayName)" : "Enable glow for \(app.displayName)")

            Button {
                settings.removeWatchedNotificationApp(bundleIdentifier: app.bundleIdentifier)
            } label: {
                Image(systemName: "minus.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Remove \(app.displayName)")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            Color.primary.opacity(0.045),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
    }

    // MARK: - App Picker & Lazy Metadata Hydration

    private func presentApplicationPicker() {
        let panel = NSOpenPanel()
        panel.title = "Choose Applications for Notification Glow"
        panel.prompt = "Add"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)

        if panel.runModal() == .OK {
            for url in panel.urls {
                if let descriptor = InstalledAppsCatalog.descriptor(forAppURL: url) {
                    settings.addWatchedNotificationApp(
                        WatchedNotificationApp(
                            bundleIdentifier: descriptor.bundleIdentifier,
                            displayName: descriptor.displayName
                        )
                    )
                }
            }
        }
    }

    private func loadSuggestionsAndMetadata() async {
        if !hasLoadedSuggestions {
            hasLoadedSuggestions = true
            let detected = await Task.detached(priority: .utility) {
                InstalledAppsCatalog.installedSuggestedApps()
            }.value
            suggestedInstalledApps = detected
        }
        await hydrateMetadata(for: settings.watchedNotificationApps)
    }

    private func hydrateMetadata(for apps: [WatchedNotificationApp]) async {
        for app in apps {
            let key = app.bundleIdentifier.lowercased()
            if appIcons[key] == nil,
               let cgIcon = await AppIconResolver.shared.icon(forBundleIdentifier: app.bundleIdentifier) {
                appIcons[key] = NSImage(cgImage: cgIcon, size: NSSize(width: cgIcon.width, height: cgIcon.height))
            }
            if autoColors[key] == nil {
                let rgb = await AppIconResolver.shared.glowColor(forBundleIdentifier: app.bundleIdentifier)
                autoColors[key] = GlowRGBColor(rgb: rgb)
            }
        }
    }
}
