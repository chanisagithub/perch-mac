import SwiftUI

/// Open contour path matching `NotchMergedShape`'s concave top flares, side walls,
/// bottom corners, and bottom edge — omitting the top display-bezel seam so edge lighting
/// hugs the physical MacBook notch without ever glowing across the top bezel line.
///
/// Supports drawing inside an expanded canvas via `horizontalInset` / `bottomInset` so wide
/// atmospheric blurs and the top-bezel fade mask never clip the bottom or side glow.
struct NotchGlowContourShape: Shape {
    var topFlare: CGFloat
    var bottomRadius: CGFloat
    var horizontalInset: CGFloat = 0
    var bottomInset: CGFloat = 0

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topFlare, bottomRadius) }
        set {
            topFlare = newValue.first
            bottomRadius = newValue.second
        }
    }

    func path(in bounds: CGRect) -> Path {
        let rect = CGRect(
            x: bounds.minX + horizontalInset,
            y: bounds.minY,
            width: max(0, bounds.width - horizontalInset * 2),
            height: max(0, bounds.height - bottomInset)
        )
        guard rect.width > 2, rect.height > 2 else { return Path() }

        let f = max(0, min(topFlare, rect.width * 0.14, rect.height * 0.45))
        let bodyWidth = max(0, rect.width - (f * 2))
        let r = max(0, min(bottomRadius, bodyWidth / 2.0, rect.height - f))

        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))

        // Top-left concave flare
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + f, y: rect.minY + f),
            control: CGPoint(x: rect.minX + f, y: rect.minY)
        )

        // Left wall
        path.addLine(to: CGPoint(x: rect.minX + f, y: rect.maxY - r))

        // Bottom-left rounded corner
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + f + r, y: rect.maxY),
            control: CGPoint(x: rect.minX + f, y: rect.maxY)
        )

        // Bottom edge
        path.addLine(to: CGPoint(x: rect.maxX - f - r, y: rect.maxY))

        // Bottom-right rounded corner
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - f, y: rect.maxY - r),
            control: CGPoint(x: rect.maxX - f, y: rect.maxY)
        )

        // Right wall
        path.addLine(to: CGPoint(x: rect.maxX - f, y: rect.minY + f))

        // Top-right concave flare
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.maxX - f, y: rect.minY)
        )

        return path
    }
}

/// Selects which optical pass of the notch glow to render so atmospheric outer bloom sits
/// behind the island surface (zero fogging over expanded content, clean outward bleed around
/// the black hardware notch) while the crisp luminous rim hugs the outer contour in front.
enum NotchGlowLayerPass: Equatable, Sendable {
    case ambientBloom
    case crispRim
}

/// Multi-layered ambient notch edge-glow renderer.
/// - Outsets the contour outside the physical dead-pixel MacBook notch cutout (`+1.5 pt` on
///   left, right, and bottom with concentric corner radii) so 100% of the glowing outline
///   renders on live Retina pixels hugging the exact notch silhouette.
/// - Expands its drawing canvas via negative padding (`±22 pt` H, `+30 pt` bottom) so wide blurs
///   and the 5 pt top-bezel merge mask never clip the glow and spring-morph in lockstep with
///   `NotchMergedShape`.
/// - Mounts a `TimelineView(.animation)` strictly while `.pulsing` with `.pulse`/`.halo` style
///   and `reduceMotion == false`. During `.lingering`, `.minimal`, or Reduce Motion, renders a
///   100% static vector glow with zero ongoing animation frames (0.0% idle CPU/GPU).
struct NotchGlowOverlay: View {
    let glow: NotificationGlowViewState
    let hasNotch: Bool
    let topFlare: CGFloat
    let bottomRadius: CGFloat
    let reduceMotion: Bool
    let isSuppressed: Bool
    let layerPass: NotchGlowLayerPass

    // Matches ScreenGeometryCalculator's window padding (24 pt H, 34 pt bottom) so wide blurs never clip.
    private let horizontalPad: CGFloat = 24
    private let bottomPad: CGFloat = 34
    private let notchOutset: CGFloat = 1.5
    private let pillOutset: CGFloat = 0.75

    var body: some View {
        if let primary = glow.primary, !isSuppressed {
            let shouldAnimate = (glow.phase == .pulsing) && !reduceMotion && (glow.style != .minimal)
            Group {
                if shouldAnimate {
                    TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: false)) { timeline in
                        let sample = animationSample(
                            at: timeline.date,
                            primary: primary,
                            style: glow.style,
                            intensity: glow.intensity
                        )
                        renderPass(
                            rgb: primary.color,
                            rimOpacity: sample.rimOpacity,
                            bloomOpacity: sample.bloomOpacity,
                            bloomRadius: sample.bloomRadius,
                            shimmerPosition: sample.shimmerPosition,
                            isLingering: false
                        )
                    }
                } else {
                    let isLingering = (glow.phase == .lingering)
                    renderPass(
                        rgb: primary.color,
                        rimOpacity: isLingering ? glow.intensity.lingerRimOpacity : glow.intensity.rimOpacity * 0.94,
                        bloomOpacity: isLingering ? glow.intensity.lingerBloomOpacity : glow.intensity.bloomOpacity * 0.90,
                        bloomRadius: isLingering ? max(8, glow.intensity.bloomRadius * 0.72) : glow.intensity.bloomRadius,
                        shimmerPosition: nil,
                        isLingering: isLingering
                    )
                }
            }
            .allowsHitTesting(false)
        }
    }

    // MARK: - Optical Layer Stack

    @ViewBuilder
    private func renderPass(
        rgb: GlowRGBColor,
        rimOpacity: Double,
        bloomOpacity: Double,
        bloomRadius: CGFloat,
        shimmerPosition: CGFloat?,
        isLingering: Bool
    ) -> some View {
        let baseColor = rgb.swiftUIColor
        // Subtle luminous filament lift toward white so the crisp edge reads clearly on both light & dark menu bars.
        let filamentColor = Color(
            red: min(1.0, rgb.red * 0.68 + 0.32),
            green: min(1.0, rgb.green * 0.68 + 0.32),
            blue: min(1.0, rgb.blue * 0.68 + 0.32)
        )

        if hasNotch {
            let contour = NotchGlowContourShape(
                topFlare: topFlare,
                bottomRadius: bottomRadius + notchOutset,
                horizontalInset: max(0, horizontalPad - notchOutset),
                bottomInset: max(0, bottomPad - notchOutset)
            )

            ZStack {
                switch layerPass {
                case .ambientBloom:
                    // Layer 1: Wide atmospheric aura radiating outward into the menu bar & wallpaper
                    contour
                        .stroke(
                            bloomBrush(
                                baseColor: baseColor,
                                opacity: bloomOpacity * 0.88,
                                shimmerPosition: shimmerPosition
                            ),
                            style: StrokeStyle(
                                lineWidth: isLingering ? 6.5 : 9.5,
                                lineCap: .round,
                                lineJoin: .round
                            )
                        )
                        .blur(radius: bloomRadius)
                        .offset(y: isLingering ? 1.5 : 2.0)

                    // Layer 2: Mid-field rich saturated corona hugging the sides & bottom curve
                    contour
                        .stroke(
                            bloomBrush(
                                baseColor: baseColor,
                                opacity: min(1.0, bloomOpacity * 1.05),
                                shimmerPosition: shimmerPosition
                            ),
                            style: StrokeStyle(
                                lineWidth: isLingering ? 3.8 : 5.4,
                                lineCap: .round,
                                lineJoin: .round
                            )
                        )
                        .blur(radius: isLingering ? 3.5 : 4.8)
                        .offset(y: 0.7)

                case .crispRim:
                    // Layer 3: Tight inner glow tube immediately outside the physical notch cutout
                    contour
                        .stroke(
                            baseColor.opacity(min(1.0, rimOpacity * 0.95)),
                            style: StrokeStyle(
                                lineWidth: isLingering ? 2.4 : 3.2,
                                lineCap: .round,
                                lineJoin: .round
                            )
                        )
                        .blur(radius: isLingering ? 1.4 : 1.9)

                    // Layer 4: Razor-crisp luminous filament outlining the exact notch silhouette
                    contour
                        .stroke(
                            notchedFilamentBrush(
                                baseColor: baseColor,
                                filamentColor: filamentColor,
                                opacity: rimOpacity,
                                shimmerPosition: shimmerPosition
                            ),
                            style: StrokeStyle(
                                lineWidth: isLingering ? 1.35 : 1.85,
                                lineCap: .round,
                                lineJoin: .round
                            )
                        )
                        .shadow(
                            color: baseColor.opacity(min(1.0, bloomOpacity * 0.80)),
                            radius: isLingering ? 3.5 : 6.0,
                            x: 0,
                            y: isLingering ? 1.0 : 2.0
                        )
                }
            }
            .mask {
                // Softly melts only the top 0–7 pt flare tips into the physical top display bezel,
                // and feathers the very bottom edge of the padded canvas so outer blur never shows a seam.
                VStack(spacing: 0) {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .white.opacity(0.24), location: 0.35),
                            .init(color: .white.opacity(0.82), location: 0.72),
                            .init(color: .white, location: 1.0),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 7)
                    Color.white
                    LinearGradient(
                        colors: [.white, .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 6)
                }
            }
            .padding(.horizontal, -horizontalPad)
            .padding(.bottom, -bottomPad)
        } else {
            let pillShape = RoundedRectangle(cornerRadius: bottomRadius + pillOutset, style: .continuous)

            ZStack {
                switch layerPass {
                case .ambientBloom:
                    pillShape
                        .stroke(baseColor.opacity(bloomOpacity * 0.84), lineWidth: isLingering ? 5.5 : 8.5)
                        .blur(radius: bloomRadius * 0.90)
                        .offset(y: isLingering ? 1.0 : 1.5)

                    pillShape
                        .stroke(baseColor.opacity(bloomOpacity * 0.96), lineWidth: isLingering ? 3.0 : 4.2)
                        .blur(radius: isLingering ? 2.8 : 3.8)

                case .crispRim:
                    pillShape
                        .stroke(baseColor.opacity(rimOpacity * 0.85), lineWidth: isLingering ? 1.8 : 2.4)
                        .blur(radius: 1.2)

                    pillShape
                        .strokeBorder(
                            pillFilamentBrush(
                                baseColor: baseColor,
                                filamentColor: filamentColor,
                                opacity: rimOpacity,
                                shimmerPosition: shimmerPosition
                            ),
                            lineWidth: isLingering ? 1.2 : 1.55
                        )
                        .shadow(
                            color: baseColor.opacity(bloomOpacity * 0.62),
                            radius: isLingering ? 4 : 6.5,
                            x: 0,
                            y: 1.5
                        )
                }
            }
            .padding(-pillOutset)
        }
    }

    // MARK: - Brushes

    private func bloomBrush(
        baseColor: Color,
        opacity: Double,
        shimmerPosition: CGFloat?
    ) -> AnyShapeStyle {
        if let shimmer = shimmerPosition {
            let p = min(max(shimmer, 0.08), 0.92)
            let leftEdge = max(0.0, p - 0.26)
            let rightEdge = min(1.0, p + 0.26)
            return AnyShapeStyle(
                LinearGradient(
                    stops: [
                        .init(color: baseColor.opacity(opacity * 0.55), location: 0.0),
                        .init(color: baseColor.opacity(opacity * 0.72), location: leftEdge),
                        .init(color: baseColor.opacity(min(1.0, opacity * 1.15)), location: p),
                        .init(color: baseColor.opacity(opacity * 0.72), location: rightEdge),
                        .init(color: baseColor.opacity(opacity * 0.55), location: 1.0),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
        }
        return AnyShapeStyle(baseColor.opacity(opacity))
    }

    private func notchedFilamentBrush(
        baseColor: Color,
        filamentColor: Color,
        opacity: Double,
        shimmerPosition: CGFloat?
    ) -> AnyShapeStyle {
        if let shimmer = shimmerPosition {
            let p = min(max(shimmer, 0.06), 0.94)
            let leftEdge = max(0.0, p - 0.20)
            let rightEdge = min(1.0, p + 0.20)
            return AnyShapeStyle(
                LinearGradient(
                    stops: [
                        .init(color: baseColor.opacity(opacity * 0.78), location: 0.0),
                        .init(color: filamentColor.opacity(opacity * 0.88), location: leftEdge),
                        .init(color: Color.white.opacity(min(1.0, opacity)), location: p),
                        .init(color: filamentColor.opacity(opacity * 0.88), location: rightEdge),
                        .init(color: baseColor.opacity(opacity * 0.78), location: 1.0),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
        }

        return AnyShapeStyle(
            LinearGradient(
                stops: [
                    .init(color: baseColor.opacity(opacity * 0.86), location: 0.0),
                    .init(color: filamentColor.opacity(opacity * 0.96), location: 0.55),
                    .init(color: filamentColor.opacity(opacity), location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private func pillFilamentBrush(
        baseColor: Color,
        filamentColor: Color,
        opacity: Double,
        shimmerPosition: CGFloat?
    ) -> AnyShapeStyle {
        if let shimmer = shimmerPosition {
            let p = min(max(shimmer, 0.05), 0.95)
            let leftEdge = max(0.0, p - 0.24)
            let rightEdge = min(1.0, p + 0.24)
            return AnyShapeStyle(
                LinearGradient(
                    stops: [
                        .init(color: baseColor.opacity(opacity * 0.68), location: 0.0),
                        .init(color: filamentColor.opacity(opacity * 0.86), location: leftEdge),
                        .init(color: Color.white.opacity(min(1.0, opacity * 0.98)), location: p),
                        .init(color: filamentColor.opacity(opacity * 0.86), location: rightEdge),
                        .init(color: baseColor.opacity(opacity * 0.68), location: 1.0),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
        }

        return AnyShapeStyle(
            LinearGradient(
                colors: [
                    baseColor.opacity(opacity * 0.84),
                    filamentColor.opacity(opacity),
                    baseColor.opacity(opacity * 0.92),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
    }

    // MARK: - Smooth Envelope Math

    private struct AnimationSample {
        let rimOpacity: Double
        let bloomOpacity: Double
        let bloomRadius: CGFloat
        let shimmerPosition: CGFloat?
    }

    private func animationSample(
        at date: Date,
        primary: ActiveNotificationGlow,
        style: NotificationGlowStyle,
        intensity: NotificationGlowIntensity
    ) -> AnimationSample {
        let elapsed = max(0, date.timeIntervalSince(primary.receivedAt))
        let totalPulse = max(0.8, primary.pulseEndsAt.timeIntervalSince(primary.receivedAt))
        let remaining = max(0, primary.pulseEndsAt.timeIntervalSince(date))

        // Crisp, velvety bloom-in (0 -> 1 over first 0.38s)
        let attack = smoothstep(min(1.0, elapsed / 0.38))

        // Smooth settle/fade-out over final 0.55s of the pulse window
        let releaseProgress = remaining < 0.55 ? smoothstep(remaining / 0.55) : 1.0
        let settlesIntoLinger = primary.expiresAt > primary.pulseEndsAt.addingTimeInterval(0.5)

        switch style {
        case .pulse:
            // Organic breathing cadence (~2.0s per cycle), keeping high readability at troughs.
            let wave = 0.5 - 0.5 * cos(elapsed * (.pi * 2.0 / 2.0))
            let rimBreath = 0.68 + 0.32 * wave
            let bloomBreath = 0.58 + 0.42 * wave

            let rawRim = intensity.rimOpacity * rimBreath * attack
            let rawBloom = intensity.bloomOpacity * bloomBreath * attack

            let finalRim: Double
            let finalBloom: Double
            if settlesIntoLinger {
                finalRim = lerp(intensity.lingerRimOpacity, rawRim, releaseProgress)
                finalBloom = lerp(intensity.lingerBloomOpacity, rawBloom, releaseProgress)
            } else {
                finalRim = rawRim * releaseProgress
                finalBloom = rawBloom * releaseProgress
            }

            let baseRadius = intensity.bloomRadius
            let radiusBreath = baseRadius + CGFloat((wave - 0.5) * 6.0)
            let finalRadius = settlesIntoLinger
                ? lerp(max(8, baseRadius * 0.72), radiusBreath, releaseProgress)
                : radiusBreath

            return AnimationSample(
                rimOpacity: finalRim,
                bloomOpacity: finalBloom,
                bloomRadius: finalRadius,
                shimmerPosition: nil
            )

        case .halo:
            // Smooth traveling highlight gliding along the entire notch outline.
            let sweepPhase = 0.5 - 0.5 * cos(elapsed * (.pi * 2.0 / 2.2))
            let gentleLift = 0.84 + 0.16 * sin(elapsed * (.pi * 2.0 / max(2.2, totalPulse * 0.5)))

            let rawRim = intensity.rimOpacity * gentleLift * attack
            let rawBloom = intensity.bloomOpacity * (0.76 + 0.24 * sweepPhase) * attack

            let finalRim: Double
            let finalBloom: Double
            if settlesIntoLinger {
                finalRim = lerp(intensity.lingerRimOpacity, rawRim, releaseProgress)
                finalBloom = lerp(intensity.lingerBloomOpacity, rawBloom, releaseProgress)
            } else {
                finalRim = rawRim * releaseProgress
                finalBloom = rawBloom * releaseProgress
            }

            return AnimationSample(
                rimOpacity: finalRim,
                bloomOpacity: finalBloom,
                bloomRadius: intensity.bloomRadius + CGFloat((sweepPhase - 0.5) * 4.0),
                shimmerPosition: CGFloat(0.08 + 0.84 * sweepPhase)
            )

        case .minimal:
            return AnimationSample(
                rimOpacity: intensity.rimOpacity * 0.94,
                bloomOpacity: intensity.bloomOpacity * 0.90,
                bloomRadius: intensity.bloomRadius,
                shimmerPosition: nil
            )
        }
    }

    private func smoothstep(_ t: Double) -> Double {
        let clamped = min(max(t, 0.0), 1.0)
        return clamped * clamped * (3.0 - 2.0 * clamped)
    }

    private func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
        a + (b - a) * min(max(t, 0.0), 1.0)
    }

    private func lerp(_ a: CGFloat, _ b: CGFloat, _ t: Double) -> CGFloat {
        a + (b - a) * CGFloat(min(max(t, 0.0), 1.0))
    }
}
