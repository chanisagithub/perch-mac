#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

// Generates a crisp Retina (1200x760 px -> 600x380 pt @2x) dark glassmorphic background
// for the Perch DMG Finder window using only built-in AppKit/CoreGraphics.

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate-dmg-background.swift <output-png-path>\n", stderr)
    exit(1)
}

let outputPath = CommandLine.arguments[1]
let widthPt: CGFloat = 600
let heightPt: CGFloat = 380
let scale: CGFloat = 2
let pixelWidth = Int(widthPt * scale)
let pixelHeight = Int(heightPt * scale)

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: pixelWidth,
    pixelsHigh: pixelHeight,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else {
    fputs("Failed to allocate bitmap\n", stderr)
    exit(1)
}
rep.size = NSSize(width: widthPt, height: heightPt)

guard let nsCtx = NSGraphicsContext(bitmapImageRep: rep) else {
    fputs("Failed to create graphics context\n", stderr)
    exit(1)
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = nsCtx
let ctx = nsCtx.cgContext
ctx.setAllowsAntialiasing(true)
ctx.setShouldAntialias(true)
ctx.interpolationQuality = .high

let colorSpace = CGColorSpaceCreateDeviceRGB()
let bounds = CGRect(x: 0, y: 0, width: widthPt, height: heightPt)

// 1. Deep obsidian vertical base (top near jet black -> soft slate obsidian bottom)
let bgColors = [
    CGColor(colorSpace: colorSpace, components: [0.055, 0.060, 0.078, 1.0])!,
    CGColor(colorSpace: colorSpace, components: [0.032, 0.035, 0.048, 1.0])!,
    CGColor(colorSpace: colorSpace, components: [0.015, 0.016, 0.022, 1.0])!,
] as CFArray
if let bgGradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.55, 1.0]) {
    ctx.drawLinearGradient(bgGradient, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: heightPt), options: [])
}

// 2. Subtle Perch coral bottom ambient glow matching the island's bottom-lit Liquid Glass aesthetic
let glowColors = [
    CGColor(colorSpace: colorSpace, components: [1.0, 0.478, 0.271, 0.16])!,
    CGColor(colorSpace: colorSpace, components: [1.0, 0.478, 0.271, 0.04])!,
    CGColor(colorSpace: colorSpace, components: [1.0, 0.478, 0.271, 0.0])!,
] as CFArray
if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 0.45, 1.0]) {
    ctx.drawRadialGradient(
        glow,
        startCenter: CGPoint(x: widthPt / 2.0, y: 24),
        startRadius: 12,
        endCenter: CGPoint(x: widthPt / 2.0, y: 24),
        endRadius: 290,
        options: [.drawsAfterEndLocation]
    )
}

// 3. Two subtle frosted glass icon pads behind Perch.app (x=165) and Applications (x=435)
// Note: Finder coordinates have y=0 at top, CoreGraphics bitmap has y=0 at bottom.
// Finder icon center at y=185 from top => CoreGraphics y = 380 - 185 = 195.
let iconCenterY: CGFloat = heightPt - 185
for centerX in [CGFloat(165), CGFloat(435)] {
    let padRect = CGRect(x: centerX - 66, y: iconCenterY - 62, width: 132, height: 132)
    let path = CGPath(roundedRect: padRect, cornerWidth: 26, cornerHeight: 26, transform: nil)
    ctx.saveGState()
    ctx.addPath(path)
    ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.045])!)
    ctx.fillPath()
    ctx.addPath(path)
    ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.12])!)
    ctx.setLineWidth(1.0)
    ctx.strokePath()
    ctx.restoreGState()
}

// 4. Clean coral-tinted drag arrow pointing from Perch.app -> Applications
ctx.saveGState()
let arrowY = iconCenterY + 4
let startX: CGFloat = 264
let endX: CGFloat = 336
ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1.0, 0.478, 0.271, 0.85])!)
ctx.setLineWidth(2.4)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)

ctx.move(to: CGPoint(x: startX, y: arrowY))
ctx.addLine(to: CGPoint(x: endX, y: arrowY))
ctx.move(to: CGPoint(x: endX - 11, y: arrowY + 10))
ctx.addLine(to: CGPoint(x: endX, y: arrowY))
ctx.addLine(to: CGPoint(x: endX - 11, y: arrowY - 10))
ctx.strokePath()
ctx.restoreGState()

// 5. Minimal title at top and install hint at bottom
let paragraph = NSMutableParagraphStyle()
paragraph.alignment = .center

let titleAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 20, weight: .semibold),
    .foregroundColor: NSColor.white.withAlphaComponent(0.94),
    .paragraphStyle: paragraph,
]
let title = NSAttributedString(string: "Perch", attributes: titleAttrs)
title.draw(in: NSRect(x: 0, y: heightPt - 54, width: widthPt, height: 28))

let subtitleAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 12.5, weight: .regular),
    .foregroundColor: NSColor.white.withAlphaComponent(0.58),
    .paragraphStyle: paragraph,
]
let subtitle = NSAttributedString(string: "Drag Perch into Applications to install", attributes: subtitleAttrs)
subtitle.draw(in: NSRect(x: 0, y: 34, width: widthPt, height: 20))

NSGraphicsContext.restoreGraphicsState()

guard let pngData = rep.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode PNG\n", stderr)
    exit(1)
}

do {
    try pngData.write(to: URL(fileURLWithPath: outputPath))
} catch {
    fputs("Failed to write PNG: \(error)\n", stderr)
    exit(1)
}
