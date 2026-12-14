import SwiftUI

/// Notch-merged island silhouette with C1-continuous concave top flares
/// that flow organically out of the MacBook Pro top screen bezel.
struct NotchMergedShape: Shape {
    var topFlare: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topFlare, bottomRadius) }
        set {
            topFlare = newValue.first
            bottomRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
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

        path.closeSubpath()
        return path
    }
}
