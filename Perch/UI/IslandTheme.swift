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

    static let primaryText = Color.white
    static let secondaryText = Color.white.opacity(0.62)
    static let tertiaryText = Color.white.opacity(0.40)

    static func accentColor(for priority: EventPriority) -> Color {
        switch priority {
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
