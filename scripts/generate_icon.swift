import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count == 2 else {
    fputs("Usage: generate_icon.swift <output-1024-png>\n", stderr)
    exit(1)
}

let outputPath = CommandLine.arguments[1]
let width = 1024
let height = 1024

guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
      let ctx = CGContext(
          data: nil,
          width: width,
          height: height,
          bitsPerComponent: 8,
          bytesPerRow: 0,
          space: colorSpace,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      ) else {
    fputs("Failed to create CGContext\n", stderr)
    exit(1)
}

let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
NSGraphicsContext.current = nsCtx

// macOS Big Sur / Sequoia icon safe canvas
let iconRect = CGRect(x: 100, y: 100, width: 824, height: 824)
let cornerRadius: CGFloat = 186
let squircle = NSBezierPath(roundedRect: iconRect, xRadius: cornerRadius, yRadius: cornerRadius)

// Subtle ambient drop shadow
ctx.saveGState()
ctx.setShadow(
    offset: CGSize(width: 0, height: -18),
    blur: 34,
    color: CGColor(colorSpace: colorSpace, components: [0, 0, 0, 0.36])
)
NSColor.black.setFill()
squircle.fill()
ctx.restoreGState()

// Clip to squircle for all interior artwork
ctx.saveGState()
squircle.addClip()

// 1. Matte Obsidian / Titanium Slate Gradient
let bgColors = [
    CGColor(colorSpace: colorSpace, components: [0.067, 0.078, 0.094, 1.0])!, // #111418 bottom
    CGColor(colorSpace: colorSpace, components: [0.118, 0.137, 0.165, 1.0])!  // #1E232A top
] as CFArray
if let bgGradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
    ctx.drawLinearGradient(
        bgGradient,
        start: CGPoint(x: 512, y: iconRect.minY),
        end: CGPoint(x: 512, y: iconRect.maxY),
        options: []
    )
}

// 2. Soft top-center ambient illumination
let glowColors = [
    CGColor(colorSpace: colorSpace, components: [0.24, 0.78, 0.68, 0.14])!,
    CGColor(colorSpace: colorSpace, components: [0.24, 0.78, 0.68, 0.0])!
] as CFArray
if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
    ctx.drawRadialGradient(
        glow,
        startCenter: CGPoint(x: 512, y: 760),
        startRadius: 0,
        endCenter: CGPoint(x: 512, y: 660),
        endRadius: 520,
        options: [.drawsAfterEndLocation]
    )
}

// 3. Razor-thin specular inner edge
let borderRect = iconRect.insetBy(dx: 2, dy: 2)
let borderPath = NSBezierPath(roundedRect: borderRect, xRadius: cornerRadius - 2, yRadius: cornerRadius - 2)
borderPath.lineWidth = 3
NSColor(calibratedWhite: 1.0, alpha: 0.11).setStroke()
borderPath.stroke()

// 4. Minimalist precision geometry (centered split arc + mint reclaimed sweep + crisp vector star)
let center = CGPoint(x: 512, y: 512)
let ringRadius: CGFloat = 204
let strokeWidth: CGFloat = 26

// Subtle recessed track
ctx.saveGState()
ctx.setLineWidth(strokeWidth)
ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 0.07])!)
ctx.addArc(center: center, radius: ringRadius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
ctx.strokePath()
ctx.restoreGState()

// Clean platinum primary arc (210 deg)
ctx.saveGState()
ctx.setLineWidth(strokeWidth)
ctx.setLineCap(.round)
ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [0.94, 0.96, 0.98, 0.94])!)
ctx.addArc(
    center: center,
    radius: ringRadius,
    startAngle: .pi * 0.62,
    endAngle: .pi * 1.78,
    clockwise: false
)
ctx.strokePath()
ctx.restoreGState()

// Minimal mint-emerald accent arc (80 deg)
ctx.saveGState()
ctx.setLineWidth(strokeWidth)
ctx.setLineCap(.round)
ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [0.27, 0.88, 0.72, 1.0])!)
ctx.addArc(
    center: center,
    radius: ringRadius,
    startAngle: -.pi * 0.08,
    endAngle: .pi * 0.38,
    clockwise: false
)
ctx.strokePath()
ctx.restoreGState()

// 5. Crisp 4-point geometric minimal glint at center
let outerR: CGFloat = 86
let innerCurve: CGFloat = 20
let star = CGMutablePath()
star.move(to: CGPoint(x: center.x, y: center.y + outerR))
star.addQuadCurve(
    to: CGPoint(x: center.x + outerR, y: center.y),
    control: CGPoint(x: center.x + innerCurve, y: center.y + innerCurve)
)
star.addQuadCurve(
    to: CGPoint(x: center.x, y: center.y - outerR),
    control: CGPoint(x: center.x + innerCurve, y: center.y - innerCurve)
)
star.addQuadCurve(
    to: CGPoint(x: center.x - outerR, y: center.y),
    control: CGPoint(x: center.x - innerCurve, y: center.y - innerCurve)
)
star.addQuadCurve(
    to: CGPoint(x: center.x, y: center.y + outerR),
    control: CGPoint(x: center.x - innerCurve, y: center.y + innerCurve)
)
star.closeSubpath()

ctx.saveGState()
ctx.addPath(star)
ctx.clip()
let starColors = [
    CGColor(colorSpace: colorSpace, components: [0.98, 0.99, 1.0, 1.0])!,
    CGColor(colorSpace: colorSpace, components: [0.76, 0.84, 0.88, 1.0])!
] as CFArray
if let starGradient = CGGradient(colorsSpace: colorSpace, colors: starColors, locations: [0.0, 1.0]) {
    ctx.drawLinearGradient(
        starGradient,
        start: CGPoint(x: center.x, y: center.y + outerR),
        end: CGPoint(x: center.x, y: center.y - outerR),
        options: []
    )
}
ctx.restoreGState()

ctx.restoreGState()

guard let cgImage = ctx.makeImage() else {
    fputs("Failed to make CGImage\n", stderr)
    exit(1)
}
let rep = NSBitmapImageRep(cgImage: cgImage)
guard let pngData = rep.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode PNG\n", stderr)
    exit(1)
}
try pngData.write(to: URL(fileURLWithPath: outputPath))
print("Generated sleek minimal icon at \(outputPath)")
