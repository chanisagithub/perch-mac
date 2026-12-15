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
        let hasActiveEvent = model.snapshot.activeEvent != nil
        let targetSize = resolvedSize(layout: layout, presentation: presentation, hasActiveEvent: hasActiveEvent)
        let topInset = layout.topInset(for: presentation)
        let isHidden = presentation == .hidden
        let hideVisualIdlePill = !layout.hasNotch && presentation == .compact && !hasActiveEvent && !model.showIdlePillOnNotchless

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
                .animation(transitionAnimation(for: presentation), value: hideVisualIdlePill)
                .animation(
                    model.reduceMotion ? .none : .easeInOut(duration: 0.32),
                    value: model.activeAppPalette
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
        let contentTransition: AnyTransition = model.reduceMotion
            ? .opacity
            : .opacity.combined(with: .scale(scale: 0.94, anchor: .top))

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
                    usesLiquidGlass: model.usesLiquidGlass,
                    showIdlePillOnNotchless: model.showIdlePillOnNotchless
                )
                .transition(.opacity)
            case .peek:
                PeekContentView(
                    layout: layout,
                    event: model.snapshot.activeEvent,
                    nowPlaying: model.nowPlaying,
                    volume: model.volume,
                    appPalette: model.activeAppPalette,
                    usesLiquidGlass: model.usesLiquidGlass,
                    reduceMotion: model.reduceMotion
                )
                .transition(contentTransition)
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
                    appPalette: model.activeAppPalette,
                    matchActiveAppAppearance: model.matchActiveAppAppearance,
                    usesLiquidGlass: model.usesLiquidGlass,
                    reduceMotion: model.reduceMotion,
                    activeAgentAppIcon: model.activeAgentAppIcon,
                    onTogglePin: { model.onTogglePin?() },
                    onOpenSettings: { model.onOpenSettings?() },
                    onDismissEvent: { id in model.onDismissEvent?(id) },
                    onMediaCommand: { command in model.onMediaCommand?(command) },
                    onDismissAgentSession: { id in model.onDismissAgentSession?(id) }
                )
                .transition(contentTransition)
            }
        }

        let usesGlass = model.usesLiquidGlass
        let customAccent: Color? = (model.matchActiveAppAppearance && model.activeAppPalette != .perchDefault)
            ? model.activeAppPalette.accent
            : nil
        let matteRimColor: Color = (customAccent != nil && presentation != .compact)
            ? model.activeAppPalette.subtleIslandRim
            : IslandTheme.rimStroke

        if layout.hasNotch {
            let flare: CGFloat = presentation == .expanded ? 14 : (presentation == .peek ? 10 : ScreenGeometryCalculator.notchTopFlareCompact)
            let radius: CGFloat = presentation == .expanded ? 24 : (presentation == .peek ? 15 : 10)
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

                // Top-anchored black notch blend so the physical camera bezel merges seamlessly
                // into the smoked Liquid Glass housing below when peeking or expanded.
                LinearGradient(
                    stops: [
                        .init(color: Color.black.opacity(0.92), location: 0.0),
                        .init(color: Color.black.opacity(0.56), location: presentation == .expanded ? 0.22 : 0.48),
                        .init(color: Color.black.opacity(0.14), location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .opacity(isGlassActive ? 1.0 : 0.0)

                RadialGradient(
                    colors: [(customAccent ?? .clear).opacity(0.16), Color.clear],
                    center: .topLeading,
                    startRadius: 8,
                    endRadius: presentation == .expanded ? 250 : 150
                )
                .opacity((isGlassActive && customAccent != nil) ? 1.0 : 0.0)

                content
            }
            .clipShape(shape)
            .glassEffect(shellGlass, in: shape)
            .overlay {
                shape.stroke(
                    usesGlass
                        ? AnyShapeStyle(
                            IslandTheme.specularRimGradient(
                                accent: customAccent,
                                topOpacity: isGlassActive ? 0.28 : 0.20,
                                bottomOpacity: isGlassActive ? 0.09 : 0.06
                            )
                        )
                        : AnyShapeStyle(matteRimColor),
                    lineWidth: isGlassActive ? 0.8 : 0.7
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

                RadialGradient(
                    colors: [(customAccent ?? .clear).opacity(presentation == .compact ? 0.14 : 0.18), Color.clear],
                    center: .topLeading,
                    startRadius: 4,
                    endRadius: presentation == .expanded ? 240 : 120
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
                            IslandTheme.specularRimGradient(
                                accent: isGlassActive ? customAccent : nil,
                                topOpacity: isGlassActive ? 0.30 : 0.22,
                                bottomOpacity: isGlassActive ? 0.09 : 0.06
                            )
                        )
                        : AnyShapeStyle(matteRimColor),
                    lineWidth: isGlassActive ? 0.8 : 0.7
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
        }
    }

    private func resolvedSize(
        layout: IslandScreenLayout,
        presentation: IslandPresentationState,
        hasActiveEvent: Bool
    ) -> CGSize {
        if presentation == .compact {
            return layout.compactSize(hasActiveEvent: hasActiveEvent)
        }
        return layout.size(for: presentation)
    }

    private func transitionAnimation(for presentation: IslandPresentationState) -> Animation {
        IslandMotion.transitionAnimation(for: presentation, reduceMotion: model.reduceMotion)
    }
}
