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
        let content = Group {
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
                    showIdlePillOnNotchless: model.showIdlePillOnNotchless
                )
            case .peek:
                PeekContentView(
                    layout: layout,
                    event: model.snapshot.activeEvent,
                    nowPlaying: model.nowPlaying,
                    volume: model.volume,
                    appPalette: model.activeAppPalette
                )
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
                    activeAgentAppIcon: model.activeAgentAppIcon,
                    onTogglePin: { model.onTogglePin?() },
                    onOpenSettings: { model.onOpenSettings?() },
                    onDismissEvent: { id in model.onDismissEvent?(id) },
                    onMediaCommand: { command in model.onMediaCommand?(command) },
                    onDismissAgentSession: { id in model.onDismissAgentSession?(id) }
                )
            }
        }

        let rimColor: Color = (model.matchActiveAppAppearance && model.activeAppPalette != .perchDefault && presentation != .compact)
            ? model.activeAppPalette.subtleIslandRim
            : IslandTheme.rimStroke

        if layout.hasNotch {
            let flare: CGFloat = presentation == .expanded ? 14 : (presentation == .peek ? 10 : ScreenGeometryCalculator.notchTopFlareCompact)
            let radius: CGFloat = presentation == .expanded ? 24 : (presentation == .peek ? 15 : 10)
            let shape = NotchMergedShape(topFlare: flare, bottomRadius: radius)
            let showBorderAndShadow = presentation != .compact || hasActiveEvent

            ZStack {
                shape
                    .fill(IslandTheme.surfaceNotchBlack)
                    .overlay {
                        if showBorderAndShadow {
                            shape.stroke(rimColor, lineWidth: 0.7)
                        }
                    }
                    .shadow(
                        color: showBorderAndShadow ? Color.black.opacity(0.45) : .clear,
                        radius: presentation == .expanded ? 18 : 8,
                        x: 0,
                        y: presentation == .expanded ? 8 : 3
                    )

                content
                    .clipShape(shape)
            }
        } else {
            let radius: CGFloat = presentation == .expanded ? 24 : (presentation == .peek ? 18 : 11)
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

            ZStack {
                shape
                    .fill(hideVisualIdlePill ? Color.black : IslandTheme.surfaceObsidian)
                    .overlay {
                        if !hideVisualIdlePill {
                            shape.strokeBorder(rimColor, lineWidth: 0.7)
                        }
                    }
                    .shadow(
                        color: hideVisualIdlePill ? .clear : Color.black.opacity(presentation == .expanded ? 0.45 : 0.25),
                        radius: presentation == .expanded ? 18 : 6,
                        x: 0,
                        y: presentation == .expanded ? 8 : 2
                    )

                content
                    .clipShape(shape)
            }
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
        if model.reduceMotion {
            return .easeOut(duration: 0.14)
        }
        switch presentation {
        case .expanded:
            return .spring(response: 0.34, dampingFraction: 0.82, blendDuration: 0.08)
        case .peek:
            return .spring(response: 0.30, dampingFraction: 0.84, blendDuration: 0.06)
        case .compact, .hidden:
            return .spring(response: 0.28, dampingFraction: 0.88, blendDuration: 0.06)
        }
    }
}
