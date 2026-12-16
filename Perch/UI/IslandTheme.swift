import SwiftUI

/// Visual tokens for Perch, derived from `perch-icon.svg`.
enum IslandTheme {
    static let accentCoral = Color(red: 1.0, green: 0x7A / 255.0, blue: 0x45 / 255.0)
    static let accentAmber = Color(red: 1.0, green: 0.76, blue: 0.28)
    static let accentMint = Color(red: 0.30, green: 0.85, blue: 0.56)

    static let surfaceNotchBlack = Color.black
    static let surfaceObsidian = Color(red: 0x0E / 255.0, green: 0x0F / 255.0, blue: 0x13 / 255.0)
    static let surfaceCard = Color.white.opacity(0.06)
    static let surfaceCardStroke = Color.white.opacity(0.09)
    static let rimStroke = Color.white.opacity(0.12)

    /// Smoked obsidian tint applied to native macOS Liquid Glass shells so white text stays crisp
    /// on both Light and Dark desktop wallpapers while still refracting color from behind.
    static let glassShellTint = Color(red: 0.04, green: 0.045, blue: 0.065).opacity(0.62)
    static let glassPillNeutralTint = Color.white.opacity(0.06)
    static let glassButtonNeutralTint = Color.white.opacity(0.08)

    static let primaryText = Color.white
    static let secondaryText = Color.white.opacity(0.68)
    static let tertiaryText = Color.white.opacity(0.46)

    /// Bottom-lit specular rim for notch-attached shells: completely invisible at the top
    /// so the island merges seamlessly into the jet-black hardware bezel, lighting up cleanly
    /// across the lower curves and full bottom edge.
    static func notchBottomRimGradient(
        accent: Color? = nil,
        bottomOpacity: Double = 0.32
    ) -> LinearGradient {
        let glowColor = accent ?? Color.white
        return LinearGradient(
            stops: [
                .init(color: Color.clear, location: 0.0),
                .init(color: Color.clear, location: 0.28),
                .init(color: glowColor.opacity(bottomOpacity * 0.35), location: 0.65),
                .init(color: glowColor.opacity(bottomOpacity), location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// Directional specular border simulating light refracting across a Liquid Glass bevel.
    static func specularRimGradient(
        accent: Color? = nil,
        topOpacity: Double = 0.30,
        bottomOpacity: Double = 0.07
    ) -> LinearGradient {
        if let accent {
            return LinearGradient(
                colors: [
                    Color.white.opacity(topOpacity),
                    accent.opacity(min(0.45, topOpacity + 0.08)),
                    Color.white.opacity(bottomOpacity),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        return LinearGradient(
            colors: [
                Color.white.opacity(topOpacity),
                Color.white.opacity((topOpacity + bottomOpacity) * 0.45),
                Color.white.opacity(bottomOpacity),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static func accentColor(for priority: EventPriority) -> Color {
        switch priority {
        case .userAction:
            return accentCoral
        case .agentNeedsInput:
            return accentCoral
        case .deviceOrPower:
            return accentMint
        case .nowPlaying:
            return accentCoral
        case .agentActivity:
            return accentAmber
        case .idle:
            return secondaryText
        }
    }

    static func accentColor(for status: AgentSessionStatus) -> Color {
        switch status {
        case .needsInput:
            return accentCoral
        case .working:
            return accentAmber
        case .done:
            return accentMint
        }
    }
}

/// Vector silhouette of the Perch bird mark from `perch-icon.svg`.
struct PerchBirdMark: Shape {
    func path(in rect: CGRect) -> Path {
        // Original glyph coordinates: x in [17, 83] (w=66), y in [24, 80] (h=56)
        let scale = min(rect.width / 66.0, rect.height / 56.0)
        let offsetX = rect.midX - (50.0 * scale)
        let offsetY = rect.midY - (52.0 * scale)

        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: offsetX + x * scale, y: offsetY + y * scale)
        }

        var path = Path()
        // Bird body
        path.move(to: pt(33, 43))
        path.addCurve(to: pt(51, 24), control1: pt(33, 32), control2: pt(41, 24))
        path.addCurve(to: pt(69, 43), control1: pt(61, 24), control2: pt(69, 32))
        path.addCurve(to: pt(50, 62), control1: pt(69, 54), control2: pt(61, 62))
        path.addLine(to: pt(19, 62))
        path.addCurve(to: pt(33, 43), control1: pt(28, 58), control2: pt(33, 52))
        path.closeSubpath()

        // Eye cutout (filled using eoFill)
        let eyeOrigin = pt(53.4, 35.4)
        let eyeDiameter = 7.2 * scale
        path.addEllipse(in: CGRect(x: eyeOrigin.x, y: eyeOrigin.y, width: eyeDiameter, height: eyeDiameter))

        // Beak
        path.move(to: pt(67, 34))
        path.addLine(to: pt(82, 41))
        path.addLine(to: pt(68, 48))
        path.closeSubpath()

        return path
    }
}

/// Perch horizontal bar from `perch-icon.svg`.
struct PerchBarMark: Shape {
    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width / 66.0, rect.height / 56.0)
        let offsetX = rect.midX - (50.0 * scale)
        let offsetY = rect.midY - (52.0 * scale)

        let barRect = CGRect(
            x: offsetX + 17.0 * scale,
            y: offsetY + 67.0 * scale,
            width: 66.0 * scale,
            height: 13.0 * scale
        )
        return Path(roundedRect: barRect, cornerRadius: 6.5 * scale, style: .continuous)
    }
}

/// Crisp vector Perch emblem with coral bird and white perch bar.
struct PerchLogoBadge: View {
    var size: CGFloat = 16
    var monochrome: Bool = false

    var body: some View {
        ZStack {
            PerchBirdMark()
                .fill(monochrome ? Color.white.opacity(0.85) : IslandTheme.accentCoral, style: FillStyle(eoFill: true))
            PerchBarMark()
                .fill(monochrome ? Color.white.opacity(0.65) : Color.white)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Liquid Glass & Glassmorphism Surface Modifiers

extension View {
    /// Luminous glassmorphism inner card designed to sit cleanly inside a Liquid Glass shell
    /// without double-sampling backdrop blur. Falls back to matte dark card when Reduce Transparency
    /// or user preference disables Liquid Glass.
    @ViewBuilder
    func perchGlassCard(
        usesLiquidGlass: Bool,
        accent: Color? = nil,
        cornerRadius: CGFloat = 14
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        if usesLiquidGlass {
            self
                .background {
                    ZStack {
                        // Soft translucent glass lift inside the smoked Liquid Glass shell.
                        Color.white.opacity(0.05)

                        // Gentle vertical glass depth (darker top, subtle lift below).
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.05),
                                Color.white.opacity(0.02),
                                Color.clear,
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )

                        // Full-width bottom-only active-app color wash (e.g. Spotify green along the bottom).
                        if let accent {
                            LinearGradient(
                                stops: [
                                    .init(color: accent.opacity(0.20), location: 0.0),
                                    .init(color: accent.opacity(0.07), location: 0.38),
                                    .init(color: Color.clear, location: 0.72),
                                    .init(color: Color.clear, location: 1.0),
                                ],
                                startPoint: .bottom,
                                endPoint: .top
                            )
                        }
                    }
                    .clipShape(shape)
                }
                .overlay {
                    shape.strokeBorder(
                        accent.map { accentColor in
                            LinearGradient(
                                stops: [
                                    .init(color: accentColor.opacity(0.36), location: 0.0),
                                    .init(color: Color.white.opacity(0.11), location: 0.45),
                                    .init(color: Color.white.opacity(0.14), location: 1.0),
                                ],
                                startPoint: .bottom,
                                endPoint: .top
                            )
                        } ?? IslandTheme.specularRimGradient(topOpacity: 0.18, bottomOpacity: 0.08),
                        lineWidth: 0.75
                    )
                }
        } else {
            self
                .background {
                    ZStack {
                        IslandTheme.surfaceCard
                        if let accent {
                            LinearGradient(
                                stops: [
                                    .init(color: accent.opacity(0.12), location: 0.0),
                                    .init(color: Color.clear, location: 0.65),
                                ],
                                startPoint: .bottom,
                                endPoint: .top
                            )
                        }
                    }
                    .clipShape(shape)
                }
                .overlay {
                    shape.strokeBorder(
                        accent.map { $0.opacity(0.24) } ?? IslandTheme.surfaceCardStroke,
                        lineWidth: 0.6
                    )
                }
        }
    }

    /// Native macOS Liquid Glass capsule badge (header app pill, weather, battery, status tags).
    @ViewBuilder
    func perchGlassPill(
        usesLiquidGlass: Bool,
        tint: Color? = nil,
        fallbackFill: Color = IslandTheme.surfaceCard,
        interactive: Bool = false
    ) -> some View {
        if usesLiquidGlass {
            let baseGlass: Glass = {
                let g = Glass.clear.tint(tint ?? IslandTheme.glassPillNeutralTint)
                return interactive ? g.interactive() : g
            }()

            self
                .glassEffect(baseGlass, in: Capsule())
                .overlay {
                    Capsule()
                        .strokeBorder(
                            IslandTheme.specularRimGradient(
                                accent: tint,
                                topOpacity: 0.22,
                                bottomOpacity: 0.05
                            ),
                            lineWidth: 0.5
                        )
                        .allowsHitTesting(false)
                }
                .contentShape(Capsule())
        } else {
            self
                .background(fallbackFill, in: Capsule())
                .contentShape(Capsule())
        }
    }

    /// Native macOS interactive Liquid Glass circular button (Pin, Settings, Transport, Dismiss).
    @ViewBuilder
    func perchGlassCircleButton(
        usesLiquidGlass: Bool,
        tint: Color? = nil,
        prominent: Bool = false,
        fallbackFill: Color = Color.white.opacity(0.08)
    ) -> some View {
        if usesLiquidGlass {
            let glass: Glass = prominent
                ? Glass.regular.tint(tint).interactive()
                : Glass.clear.tint(tint ?? IslandTheme.glassButtonNeutralTint).interactive()

            self
                .glassEffect(glass, in: Circle())
                .overlay {
                    Circle()
                        .strokeBorder(
                            IslandTheme.specularRimGradient(
                                accent: prominent ? nil : tint,
                                topOpacity: prominent ? 0.36 : 0.22,
                                bottomOpacity: 0.06
                            ),
                            lineWidth: 0.55
                        )
                        .allowsHitTesting(false)
                }
                .contentShape(Circle())
        } else {
            self
                .background(fallbackFill, in: Circle())
                .contentShape(Circle())
        }
    }
}

/// Shared iOS Dynamic Island spring motion curves for island presentation transitions.
enum IslandMotion {
    static func transitionAnimation(
        for presentation: IslandPresentationState,
        from previousPresentation: IslandPresentationState? = nil,
        reduceMotion: Bool
    ) -> Animation {
        if reduceMotion {
            return .easeOut(duration: 0.12)
        }
        // Returning from dropMode must settle cleanly within 200 ms.
        if previousPresentation == .dropMode && presentation != .dropMode {
            return .easeOut(duration: 0.15)
        }
        switch presentation {
        case .dropMode:
            return .spring(response: 0.26, dampingFraction: 0.80, blendDuration: 0.04)
        case .expanded:
            return .spring(response: 0.40, dampingFraction: 0.76, blendDuration: 0.08)
        case .peek:
            return .spring(response: 0.35, dampingFraction: 0.79, blendDuration: 0.06)
        case .compact, .hidden:
            return .spring(response: 0.30, dampingFraction: 0.86, blendDuration: 0.06)
        }
    }
}

/// Authentic iOS Dynamic Island optical content morph: softly blurs and scales content
/// toward the top bezel during compact ↔ peek ↔ expanded transitions, settling to zero
/// blur at rest (zero ongoing cost). Collapses to a crisp opacity fade when Reduce Motion is active.
struct DynamicIslandMorphTransition: Transition {
    let reduceMotion: Bool
    var anchor: UnitPoint = .top
    var scale: CGFloat = 0.92
    var blurRadius: CGFloat = 3.5

    func body(content: Content, phase: TransitionPhase) -> some View {
        let isIdentity = phase.isIdentity
        content
            .opacity(isIdentity ? 1.0 : 0.0)
            .scaleEffect(isIdentity || reduceMotion ? 1.0 : scale, anchor: anchor)
            .blur(radius: isIdentity || reduceMotion ? 0.0 : blurRadius)
    }
}

/// Lightweight tactile button style with subtle hover lift and spring press feedback.
/// Event-driven only (zero timers); collapses to instant response when Reduce Motion is active.
struct PerchInteractiveButtonStyle: ButtonStyle {
    let reduceMotion: Bool
    var hoverScale: CGFloat = 1.07
    var pressScale: CGFloat = 0.91

    func makeBody(configuration: Configuration) -> some View {
        InteractiveButtonBody(
            configuration: configuration,
            reduceMotion: reduceMotion,
            hoverScale: hoverScale,
            pressScale: pressScale
        )
    }

    private struct InteractiveButtonBody: View {
        let configuration: Configuration
        let reduceMotion: Bool
        let hoverScale: CGFloat
        let pressScale: CGFloat

        @State private var isHovering: Bool = false

        var body: some View {
            let scale: CGFloat = {
                if reduceMotion { return 1.0 }
                if configuration.isPressed { return pressScale }
                if isHovering { return hoverScale }
                return 1.0
            }()

            configuration.label
                .contentShape(Circle())
                .scaleEffect(scale)
                .brightness(configuration.isPressed ? -0.04 : (isHovering ? 0.05 : 0.0))
                .animation(
                    reduceMotion ? .none : .spring(response: 0.22, dampingFraction: 0.72),
                    value: configuration.isPressed
                )
                .animation(
                    reduceMotion ? .none : .spring(response: 0.25, dampingFraction: 0.78),
                    value: isHovering
                )
                .onHover { hovering in
                    isHovering = hovering
                }
        }
    }
}
