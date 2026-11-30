#!/usr/bin/env swift
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let fm = FileManager.default
let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : FileManager.default.currentDirectoryPath)
let assetsIconDir = root.appendingPathComponent("assets/icon")
let resourcesDir = root.appendingPathComponent("MarsApp/Resources")
let iconsetDir = assetsIconDir.appendingPathComponent("AppIcon.iconset")
let iconComposerDir = resourcesDir.appendingPathComponent("AppIcon.icon")
let iconComposerAssetsDir = iconComposerDir.appendingPathComponent("Assets")

try? fm.removeItem(at: iconsetDir)
try? fm.removeItem(at: iconComposerDir)
try fm.createDirectory(at: iconsetDir, withIntermediateDirectories: true)
try fm.createDirectory(at: iconComposerAssetsDir, withIntermediateDirectories: true)

let colorSpace = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()

func p3(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
    CGColor(colorSpace: colorSpace, components: [r, g, b, a])!
}

func makeContext(size: Int) -> CGContext {
    CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
}

func savePNG(_ image: CGImage, to url: URL) throws {
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw NSError(domain: "IconGen", code: 1)
    }
    CGImageDestinationAddImage(dest, image, nil)
    if !CGImageDestinationFinalize(dest) {
        throw NSError(domain: "IconGen", code: 2)
    }
}

func squirclePath(_ rect: CGRect) -> CGPath {
    // Smooth Apple-style superellipse corner radius (~22.37% of side)
    let r = rect.width * 0.2237
    return CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
}

// MARK: - Layer 1: Clean Modern Obsidian-Slate Background
func drawBackgroundLayer(in ctx: CGContext, box: CGRect) {
    let grad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            p3(0.145, 0.135, 0.165, 1.0),
            p3(0.085, 0.080, 0.105, 1.0),
            p3(0.055, 0.052, 0.072, 1.0)
        ] as CFArray,
        locations: [0.0, 0.55, 1.0]
    )!
    ctx.drawLinearGradient(
        grad,
        start: CGPoint(x: box.midX, y: box.maxY),
        end: CGPoint(x: box.midX, y: box.minY),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )

    // Subtle warm Martian atmospheric ambient light from upper-right
    let ambient = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            p3(0.98, 0.36, 0.22, 0.26),
            p3(0.76, 0.18, 0.22, 0.08),
            p3(0.40, 0.08, 0.14, 0.0)
        ] as CFArray,
        locations: [0.0, 0.52, 1.0]
    )!
    ctx.drawRadialGradient(
        ambient,
        startCenter: CGPoint(x: box.minX + box.width * 0.62, y: box.minY + box.height * 0.64),
        startRadius: 0,
        endCenter: CGPoint(x: box.minX + box.width * 0.62, y: box.minY + box.height * 0.64),
        endRadius: box.width * 0.62,
        options: []
    )
}

// MARK: - Layer 2: Sculpted Minimal Martian Sphere (clean solid P3 form)
func drawMartianOrbLayer(in ctx: CGContext, box: CGRect) {
    let r = box.width * 0.325
    let center = CGPoint(x: box.midX + box.width * 0.04, y: box.midY + box.height * 0.04)
    let orbRect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -box.width * 0.025), blur: box.width * 0.065, color: p3(0.0, 0.0, 0.0, 0.45))
    ctx.addEllipse(in: orbRect)
    ctx.setFillColor(p3(0.94, 0.33, 0.20, 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addEllipse(in: orbRect)
    ctx.clip()

    let sphereGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            p3(1.0, 0.64, 0.34, 1.0),
            p3(0.97, 0.36, 0.20, 1.0),
            p3(0.76, 0.15, 0.22, 1.0),
            p3(0.40, 0.07, 0.16, 1.0)
        ] as CFArray,
        locations: [0.0, 0.36, 0.78, 1.0]
    )!
    ctx.drawRadialGradient(
        sphereGrad,
        startCenter: CGPoint(x: center.x - r * 0.36, y: center.y + r * 0.38),
        startRadius: 0,
        endCenter: CGPoint(x: center.x + r * 0.14, y: center.y - r * 0.14),
        endRadius: r * 1.24,
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )

    // Delicate top-left glass rim highlight on orb
    ctx.setStrokeColor(p3(1.0, 0.90, 0.80, 0.36))
    ctx.setLineWidth(box.width * 0.008)
    ctx.strokeEllipse(in: orbRect.insetBy(dx: box.width * 0.004, dy: box.width * 0.004))
    ctx.restoreGState()
}

// MARK: - Layer 3: Sculpted Overlapping Liquid Glass "M" Geometric Prism
func drawLiquidGlassMLayer(in ctx: CGContext, box: CGRect) {
    let w = box.width
    let cx = box.midX - w * 0.015
    let cy = box.midY - w * 0.025

    let mW = w * 0.46
    let mH = w * 0.42
    let strokeW = w * 0.102

    // Left vertical + left diagonal leg (frosted glass plane)
    func drawRibbonSegment(from p1: CGPoint, to p2: CGPoint, topAlpha: CGFloat, botAlpha: CGFloat, rimAlpha: CGFloat) {
        let angle = atan2(p2.y - p1.y, p2.x - p1.x)
        let len = hypot(p2.x - p1.x, p2.y - p1.y)
        let r = strokeW / 2.0
        let capsuleRect = CGRect(x: -r, y: -r, width: len + strokeW, height: strokeW)
        let capsule = CGPath(roundedRect: capsuleRect, cornerWidth: r, cornerHeight: r, transform: nil)

        ctx.saveGState()
        ctx.translateBy(x: p1.x, y: p1.y)
        ctx.rotate(by: angle)

        // Soft floating elevation shadow
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -w * 0.020), blur: w * 0.042, color: p3(0.05, 0.01, 0.03, 0.44))
        ctx.addPath(capsule)
        ctx.setFillColor(p3(1.0, 1.0, 1.0, botAlpha))
        ctx.fillPath()
        ctx.restoreGState()

        // Translucent frosted Liquid Glass gradient fill
        ctx.saveGState()
        ctx.addPath(capsule)
        ctx.clip()
        let g = CGGradient(
            colorsSpace: colorSpace,
            colors: [
                p3(1.0, 0.99, 0.98, topAlpha),
                p3(0.96, 0.94, 0.98, botAlpha)
            ] as CFArray,
            locations: [0.0, 1.0]
        )!
        ctx.drawLinearGradient(
            g,
            start: CGPoint(x: 0, y: r),
            end: CGPoint(x: len, y: -r),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
        ctx.restoreGState()

        // Crisp specular Liquid Glass rim
        ctx.addPath(capsule)
        ctx.setLineWidth(w * 0.0075)
        ctx.setStrokeColor(p3(1.0, 1.0, 1.0, rimAlpha))
        ctx.strokePath()

        ctx.restoreGState()
    }

    let leftX = cx - mW / 2
    let rightX = cx + mW / 2
    let topY = cy + mH / 2
    let botY = cy - mH / 2
    let midPeak = CGPoint(x: cx, y: cy - mH * 0.04)

    // Back translucent pillars (depth layering per Apple Liquid Glass Icon HIG!)
    drawRibbonSegment(
        from: CGPoint(x: leftX, y: botY),
        to: CGPoint(x: leftX, y: topY),
        topAlpha: 0.74, botAlpha: 0.56, rimAlpha: 0.72
    )
    drawRibbonSegment(
        from: CGPoint(x: rightX, y: botY),
        to: CGPoint(x: rightX, y: topY),
        topAlpha: 0.74, botAlpha: 0.56, rimAlpha: 0.72
    )

    // Front luminous overlapping chevron strokes forming crisp modern "M"
    drawRibbonSegment(
        from: CGPoint(x: leftX, y: topY),
        to: midPeak,
        topAlpha: 0.97, botAlpha: 0.84, rimAlpha: 0.95
    )
    drawRibbonSegment(
        from: midPeak,
        to: CGPoint(x: rightX, y: topY),
        topAlpha: 0.98, botAlpha: 0.88, rimAlpha: 0.98
    )
}

func renderCompositeIcon(size: Int, applyMacSquircleMask: Bool) -> CGImage? {
    let ctx = makeContext(size: size)
    let sz = CGFloat(size)
    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    let inset: CGFloat = applyMacSquircleMask ? sz * (100.0 / 1024.0) : 0.0
    let box = CGRect(x: inset, y: inset, width: sz - inset * 2, height: sz - inset * 2)

    if applyMacSquircleMask {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -sz * 0.018), blur: sz * 0.036, color: p3(0, 0, 0, 0.38))
        ctx.addPath(squirclePath(box))
        ctx.setFillColor(p3(0.08, 0.08, 0.10, 1.0))
        ctx.fillPath()
        ctx.restoreGState()

        ctx.addPath(squirclePath(box))
        ctx.clip()
    }

    drawBackgroundLayer(in: ctx, box: box)
    drawMartianOrbLayer(in: ctx, box: box)
    drawLiquidGlassMLayer(in: ctx, box: box)

    if applyMacSquircleMask {
        // Subtle macOS 27 Liquid Glass specular bevel along outer squircle rim
        ctx.saveGState()
        let inner = box.insetBy(dx: box.width * 0.005, dy: box.width * 0.005)
        ctx.addPath(squirclePath(inner))
        ctx.setLineWidth(max(1.0, box.width * 0.010))
        ctx.setStrokeColor(p3(1.0, 1.0, 1.0, 0.22))
        ctx.strokePath()
        ctx.restoreGState()
    }

    return ctx.makeImage()
}

// 1. Render .icns iconset sizes + master 1024px PNG
let iconSizes: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for (name, px) in iconSizes {
    if let img = renderCompositeIcon(size: px, applyMacSquircleMask: true) {
        try savePNG(img, to: iconsetDir.appendingPathComponent(name))
        if px == 1024 {
            try savePNG(img, to: assetsIconDir.appendingPathComponent("AppIcon-1024.png"))
        }
    }
}

// 2. Render truly separated Icon Composer layers (for macOS 26/27 dynamic Liquid Glass!)
let fullBox = CGRect(x: 0, y: 0, width: 1024, height: 1024)

let orbCtx = makeContext(size: 1024)
drawMartianOrbLayer(in: orbCtx, box: fullBox)
if let orbImg = orbCtx.makeImage() {
    try savePNG(orbImg, to: iconComposerAssetsDir.appendingPathComponent("martian-orb.png"))
}

let mCtx = makeContext(size: 1024)
drawLiquidGlassMLayer(in: mCtx, box: fullBox)
if let mImg = mCtx.makeImage() {
    try savePNG(mImg, to: iconComposerAssetsDir.appendingPathComponent("glass-m-prism.png"))
}

let iconJson = """
{
  "fill" : {
    "linear-gradient" : [
      "display-p3:0.14500,0.13500,0.16500,1.00000",
      "display-p3:0.05500,0.05200,0.07200,1.00000"
    ]
  },
  "groups" : [
    {
      "layers" : [
        {
          "glass" : false,
          "image-name" : "martian-orb.png",
          "name" : "martian-orb"
        }
      ],
      "shadow" : {
        "kind" : "neutral",
        "opacity" : 0.42
      }
    },
    {
      "layers" : [
        {
          "glass" : true,
          "image-name" : "glass-m-prism.png",
          "name" : "glass-m-prism"
        }
      ],
      "shadow" : {
        "kind" : "neutral",
        "opacity" : 0.35
      },
      "specular" : true,
      "translucency" : {
        "enabled" : true,
        "value" : 0.55
      }
    }
  ],
  "supported-platforms" : {
    "circles" : [ "watchOS" ],
    "squares" : "shared"
  }
}
"""
try iconJson.write(to: iconComposerDir.appendingPathComponent("icon.json"), atomically: true, encoding: .utf8)

// 3. Compile .iconset -> .icns via iconutil
let icnsPath = resourcesDir.appendingPathComponent("AppIcon.icns")
let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", iconsetDir.path, "-o", icnsPath.path]
try proc.run()
proc.waitUntilExit()
if proc.terminationStatus != 0 {
    fputs("iconutil failed with status \(proc.terminationStatus)\n", stderr)
    exit(1)
}
print("Generated modern macOS 27 Liquid Glass AppIcon.icns and layered AppIcon.icon!")
