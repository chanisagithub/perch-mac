import SwiftUI

/// Fixed-size transparent canvas that animates the Perch island strictly inside the window bounds.
struct IslandRootView: View {
    @Bindable var model: IslandViewModel

    var body: some View {
        Group {
            if let layout = model.layout {
                islandCanvas(layout: layout)
                    .frame(
                        width: layout.windowFrame.width,
                        height: layout.windowFrame.height,
                        alignment: .top
                    )
            } else {
                Color.clear
            }
        }
        .background(Color.clear)
        // Force dark color scheme so native macOS Liquid Glass renders as smoked dark glass
        // with crisp white text legibility on both Light and Dark desktop wallpapers.
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private func islandCanvas(layout: IslandScreenLayout) -> some View {
        let presentation = model.snapshot.presentation
        let activeEvent = model.snapshot.activeEvent
        let hasActiveEvent = activeEvent != nil
        let targetSize = resolvedSize(layout: layout, presentation: presentation, activeEvent: activeEvent)
        let topInset = layout.topInset(for: presentation)
        let isHidden = presentation == .hidden
        let hasNotificationGlow = model.hasActiveNotificationGlow
        let hideVisualIdlePill = !layout.hasNotch && presentation == .compact && !hasActiveEvent && !hasNotificationGlow && !model.showIdlePillOnNotchless

        ZStack(alignment: .top) {
            Color.clear

            if !isHidden {
                islandSurface(
                    layout: layout,
                    presentation: presentation,
                    hasActiveEvent: hasActiveEvent,
                    hideVisualIdlePill: hideVisualIdlePill
                )
                .frame(width: targetSize.width, height: targetSize.height)
                .padding(.top, topInset)
                .offset(x: layout.anchorOffsetInWindow)
                .opacity(hideVisualIdlePill ? 0.01 : 1.0)
                .animation(transitionAnimation(for: presentation), value: presentation)
                .animation(transitionAnimation(for: presentation), value: hasActiveEvent)
                .animation(transitionAnimation(for: presentation), value: targetSize)
                .animation(transitionAnimation(for: presentation), value: hideVisualIdlePill)
                .animation(
                    model.reduceMotion ? .none : .easeInOut(duration: 0.32),
                    value: model.activeAppPalette
                )
                .animation(
                    model.reduceMotion ? .none : .easeInOut(duration: 0.38),
                    value: model.notificationGlow
                )
            }
        }
    }

    @ViewBuilder
    private func islandSurface(
        layout: IslandScreenLayout,
        presentation: IslandPresentationState,
        hasActiveEvent: Bool,
        hideVisualIdlePill: Bool
    ) -> some View {
        let morphTransition = DynamicIslandMorphTransition(reduceMotion: model.reduceMotion)

        let content = ZStack {
            switch presentation {
            case .hidden:
                EmptyView()
            case .compact:
                CompactContentView(
                    layout: layout,
                    activeEvent: model.snapshot.activeEvent,
                    nowPlaying: model.nowPlaying,
                    agentSessions: model.agentSessions,
                    appPalette: model.activeAppPalette,
                    matchActiveAppAppearance: model.matchActiveAppAppearance,
                    usesLiquidGlass: model.usesLiquidGlass,
                    showIdlePillOnNotchless: model.showIdlePillOnNotchless,
                    reduceMotion: model.reduceMotion,
                    isSuppressed: model.snapshot.isSuppressed
                )
                .transition(DynamicIslandMorphTransition(reduceMotion: model.reduceMotion, scale: 0.96, blurRadius: 2.0))
            case .peek:
                PeekContentView(
                    layout: layout,
                    event: model.snapshot.activeEvent,
                    nowPlaying: model.nowPlaying,
                    volume: model.volume,
                    appPalette: model.activeAppPalette,
                    matchActiveAppAppearance: model.matchActiveAppAppearance,
                    usesLiquidGlass: model.usesLiquidGlass,
                    reduceMotion: model.reduceMotion,
                    isSuppressed: model.snapshot.isSuppressed
                )
                .transition(morphTransition)
            case .expanded:
                ExpandedContentView(
                    layout: layout,
                    snapshot: model.snapshot,
                    nowPlaying: model.nowPlaying,
                    agentSessions: model.agentSessions,
                    battery: model.battery,
                    volume: model.volume,
                    activeLyric: model.activeLyric,
                    weatherStatus: model.weatherStatus,
                    temperatureUnit: model.temperatureUnit,
                    notificationGlow: model.notificationGlow,
                    notificationAppIcons: model.notificationAppIcons,
                    appPalette: model.activeAppPalette,
                    matchActiveAppAppearance: model.matchActiveAppAppearance,
                    usesLiquidGlass: model.usesLiquidGlass,
                    reduceMotion: model.reduceMotion,
                    activeAgentAppIcon: model.activeAgentAppIcon,
                    onTogglePin: { model.onTogglePin?() },
                    onOpenSettings: { model.onOpenSettings?() },
                    onDismissEvent: { id in model.onDismissEvent?(id) },
                    onMediaCommand: { command in model.onMediaCommand?(command) },
                    onDismissAgentSession: { id in model.onDismissAgentSession?(id) },
                    onOpenNotificationApp: { bundleID in model.onOpenNotificationApp?(bundleID) },
                    onDismissNotificationGlow: { bundleID in model.onDismissNotificationGlow?(bundleID) },
                    onClearAllNotificationGlows: { model.onClearAllNotificationGlows?() }
                )
                .transition(morphTransition)
            }
        }

        let usesGlass = model.usesLiquidGlass
        let notificationAccent: Color? = model.notificationGlow?.primary?.color.swiftUIColor
        let customAccent: Color? = (model.matchActiveAppAppearance && model.activeAppPalette != .perchDefault)
            ? model.activeAppPalette.accent
            : notificationAccent
        let matteRimColor: Color = (customAccent != nil && presentation != .compact)
            ? (model.activeAppPalette != .perchDefault ? model.activeAppPalette.subtleIslandRim : (notificationAccent?.opacity(0.24) ?? IslandTheme.rimStroke))
            : IslandTheme.rimStroke

        if layout.hasNotch {
            let flare: CGFloat = presentation == .expanded ? 14 : (presentation == .peek ? 10 : ScreenGeometryCalculator.notchTopFlareCompact)
            let radius: CGFloat = presentation == .expanded ? 24 : (presentation == .peek ? 11 : 10)
            let shape = NotchMergedShape(topFlare: flare, bottomRadius: radius)
            let showBorderAndShadow = presentation != .compact || hasActiveEvent
            let isGlassActive = usesGlass && presentation != .compact
            let shellGlass: Glass = isGlassActive ? .regular.tint(IslandTheme.glassShellTint) : .identity

            // Single unified view identity across compact <-> peek <-> expanded so SwiftUI smoothly
            // spring-morphs width, height, topFlare, bottomRadius, and glass transition without popping.
            ZStack {
                // Solid notch-black base visible in collapsed state (zero backdrop compositing at idle)
                // and when Liquid Glass is disabled or Reduce Transparency is active.
                IslandTheme.surfaceNotchBlack
                    .opacity(isGlassActive ? 0.0 : 1.0)

                // Jet-black top bezel merge: stays near-pure black across the entire top notch bar
                // so it never looks separated from the top screen bezel, fading smoothly into
                // smoked Liquid Glass toward the bottom.
                LinearGradient(
                    stops: [
                        .init(color: Color.black, location: 0.0),
                        .init(color: Color.black.opacity(presentation == .expanded ? 0.96 : 0.84), location: presentation == .expanded ? 0.26 : 0.28),
                        .init(color: Color.black.opacity(presentation == .expanded ? 0.55 : 0.45), location: presentation == .expanded ? 0.54 : 0.65),
                        .init(color: Color.black.opacity(0.16), location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .opacity(isGlassActive ? 1.0 : 0.0)

                // Full-width bottom-only active-app color glow (never climbs the left side or top bar).
                LinearGradient(
                    stops: [
                        .init(color: (customAccent ?? .clear).opacity(0.26), location: 0.0),
                        .init(color: (customAccent ?? .clear).opacity(0.10), location: 0.28),
                        .init(color: Color.clear, location: 0.56),
                        .init(color: Color.clear, location: 1.0),
                    ],
                    startPoint: .bottom,
                    endPoint: .top
                )
                .opacity((isGlassActive && customAccent != nil) ? 1.0 : 0.0)

                content
            }
            .clipShape(shape)
            .glassEffect(shellGlass, in: shape)
            .overlay {
                // Masks any top-edge specular hairline drawn by .glassEffect so the top of the
                // expanded island melts seamlessly into the jet-black display bezel.
                VStack(spacing: 0) {
                    LinearGradient(
                        stops: [
                            .init(color: Color.black, location: 0.0),
                            .init(color: Color.black.opacity(0.88), location: 0.35),
                            .init(color: Color.clear, location: 1.0),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: presentation == .expanded ? 18 : 6)
                    Spacer(minLength: 0)
                }
                .clipShape(shape)
                .opacity(isGlassActive ? 1.0 : 0.0)
                .allowsHitTesting(false)
            }
            .overlay {
                shape.stroke(
                    usesGlass
                        ? AnyShapeStyle(
                            IslandTheme.notchBottomRimGradient(
                                accent: customAccent,
                                bottomOpacity: isGlassActive ? 0.34 : 0.20
                            )
                        )
                        : AnyShapeStyle(matteRimColor),
                    lineWidth: isGlassActive ? 0.85 : 0.7
                )
                .opacity(showBorderAndShadow ? 1.0 : 0.0)
            }
            .shadow(
                color: showBorderAndShadow
                    ? Color.black.opacity(presentation == .expanded ? 0.48 : (presentation == .peek ? 0.34 : 0.42))
                    : .clear,
                radius: presentation == .expanded ? (isGlassActive ? 22 : 18) : (presentation == .peek ? 10 : 8),
                x: 0,
                y: presentation == .expanded ? (isGlassActive ? 10 : 8) : (presentation == .peek ? 4 : 3)
            )
            .background(alignment: .top) {
                if let glow = model.notificationGlow, !glow.isEmpty {
                    NotchGlowOverlay(
                        glow: glow,
                        hasNotch: true,
                        topFlare: flare,
                        bottomRadius: radius,
                        reduceMotion: model.reduceMotion,
                        isSuppressed: model.snapshot.isSuppressed,
                        layerPass: .ambientBloom
                    )
                    .transition(.opacity)
                }
            }
            .overlay(alignment: .top) {
                if let glow = model.notificationGlow, !glow.isEmpty {
                    NotchGlowOverlay(
                        glow: glow,
                        hasNotch: true,
                        topFlare: flare,
                        bottomRadius: radius,
                        reduceMotion: model.reduceMotion,
                        isSuppressed: model.snapshot.isSuppressed,
                        layerPass: .crispRim
                    )
                    .transition(.opacity)
                }
            }
        } else {
            let radius: CGFloat = presentation == .expanded ? 24 : (presentation == .peek ? 18 : 11)
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            let isGlassActive = usesGlass && !hideVisualIdlePill && (presentation != .compact || hasActiveEvent)
            let shellGlass: Glass = isGlassActive
                ? (presentation == .compact ? .clear.tint(IslandTheme.glassShellTint) : .regular.tint(IslandTheme.glassShellTint))
                : .identity

            // Single unified view identity across all notchless states for butter-smooth spring morphs.
            ZStack {
                (hideVisualIdlePill ? Color.black : IslandTheme.surfaceObsidian)
                    .opacity(isGlassActive ? 0.0 : 1.0)

                // Dark top-to-smoked-glass vertical blend + full-width bottom-only app glow.
                LinearGradient(
                    stops: [
                        .init(color: Color.black.opacity(0.88), location: 0.0),
                        .init(color: Color.black.opacity(0.42), location: 0.55),
                        .init(color: Color.black.opacity(0.14), location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .opacity(isGlassActive ? 1.0 : 0.0)

                LinearGradient(
                    stops: [
                        .init(color: (customAccent ?? .clear).opacity(presentation == .compact ? 0.20 : 0.26), location: 0.0),
                        .init(color: (customAccent ?? .clear).opacity(0.09), location: 0.30),
                        .init(color: Color.clear, location: 0.58),
                        .init(color: Color.clear, location: 1.0),
                    ],
                    startPoint: .bottom,
                    endPoint: .top
                )
                .opacity((isGlassActive && customAccent != nil) ? 1.0 : 0.0)

                content
            }
            .clipShape(shape)
            .glassEffect(shellGlass, in: shape)
            .overlay {
                shape.strokeBorder(
                    usesGlass
                        ? AnyShapeStyle(
                            IslandTheme.notchBottomRimGradient(
                                accent: isGlassActive ? customAccent : nil,
                                bottomOpacity: isGlassActive ? 0.34 : 0.20
                            )
                        )
                        : AnyShapeStyle(matteRimColor),
                    lineWidth: isGlassActive ? 0.85 : 0.7
                )
                .opacity(hideVisualIdlePill ? 0.0 : 1.0)
            }
            .shadow(
                color: hideVisualIdlePill
                    ? .clear
                    : Color.black.opacity(presentation == .expanded ? 0.45 : (isGlassActive ? 0.28 : 0.25)),
                radius: presentation == .expanded ? (isGlassActive ? 20 : 18) : (isGlassActive ? 8 : 6),
                x: 0,
                y: presentation == .expanded ? (isGlassActive ? 9 : 8) : (isGlassActive ? 3 : 2)
            )
            .background {
                if let glow = model.notificationGlow, !glow.isEmpty {
                    NotchGlowOverlay(
                        glow: glow,
                        hasNotch: false,
                        topFlare: 0,
                        bottomRadius: radius,
                        reduceMotion: model.reduceMotion,
                        isSuppressed: model.snapshot.isSuppressed,
                        layerPass: .ambientBloom
                    )
                    .transition(.opacity)
                }
            }
            .overlay {
                if let glow = model.notificationGlow, !glow.isEmpty {
                    NotchGlowOverlay(
                        glow: glow,
                        hasNotch: false,
                        topFlare: 0,
                        bottomRadius: radius,
                        reduceMotion: model.reduceMotion,
                        isSuppressed: model.snapshot.isSuppressed,
                        layerPass: .crispRim
                    )
                    .transition(.opacity)
                }
            }
        }
    }

    private func resolvedSize(
        layout: IslandScreenLayout,
        presentation: IslandPresentationState,
        activeEvent: IslandEvent?
    ) -> CGSize {
        switch presentation {
        case .compact:
            return layout.compactSize(hasActiveEvent: activeEvent != nil)
        case .peek:
            guard let event = activeEvent else {
                return layout.peekSize
            }
            let isNowPlaying: Bool
            if case .nowPlaying = event.kind, model.nowPlaying != nil {
                isNowPlaying = true
            } else {
                isNowPlaying = false
            }
            let isVolume = (event.id == PowerDevicesModule.volumeEventID && model.volume != nil)
            let secondary = event.kind.secondaryLabel ?? (isNowPlaying ? model.nowPlaying?.track.shortAppName : nil)
            return ScreenGeometryCalculator.contentAwarePeekSize(
                for: layout,
                primaryText: event.kind.primaryLabel,
                secondaryText: secondary,
                hasArtwork: isNowPlaying,
                isVolumePeek: isVolume
            )
        case .expanded, .hidden:
            return layout.size(for: presentation)
        }
    }

    private func transitionAnimation(for presentation: IslandPresentationState) -> Animation {
        IslandMotion.transitionAnimation(for: presentation, reduceMotion: model.reduceMotion)
    }
}
