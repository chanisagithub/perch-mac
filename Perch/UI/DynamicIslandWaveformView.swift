import AppKit
import QuartzCore
import SwiftUI

/// Visual preset matching iOS Dynamic Island audio waveform proportions across Perch surfaces.
enum WaveformPreset: Equatable, Sendable {
    /// 6 delicate bars on the notched compact right wing (`24 × 32 pt` area).
    case compactNotch
    /// 4 crisp bars on the notchless floating pill right edge (`22 pt` tall).
    case compactPill
    /// 5 bars on the trailing edge of track-change peek banners.
    case peek
    /// 4 miniature bars inside the expanded Now Playing header badge.
    case expandedHeader

    var barCount: Int {
        switch self {
        case .compactNotch: return 6
        case .compactPill: return 4
        case .peek: return 5
        case .expandedHeader: return 4
        }
    }

    var barWidth: CGFloat {
        switch self {
        case .compactNotch: return 1.5
        case .compactPill: return 2.0
        case .peek: return 2.0
        case .expandedHeader: return 1.5
        }
    }

    var spacing: CGFloat {
        switch self {
        case .compactNotch: return 1.5
        case .compactPill: return 1.5
        case .peek: return 1.5
        case .expandedHeader: return 1.5
        }
    }

    var maxHeight: CGFloat {
        switch self {
        case .compactNotch: return 13.5
        case .compactPill: return 10.0
        case .peek: return 12.5
        case .expandedHeader: return 9.5
        }
    }

    var minPlayingHeight: CGFloat {
        switch self {
        case .compactNotch: return 2.5
        case .compactPill: return 2.5
        case .peek: return 2.5
        case .expandedHeader: return 2.2
        }
    }

    var pausedHeight: CGFloat {
        switch self {
        case .compactNotch: return 2.0
        case .compactPill: return 2.0
        case .peek: return 2.0
        case .expandedHeader: return 1.8
        }
    }

    var totalWidth: CGFloat {
        let count = CGFloat(barCount)
        return (count * barWidth) + (max(0, count - 1) * spacing)
    }

    var containerSize: CGSize {
        CGSize(width: ceil(totalWidth), height: ceil(maxHeight + 1.0))
    }
}

/// Pure, unit-testable per-bar motion and color profile for `DynamicIslandWaveformView`.
///
/// Uses mutually prime cycle durations and bell-weighted multi-peak trajectories so bars
/// move organically without visible periodicity, expanding symmetrically from their vertical
/// centerline like the iOS Dynamic Island Now Playing waveform.
enum WaveformBarProfile {
    struct BarSpec: Equatable, Sendable {
        /// Seamless looping normalized heights in `0...1` (first == last).
        let normalizedHeights: [Double]
        /// Normalized keyframe timestamps in `0...1` matching `normalizedHeights`.
        let keyTimes: [Double]
        /// Static balanced silhouette height in `0...1` for Reduce Motion mode.
        let staticHeightRatio: Double
        /// Prime-ratio cycle duration in seconds so bars stay organically out of phase.
        let cycleDuration: TimeInterval
        /// Staggered phase offset in seconds.
        let phaseOffset: TimeInterval
    }

    /// Bell-shaped spatial weight across `barCount` bars (softer outer bars, fuller core).
    static func spatialEnvelope(barIndex: Int, barCount: Int) -> Double {
        guard barCount > 1 else { return 1.0 }
        let u = Double(barIndex) / Double(barCount - 1) // 0...1
        let distanceFromCenter = abs(u - 0.5) * 2.0     // 0 at center, 1 at edges
        return 1.0 - (0.30 * distanceFromCenter * distanceFromCenter)
    }

    /// Returns deterministic, non-repeating per-bar animation specs for `barCount` bars.
    static func specs(for barCount: Int) -> [BarSpec] {
        guard barCount > 0 else { return [] }

        // Distinct organic multi-peak sequences (first == last for seamless infinite repeat).
        let trajectories: [[Double]] = [
            [0.24, 0.72, 0.36, 0.94, 0.44, 0.66, 0.28, 0.80, 0.24],
            [0.42, 0.96, 0.52, 0.30, 0.88, 0.62, 1.00, 0.38, 0.42],
            [0.64, 0.32, 0.98, 0.54, 0.84, 0.26, 0.92, 0.48, 0.64],
            [0.34, 0.86, 0.48, 1.00, 0.34, 0.78, 0.56, 0.90, 0.34],
            [0.52, 0.28, 0.82, 0.44, 0.96, 0.38, 0.74, 0.60, 0.52],
            [0.28, 0.68, 0.40, 0.86, 0.32, 0.76, 0.46, 0.64, 0.28],
        ]

        // Mutually prime / incommensurate durations (gentle, fluid iOS cadence).
        let durations: [TimeInterval] = [1.27, 0.97, 1.13, 1.03, 1.31, 1.19]
        let phaseOffsets: [TimeInterval] = [0.00, 0.37, 0.71, 0.19, 0.53, 0.89]
        let staticShape: [Double] = [0.40, 0.74, 1.00, 0.86, 0.64, 0.44]

        return (0..<barCount).map { index in
            let envelope = spatialEnvelope(barIndex: index, barCount: barCount)
            let raw = trajectories[index % trajectories.count]
            let weighted = raw.map { min(1.0, max(0.14, $0 * envelope)) }
            let count = max(2, weighted.count)
            let keyTimes = (0..<count).map { Double($0) / Double(count - 1) }

            let staticIndex = barCount == 4
                ? [1, 2, 3, 4][index]
                : (barCount == 5 ? [0, 1, 2, 3, 4][index] : index % staticShape.count)
            let staticRatio = min(1.0, max(0.28, staticShape[staticIndex % staticShape.count] * envelope))

            return BarSpec(
                normalizedHeights: weighted,
                keyTimes: keyTimes,
                staticHeightRatio: staticRatio,
                cycleDuration: durations[index % durations.count],
                phaseOffset: phaseOffsets[index % phaseOffsets.count]
            )
        }
    }

    /// Maps a normalized ratio (`0...1`) into actual bar height in points for `preset`.
    static func barHeight(ratio: Double, preset: WaveformPreset) -> CGFloat {
        let clamped = min(max(ratio, 0.0), 1.0)
        return preset.minPlayingHeight + CGFloat(clamped) * (preset.maxHeight - preset.minPlayingHeight)
    }

    /// Computes a subtle two-tone iOS harmonic tint across bars (rich base → luminous companion highlight).
    static func barColor(
        baseRGB: AppIconColorExtractor.RGBTriple,
        barIndex: Int,
        barCount: Int
    ) -> AppIconColorExtractor.RGBTriple {
        let t = barCount > 1 ? Double(barIndex) / Double(barCount - 1) : 0.5
        let (h, s, v) = rgbToHSB(r: baseRGB.red, g: baseRGB.green, b: baseRGB.blue)

        // Delicate hue drift (+0.048 across the waveform) and gentle luminance lift toward trailing edge,
        // matching iOS Dynamic Island's subtle artwork-derived gradient without losing legibility on black.
        var shiftedHue = (h + (t - 0.35) * 0.048).truncatingRemainder(dividingBy: 1.0)
        if shiftedHue < 0 { shiftedHue += 1.0 }
        let shiftedSat = min(0.96, max(0.42, s * (1.0 - 0.14 * t)))
        let shiftedVal = min(1.0, max(0.76, v + 0.12 * t))

        let (r, g, b) = hsbToRGB(h: shiftedHue, s: shiftedSat, v: shiftedVal)
        return AppIconColorExtractor.RGBTriple(red: r, green: g, blue: b)
    }

    private static func rgbToHSB(r: Double, g: Double, b: Double) -> (h: Double, s: Double, v: Double) {
        let maxC = max(r, max(g, b))
        let minC = min(r, min(g, b))
        let delta = maxC - minC

        let v = maxC
        let s = maxC > 0 ? (delta / maxC) : 0
        var h = 0.0
        if delta > 0.0001 {
            if maxC == r {
                h = ((g - b) / delta).truncatingRemainder(dividingBy: 6.0)
            } else if maxC == g {
                h = ((b - r) / delta) + 2.0
            } else {
                h = ((r - g) / delta) + 4.0
            }
            h /= 6.0
            if h < 0 { h += 1.0 }
        }
        return (h, s, v)
    }

    private static func hsbToRGB(h: Double, s: Double, v: Double) -> (r: Double, g: Double, b: Double) {
        let sector = h * 6.0
        let i = Int(floor(sector)) % 6
        let f = sector - floor(sector)
        let p = v * (1.0 - s)
        let q = v * (1.0 - f * s)
        let t = v * (1.0 - (1.0 - f) * s)

        switch i {
        case 0: return (v, t, p)
        case 1: return (q, v, p)
        case 2: return (p, v, t)
        case 3: return (p, q, v)
        case 4: return (t, p, v)
        default: return (v, p, q)
        }
    }
}

/// GPU-composited iOS Dynamic Island audio waveform.
///
/// Uses Core Animation `CAKeyframeAnimation` on pure capsule `CALayer` sublayers so
/// WindowServer renders every frame at native display refresh rate (up to 120 Hz ProMotion)
/// with **0 main-thread timers**, **0 SwiftUI layout invalidations**, and **~0.0% app CPU**.
struct DynamicIslandWaveformView: View {
    let isPlaying: Bool
    let accentRGB: AppIconColorExtractor.RGBTriple
    var preset: WaveformPreset = .compactNotch
    var reduceMotion: Bool = false
    var isSuppressed: Bool = false

    var body: some View {
        WaveformLayerRepresentable(
            isPlaying: isPlaying,
            accentRGB: accentRGB,
            preset: preset,
            reduceMotion: reduceMotion,
            isSuppressed: isSuppressed
        )
        .frame(width: preset.containerSize.width, height: preset.containerSize.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct WaveformLayerRepresentable: NSViewRepresentable {
    let isPlaying: Bool
    let accentRGB: AppIconColorExtractor.RGBTriple
    let preset: WaveformPreset
    let reduceMotion: Bool
    let isSuppressed: Bool

    func makeNSView(context: Context) -> WaveformLayerHostView {
        let view = WaveformLayerHostView(preset: preset)
        view.apply(
            isPlaying: isPlaying,
            accentRGB: accentRGB,
            preset: preset,
            reduceMotion: reduceMotion,
            isSuppressed: isSuppressed,
            animated: false
        )
        return view
    }

    func updateNSView(_ nsView: WaveformLayerHostView, context: Context) {
        nsView.apply(
            isPlaying: isPlaying,
            accentRGB: accentRGB,
            preset: preset,
            reduceMotion: reduceMotion,
            isSuppressed: isSuppressed,
            animated: true
        )
    }
}

@MainActor
private final class WaveformLayerHostView: NSView {
    private static let pulseKey = "perch.waveform.pulse"
    private static let bloomKey = "perch.waveform.bloom"
    private static let settleKey = "perch.waveform.settle"
    private static let opacityKey = "perch.waveform.opacity"
    private static let colorKey = "perch.waveform.color"

    private var preset: WaveformPreset
    private var barLayers: [CALayer] = []
    private var specs: [WaveformBarProfile.BarSpec] = []

    private var lastIsPlaying: Bool?
    private var lastReduceMotion: Bool?
    private var lastIsSuppressed: Bool?
    private var lastAccentRGB: AppIconColorExtractor.RGBTriple?
    private var lastLaidOutBounds: CGRect = .zero

    init(preset: WaveformPreset) {
        self.preset = preset
        super.init(frame: CGRect(origin: .zero, size: preset.containerSize))
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.masksToBounds = false
        rebuildBarLayers(for: preset)
        positionBarLayers()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateBackingScale()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateBackingScale()
    }

    private func updateBackingScale() {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        layer?.contentsScale = scale
        for bar in barLayers {
            bar.contentsScale = scale
        }
    }

    override func layout() {
        super.layout()
        guard bounds != lastLaidOutBounds else { return }
        lastLaidOutBounds = bounds
        positionBarLayers()
    }

    func apply(
        isPlaying: Bool,
        accentRGB: AppIconColorExtractor.RGBTriple,
        preset: WaveformPreset,
        reduceMotion: Bool,
        isSuppressed: Bool,
        animated: Bool
    ) {
        let presetChanged = (self.preset != preset)
        if presetChanged {
            self.preset = preset
            rebuildBarLayers(for: preset)
            lastLaidOutBounds = .zero
            positionBarLayers()
        }

        let stateChanged = presetChanged
            || lastIsPlaying != isPlaying
            || lastReduceMotion != reduceMotion
            || lastIsSuppressed != isSuppressed

        let colorChanged = presetChanged || lastAccentRGB != accentRGB
        let wasPlaying = lastIsPlaying ?? false

        lastIsPlaying = isPlaying
        lastReduceMotion = reduceMotion
        lastIsSuppressed = isSuppressed
        lastAccentRGB = accentRGB

        if colorChanged {
            applyBarColors(accentRGB: accentRGB, animated: animated && !reduceMotion && !presetChanged)
        }

        if stateChanged {
            applyPlaybackState(
                isPlaying: isPlaying,
                wasPlaying: wasPlaying,
                reduceMotion: reduceMotion,
                isSuppressed: isSuppressed,
                animated: animated && !presetChanged
            )
        }
    }

    // MARK: - Layer Setup & Geometry

    private func rebuildBarLayers(for preset: WaveformPreset) {
        for bar in barLayers {
            bar.removeAllAnimations()
            bar.removeFromSuperlayer()
        }
        barLayers.removeAll()

        specs = WaveformBarProfile.specs(for: preset.barCount)
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for _ in 0..<preset.barCount {
            let bar = CALayer()
            bar.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            bar.cornerRadius = preset.barWidth / 2.0
            bar.cornerCurve = .circular
            bar.contentsScale = scale
            bar.bounds = CGRect(x: 0, y: 0, width: preset.barWidth, height: preset.pausedHeight)
            bar.opacity = 0.36
            layer?.addSublayer(bar)
            barLayers.append(bar)
        }
        CATransaction.commit()
    }

    private func positionBarLayers() {
        let rect = bounds.isEmpty ? CGRect(origin: .zero, size: preset.containerSize) : bounds
        let totalWidth = preset.totalWidth
        let startX = (rect.width - totalWidth) / 2.0
        let midY = rect.height / 2.0

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, bar) in barLayers.enumerated() {
            let centerX = startX + (CGFloat(index) * (preset.barWidth + preset.spacing)) + (preset.barWidth / 2.0)
            bar.position = CGPoint(x: centerX, y: midY)
        }
        CATransaction.commit()
    }

    // MARK: - Color & Animation Transitions

    private func applyBarColors(accentRGB: AppIconColorExtractor.RGBTriple, animated: Bool) {
        let count = barLayers.count
        for (index, bar) in barLayers.enumerated() {
            let rgb = WaveformBarProfile.barColor(baseRGB: accentRGB, barIndex: index, barCount: count)
            let targetColor = NSColor(
                srgbRed: rgb.red,
                green: rgb.green,
                blue: rgb.blue,
                alpha: 1.0
            ).cgColor

            let currentColor = bar.presentation()?.backgroundColor ?? bar.backgroundColor

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            bar.backgroundColor = targetColor
            CATransaction.commit()

            if animated, let currentColor {
                let anim = CABasicAnimation(keyPath: "backgroundColor")
                anim.fromValue = currentColor
                anim.toValue = targetColor
                anim.duration = 0.42
                anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                bar.add(anim, forKey: Self.colorKey)
            } else {
                bar.removeAnimation(forKey: Self.colorKey)
            }
        }
    }

    private func applyPlaybackState(
        isPlaying: Bool,
        wasPlaying: Bool,
        reduceMotion: Bool,
        isSuppressed: Bool,
        animated: Bool
    ) {
        // Hard stop all GPU animations immediately while hidden, full-screen, locked, or asleep.
        if isSuppressed {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (index, bar) in barLayers.enumerated() {
                bar.removeAnimation(forKey: Self.pulseKey)
                bar.removeAnimation(forKey: Self.bloomKey)
                bar.removeAnimation(forKey: Self.settleKey)
                bar.removeAnimation(forKey: Self.opacityKey)
                let height = isPlaying
                    ? WaveformBarProfile.barHeight(ratio: specs[index].staticHeightRatio, preset: preset)
                    : preset.pausedHeight
                bar.bounds = CGRect(x: 0, y: 0, width: preset.barWidth, height: height)
                bar.opacity = isPlaying ? 1.0 : 0.36
            }
            CATransaction.commit()
            return
        }

        if isPlaying && !reduceMotion {
            startLiveWaveform(fromPaused: animated && !wasPlaying)
        } else {
            settleToStatic(
                isPlayingStatic: isPlaying,
                animated: animated && !reduceMotion
            )
        }
    }

    private func startLiveWaveform(fromPaused: Bool) {
        let ease = CAMediaTimingFunction(name: .easeInEaseOut)

        for (index, bar) in barLayers.enumerated() {
            let spec = specs[index]
            let prevOpacity = bar.presentation()?.opacity ?? bar.opacity

            bar.removeAnimation(forKey: Self.settleKey)
            bar.removeAnimation(forKey: Self.pulseKey)
            bar.removeAnimation(forKey: Self.bloomKey)

            let rectValues: [NSValue] = spec.normalizedHeights.map { ratio in
                let h = WaveformBarProfile.barHeight(ratio: ratio, preset: preset)
                return NSValue(rect: CGRect(x: 0, y: 0, width: preset.barWidth, height: h))
            }

            let pulse = CAKeyframeAnimation(keyPath: "bounds")
            pulse.values = rectValues
            pulse.keyTimes = spec.keyTimes.map { NSNumber(value: $0) }
            pulse.timingFunctions = Array(repeating: ease, count: max(1, rectValues.count - 1))
            pulse.duration = spec.cycleDuration
            pulse.timeOffset = spec.phaseOffset
            pulse.repeatCount = .infinity
            pulse.isRemovedOnCompletion = false

            let staticMid = WaveformBarProfile.barHeight(ratio: spec.staticHeightRatio, preset: preset)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            bar.bounds = CGRect(x: 0, y: 0, width: preset.barWidth, height: staticMid)
            bar.opacity = 1.0
            CATransaction.commit()

            bar.add(pulse, forKey: Self.pulseKey)

            if fromPaused {
                // Organic iOS spring bloom from resting dots into full live waveform without jumping.
                let bloom = CASpringAnimation(keyPath: "transform.scale.y")
                bloom.fromValue = 0.22
                bloom.toValue = 1.0
                bloom.stiffness = 220
                bloom.damping = 22
                bloom.mass = 0.95
                bloom.duration = bloom.settlingDuration
                bar.add(bloom, forKey: Self.bloomKey)

                let fadeIn = CABasicAnimation(keyPath: "opacity")
                fadeIn.fromValue = prevOpacity
                fadeIn.toValue = Float(1.0)
                fadeIn.duration = 0.24
                fadeIn.timingFunction = ease
                bar.add(fadeIn, forKey: Self.opacityKey)
            }
        }
    }

    private func settleToStatic(isPlayingStatic: Bool, animated: Bool) {
        let targetOpacity: Float = isPlayingStatic ? 1.0 : 0.36
        let ease = CAMediaTimingFunction(name: .easeInEaseOut)

        for (index, bar) in barLayers.enumerated() {
            let presentation = bar.presentation()
            let currentScaleY = CGFloat((presentation?.value(forKeyPath: "transform.scale.y") as? NSNumber)?.doubleValue ?? 1.0)
            let currentVisualHeight = max(
                preset.pausedHeight,
                (presentation?.bounds.height ?? bar.bounds.height) * currentScaleY
            )
            let currentOpacity = presentation?.opacity ?? bar.opacity

            bar.removeAnimation(forKey: Self.pulseKey)
            bar.removeAnimation(forKey: Self.bloomKey)
            bar.removeAnimation(forKey: Self.settleKey)

            let targetHeight = isPlayingStatic
                ? WaveformBarProfile.barHeight(ratio: specs[index].staticHeightRatio, preset: preset)
                : preset.pausedHeight
            let targetBounds = CGRect(x: 0, y: 0, width: preset.barWidth, height: targetHeight)

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            bar.bounds = targetBounds
            bar.opacity = targetOpacity
            CATransaction.commit()

            if animated {
                let spring = CASpringAnimation(keyPath: "bounds")
                spring.fromValue = NSValue(rect: CGRect(x: 0, y: 0, width: preset.barWidth, height: currentVisualHeight))
                spring.toValue = NSValue(rect: targetBounds)
                spring.stiffness = 240
                spring.damping = 24
                spring.mass = 0.9
                spring.duration = spring.settlingDuration
                bar.add(spring, forKey: Self.settleKey)

                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = currentOpacity
                fade.toValue = targetOpacity
                fade.duration = 0.26
                fade.timingFunction = ease
                bar.add(fade, forKey: Self.opacityKey)
            } else {
                bar.removeAnimation(forKey: Self.opacityKey)
            }
        }
    }
}
