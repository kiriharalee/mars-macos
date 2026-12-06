#!/usr/bin/env swift
import Foundation
import CoreGraphics
import CoreImage
import ImageIO
import SwiftUI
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

let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
let p3Space = CGColorSpace(name: CGColorSpace.displayP3) ?? srgbSpace

/// Parse 6-digit hex into an sRGB CGColor cleanly converted into Display P3 space
/// so hues match the approved Logo 08 design faithfully with wide-gamut smoothness.
func hexColor(_ hex: UInt32, alpha: CGFloat = 1.0) -> CGColor {
    let r = CGFloat((hex >> 16) & 0xFF) / 255.0
    let g = CGFloat((hex >> 8) & 0xFF) / 255.0
    let b = CGFloat(hex & 0xFF) / 255.0
    let srgb = CGColor(colorSpace: srgbSpace, components: [r, g, b, alpha])!
    return srgb.converted(to: p3Space, intent: .defaultIntent, options: nil) ?? srgb
}

func makeContext(size: Int) -> CGContext {
    CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: p3Space,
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

func makeGradient(_ stops: [(CGFloat, UInt32, CGFloat)]) -> CGGradient {
    let colors = stops.map { hexColor($0.1, alpha: $0.2) } as CFArray
    let locs = stops.map { $0.0 }
    return CGGradient(colorsSpace: p3Space, colors: colors, locations: locs)!
}

/// Exact Apple G2 continuous-curvature superellipse squircle matching macOS App Icons,
/// generated directly via SwiftUI's native `.continuous` corner geometry (~22.5% of side, i.e., 185.4 / 824).
func appleSquirclePath(in rect: CGRect) -> CGPath {
    let r = min(rect.width, rect.height) * 0.225
    return RoundedRectangle(cornerRadius: r, style: .continuous).path(in: rect).cgPath
}

// MARK: - Logo 08: Martian Canyon Topographic Crest (Exact Vector Geometry in 0..1024 Top-Down Space)

func withSVGCanvas(in ctx: CGContext, box: CGRect, draw: (CGContext, CGFloat) -> Void) {
    let scale = box.width / 1024.0
    ctx.saveGState()
    ctx.translateBy(x: box.minX, y: box.maxY)
    ctx.scaleBy(x: scale, y: -scale)
    draw(ctx, scale)
    ctx.restoreGState()
}

// Strata closed fill paths & open crest highlight paths (exact Logo 08 coordinates)
func pathLayer1(closed: Bool) -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 168, y: 418))
    p.addCurve(to: CGPoint(x: 348, y: 348), control1: CGPoint(x: 226, y: 392), control2: CGPoint(x: 276, y: 348))
    p.addCurve(to: CGPoint(x: 608, y: 468), control1: CGPoint(x: 430, y: 348), control2: CGPoint(x: 504, y: 420))
    p.addCurve(to: CGPoint(x: 862, y: 498), control1: CGPoint(x: 674, y: 498), control2: CGPoint(x: 748, y: 508))
    if closed {
        p.addLine(to: CGPoint(x: 862, y: 860))
        p.addLine(to: CGPoint(x: 168, y: 860))
        p.closeSubpath()
    }
    return p
}

func pathLayer2(closed: Bool) -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 168, y: 518))
    p.addCurve(to: CGPoint(x: 416, y: 524), control1: CGPoint(x: 248, y: 542), control2: CGPoint(x: 326, y: 550))
    p.addCurve(to: CGPoint(x: 704, y: 422), control1: CGPoint(x: 514, y: 496), control2: CGPoint(x: 602, y: 426))
    p.addCurve(to: CGPoint(x: 862, y: 460), control1: CGPoint(x: 766, y: 420), control2: CGPoint(x: 814, y: 438))
    if closed {
        p.addLine(to: CGPoint(x: 862, y: 860))
        p.addLine(to: CGPoint(x: 168, y: 860))
        p.closeSubpath()
    }
    return p
}

func pathLayer3(closed: Bool) -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 168, y: 512))
    p.addCurve(to: CGPoint(x: 338, y: 512), control1: CGPoint(x: 222, y: 498), control2: CGPoint(x: 276, y: 492))
    p.addCurve(to: CGPoint(x: 658, y: 628), control1: CGPoint(x: 440, y: 544), control2: CGPoint(x: 536, y: 624))
    p.addCurve(to: CGPoint(x: 862, y: 584), control1: CGPoint(x: 736, y: 630), control2: CGPoint(x: 798, y: 606))
    if closed {
        p.addLine(to: CGPoint(x: 862, y: 860))
        p.addLine(to: CGPoint(x: 168, y: 860))
        p.closeSubpath()
    }
    return p
}

func pathLayer4(closed: Bool) -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 168, y: 654))
    p.addCurve(to: CGPoint(x: 456, y: 662), control1: CGPoint(x: 254, y: 676), control2: CGPoint(x: 352, y: 686))
    p.addCurve(to: CGPoint(x: 730, y: 586), control1: CGPoint(x: 562, y: 638), control2: CGPoint(x: 634, y: 588))
    p.addCurve(to: CGPoint(x: 862, y: 616), control1: CGPoint(x: 782, y: 585), control2: CGPoint(x: 822, y: 598))
    if closed {
        p.addLine(to: CGPoint(x: 862, y: 860))
        p.addLine(to: CGPoint(x: 168, y: 860))
        p.closeSubpath()
    }
    return p
}

/// Helper to draw a linear-gradient-stroked curve in CoreGraphics
func strokePathWithGradient(
    in ctx: CGContext,
    path: CGPath,
    lineWidth: CGFloat,
    gradient: CGGradient,
    start: CGPoint,
    end: CGPoint
) {
    let stroked = path.copy(strokingWithWidth: lineWidth, lineCap: .round, lineJoin: .round, miterLimit: 4)
    ctx.saveGState()
    ctx.addPath(stroked)
    ctx.clip()
    ctx.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()
}

// MARK: - Layer 1: Full-Bleed Deep Volcanic Aubergine-Charcoal Backdrop

func drawBackdropLayer(in ctx: CGContext, box: CGRect) {
    withSVGCanvas(in: ctx, box: box) { c, _ in
        let baseGrad = makeGradient([
            (0.0, 0x221526, 1.0),
            (0.5, 0x160D1A, 1.0),
            (1.0, 0x0D0710, 1.0)
        ])
        c.drawLinearGradient(
            baseGrad,
            start: CGPoint(x: 0, y: 0),
            end: CGPoint(x: 1024, y: 1024),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )

        let topLeftAir = makeGradient([
            (0.0, 0x35203B, 0.46),
            (0.55, 0x201326, 0.12),
            (1.0, 0x0D0710, 0.0)
        ])
        c.drawRadialGradient(
            topLeftAir,
            startCenter: CGPoint(x: 205, y: 165), startRadius: 0,
            endCenter: CGPoint(x: 205, y: 165), endRadius: 615,
            options: []
        )
    }
}

// MARK: - Layer 2: Warm Martian Atmospheric Halo (also exported separately for AppIcon.icon)

func drawMartianHaloLayer(in ctx: CGContext, box: CGRect) {
    withSVGCanvas(in: ctx, box: box) { c, _ in
        let martianHalo = makeGradient([
            (0.48, 0xF06E42, 0.15),
            (0.68, 0xB5383A, 0.08),
            (0.86, 0x691B30, 0.028),
            (1.0, 0x160D1A, 0.0)
        ])
        c.drawRadialGradient(
            martianHalo,
            startCenter: CGPoint(x: 512, y: 495), startRadius: 0,
            endCenter: CGPoint(x: 512, y: 495), endRadius: 490,
            options: []
        )

        let sunAura = makeGradient([
            (0.0, 0xFFA564, 0.13),
            (0.55, 0xD94F35, 0.042),
            (1.0, 0x160D1A, 0.0)
        ])
        c.drawRadialGradient(
            sunAura,
            startCenter: CGPoint(x: 378, y: 348), startRadius: 0,
            endCenter: CGPoint(x: 378, y: 348), endRadius: 370,
            options: []
        )
    }
}

// MARK: - Layer 3: Sculpted Circular Martian Canyon Medallion

func drawMedallionLayer(in ctx: CGContext, box: CGRect, includeDropShadow: Bool) {
    let medallionRect = CGRect(x: 512 - 320, y: 512 - 320, width: 640, height: 640)

    withSVGCanvas(in: ctx, box: box) { c, scale in
        // 3.0 Optional silky 2-stage floating elevation shadow (for .icns; omitted for Icon Composer glass layer)
        if includeDropShadow {
            c.saveGState()
            c.setShadow(
                offset: CGSize(width: 0, height: -30 * scale),
                blur: 88 * scale,
                color: hexColor(0x040107, alpha: 0.72)
            )
            c.addEllipse(in: medallionRect)
            c.setFillColor(hexColor(0x08030A, alpha: 1.0))
            c.fillPath()
            c.restoreGState()

            c.saveGState()
            c.setShadow(
                offset: CGSize(width: 0, height: -12 * scale),
                blur: 34 * scale,
                color: hexColor(0x07020A, alpha: 0.46)
            )
            c.addEllipse(in: medallionRect)
            c.setFillColor(hexColor(0x08030A, alpha: 1.0))
            c.fillPath()
            c.restoreGState()
        }

        // Clip cleanly to circular medallion (r = 320)
        c.saveGState()
        c.addEllipse(in: medallionRect)
        c.clip()

        // 3A. Upper Martian Dusk Sky
        let skyGrad = makeGradient([
            (0.0, 0xFFC97D, 1.0),
            (0.32, 0xFFC478, 1.0),
            (0.68, 0xFA8652, 1.0),
            (1.0, 0xED6942, 1.0)
        ])
        c.drawLinearGradient(
            skyGrad,
            start: CGPoint(x: 275, y: 220),
            end: CGPoint(x: 775, y: 455),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )

        let skyHorizonGlow = makeGradient([
            (0.0, 0xFFDA9E, 0.44),
            (0.56, 0xFFBE76, 0.16),
            (1.0, 0xFF7849, 0.0)
        ])
        c.drawRadialGradient(
            skyHorizonGlow,
            startCenter: CGPoint(x: 385, y: 368), startRadius: 0,
            endCenter: CGPoint(x: 385, y: 368), endRadius: 245,
            options: []
        )

        let skyZenithDepth = makeGradient([
            (0.0, 0xD64F38, 0.34),
            (0.62, 0xE66242, 0.12),
            (1.0, 0xFF7849, 0.0)
        ])
        c.drawRadialGradient(
            skyZenithDepth,
            startCenter: CGPoint(x: 690, y: 282), startRadius: 0,
            endCenter: CGPoint(x: 690, y: 282), endRadius: 235,
            options: []
        )

        // 3B. Signature Accent — Warm Alabaster-Ivory Moon Orb
        let moonCenter = CGPoint(x: 638, y: 310)
        let moonHalo = makeGradient([
            (0.0, 0xFFF5E6, 0.54),
            (0.32, 0xFFE6C4, 0.24),
            (0.68, 0xFFC490, 0.065),
            (1.0, 0xFF7849, 0.0)
        ])
        c.drawRadialGradient(
            moonHalo,
            startCenter: moonCenter, startRadius: 0,
            endCenter: moonCenter, endRadius: 80,
            options: []
        )

        let moonR: CGFloat = 20
        let moonRect = CGRect(x: moonCenter.x - moonR, y: moonCenter.y - moonR, width: moonR * 2, height: moonR * 2)
        c.saveGState()
        c.setShadow(offset: .zero, blur: 18 * scale, color: hexColor(0xFFF4E2, alpha: 0.62))
        c.addEllipse(in: moonRect)
        c.setFillColor(hexColor(0xFFF4E6, alpha: 1.0))
        c.fillPath()
        c.restoreGState()

        c.saveGState()
        c.addEllipse(in: moonRect)
        c.clip()
        let moonBody = makeGradient([
            (0.0, 0xFFFEFC, 1.0),
            (0.48, 0xFFF4E6, 1.0),
            (0.85, 0xF6DEC5, 1.0),
            (1.0, 0xEBC4A6, 1.0)
        ])
        c.drawRadialGradient(
            moonBody,
            startCenter: CGPoint(x: moonCenter.x - moonR * 0.32, y: moonCenter.y - moonR * 0.40),
            startRadius: 0,
            endCenter: moonCenter,
            endRadius: moonR * 1.44,
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
        c.restoreGState()

        // 3C. LAYER 1 — Far Ridge (Luminous Warm Terracotta-Ochre)
        let p1Fill = pathLayer1(closed: true)
        let p1Crest = pathLayer1(closed: false)
        c.saveGState()
        c.addPath(p1Fill)
        c.clip()
        let l1Grad = makeGradient([
            (0.0, 0xF7985A, 1.0),
            (0.34, 0xF28B50, 1.0),
            (0.76, 0xE26638, 1.0),
            (1.0, 0xD95830, 1.0)
        ])
        c.drawLinearGradient(
            l1Grad,
            start: CGPoint(x: 315, y: 348),
            end: CGPoint(x: 465, y: 542),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )

        // Sculpted leeward ridge shadow descending organically from Layer 1 peak
        let ridgeShadowPath = CGMutablePath()
        ridgeShadowPath.move(to: CGPoint(x: 346, y: 346))
        ridgeShadowPath.addCurve(
            to: CGPoint(x: 506, y: 514),
            control1: CGPoint(x: 392, y: 368),
            control2: CGPoint(x: 446, y: 420)
        )
        ridgeShadowPath.addLine(to: CGPoint(x: 862, y: 560))
        ridgeShadowPath.addLine(to: CGPoint(x: 862, y: 340))
        ridgeShadowPath.closeSubpath()

        let ridgeShadowGrad = makeGradient([
            (0.0, 0xCC4826, 0.40),
            (0.56, 0xBA3D21, 0.22),
            (1.0, 0xA6311A, 0.05)
        ])
        c.saveGState()
        c.setShadow(offset: CGSize(width: -2 * scale, height: -2 * scale), blur: 7 * scale, color: hexColor(0xC24122, alpha: 0.26))
        c.addPath(ridgeShadowPath)
        c.clip()
        c.drawLinearGradient(
            ridgeShadowGrad,
            start: CGPoint(x: 365, y: 358),
            end: CGPoint(x: 555, y: 505),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
        c.restoreGState()

        // Crisp warm top-edge sunlight highlight on Layer 1
        let l1Rim = makeGradient([
            (0.0, 0xFFE6BA, 0.72),
            (0.34, 0xFFF1D0, 0.95),
            (0.74, 0xFFC78A, 0.45),
            (1.0, 0xF28B50, 0.0)
        ])
        strokePathWithGradient(
            in: c, path: p1Crest, lineWidth: 5.0, gradient: l1Rim,
            start: CGPoint(x: 210, y: 380), end: CGPoint(x: 620, y: 465)
        )
        c.restoreGState()

        // 3D. LAYER 2 — Mid Canyon Escarpment (Rich Martian Vermilion-Rust)
        let p2Fill = pathLayer2(closed: true)
        let p2Crest = pathLayer2(closed: false)

        // Tactile dual-stage paper-cut shadow cast upward onto Layer 1
        c.saveGState()
        c.setShadow(offset: CGSize(width: -2 * scale, height: 10 * scale), blur: 32 * scale, color: hexColor(0x611216, alpha: 0.36))
        c.addPath(p2Fill)
        c.setFillColor(hexColor(0xD94126, alpha: 1.0))
        c.fillPath()
        c.restoreGState()

        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: 2.5 * scale), blur: 9.5 * scale, color: hexColor(0x450A11, alpha: 0.40))
        c.addPath(p2Fill)
        c.setFillColor(hexColor(0xD94126, alpha: 1.0))
        c.fillPath()
        c.restoreGState()

        c.saveGState()
        c.addPath(p2Fill)
        c.clip()
        let l2Grad = makeGradient([
            (0.0, 0xE44D2B, 1.0),
            (0.32, 0xD94126, 1.0),
            (0.74, 0xBF3022, 1.0),
            (1.0, 0xAD2720, 1.0)
        ])
        c.drawLinearGradient(
            l2Grad,
            start: CGPoint(x: 690, y: 422),
            end: CGPoint(x: 555, y: 635),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )

        let l2Sheen = makeGradient([
            (0.0, 0xFF8350, 0.22),
            (0.56, 0xE8502C, 0.07),
            (1.0, 0xD94126, 0.0)
        ])
        c.drawRadialGradient(
            l2Sheen,
            startCenter: CGPoint(x: 702, y: 442), startRadius: 0,
            endCenter: CGPoint(x: 702, y: 442), endRadius: 225,
            options: []
        )

        let l2Rim = makeGradient([
            (0.0, 0xFF9A68, 0.08),
            (0.36, 0xFFBA88, 0.88),
            (0.74, 0xFFA36E, 0.66),
            (1.0, 0xE45A38, 0.16)
        ])
        strokePathWithGradient(
            in: c, path: p2Crest, lineWidth: 4.5, gradient: l2Rim,
            start: CGPoint(x: 350, y: 535), end: CGPoint(x: 825, y: 438)
        )
        c.restoreGState()

        // 3E. LAYER 3 — Deep Canyon Wall (Rich Volcanic Crimson-Burgundy)
        let p3Fill = pathLayer3(closed: true)
        let p3Crest = pathLayer3(closed: false)

        c.saveGState()
        c.setShadow(offset: CGSize(width: 2 * scale, height: 12 * scale), blur: 36 * scale, color: hexColor(0x330613, alpha: 0.48))
        c.addPath(p3Fill)
        c.setFillColor(hexColor(0x8A1C2B, alpha: 1.0))
        c.fillPath()
        c.restoreGState()

        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: 3 * scale), blur: 10.5 * scale, color: hexColor(0x22040D, alpha: 0.48))
        c.addPath(p3Fill)
        c.setFillColor(hexColor(0x8A1C2B, alpha: 1.0))
        c.fillPath()
        c.restoreGState()

        c.saveGState()
        c.addPath(p3Fill)
        c.clip()
        let l3Grad = makeGradient([
            (0.0, 0x9A2331, 1.0),
            (0.34, 0x8A1C2B, 1.0),
            (0.74, 0x701627, 1.0),
            (1.0, 0x5E1224, 1.0)
        ])
        c.drawLinearGradient(
            l3Grad,
            start: CGPoint(x: 300, y: 494),
            end: CGPoint(x: 465, y: 698),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )

        let l3Glow = makeGradient([
            (0.0, 0xCA3A44, 0.22),
            (0.58, 0x8A1C2B, 0.06),
            (1.0, 0x5E1224, 0.0)
        ])
        c.drawRadialGradient(
            l3Glow,
            startCenter: CGPoint(x: 295, y: 522), startRadius: 0,
            endCenter: CGPoint(x: 295, y: 522), endRadius: 205,
            options: []
        )

        let l3Rim = makeGradient([
            (0.0, 0xF27660, 0.58),
            (0.34, 0xF2715C, 0.78),
            (0.72, 0xC84046, 0.32),
            (1.0, 0x8A1C2B, 0.05)
        ])
        strokePathWithGradient(
            in: c, path: p3Crest, lineWidth: 4.2, gradient: l3Rim,
            start: CGPoint(x: 190, y: 504), end: CGPoint(x: 640, y: 624)
        )
        c.restoreGState()

        // 3F. LAYER 4 — Foreground Shadow Base (Deep Obsidian Plum)
        let p4Fill = pathLayer4(closed: true)
        let p4Crest = pathLayer4(closed: false)

        c.saveGState()
        c.setShadow(offset: CGSize(width: -2 * scale, height: 12 * scale), blur: 38 * scale, color: hexColor(0x14020A, alpha: 0.62))
        c.addPath(p4Fill)
        c.setFillColor(hexColor(0x360D1D, alpha: 1.0))
        c.fillPath()
        c.restoreGState()

        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: 3 * scale), blur: 10 * scale, color: hexColor(0x100208, alpha: 0.56))
        c.addPath(p4Fill)
        c.setFillColor(hexColor(0x360D1D, alpha: 1.0))
        c.fillPath()
        c.restoreGState()

        c.saveGState()
        c.addPath(p4Fill)
        c.clip()
        let l4Grad = makeGradient([
            (0.0, 0x451226, 1.0),
            (0.28, 0x360D1D, 1.0),
            (0.68, 0x230815, 1.0),
            (1.0, 0x190510, 1.0)
        ])
        c.drawLinearGradient(
            l4Grad,
            start: CGPoint(x: 615, y: 588),
            end: CGPoint(x: 495, y: 834),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )

        let l4Rim = makeGradient([
            (0.0, 0x7D243C, 0.22),
            (0.48, 0xB33C58, 0.62),
            (0.80, 0x962E48, 0.52),
            (1.0, 0x4A1226, 0.14)
        ])
        strokePathWithGradient(
            in: c, path: p4Crest, lineWidth: 3.8, gradient: l4Rim,
            start: CGPoint(x: 230, y: 676), end: CGPoint(x: 825, y: 594)
        )
        c.restoreGState()

        // 3G. Subtle Spherical Lighting Wash & Limb Shading
        let sunWash = makeGradient([
            (0.0, 0xFFE4BC, 0.13),
            (0.48, 0xFFB678, 0.035),
            (1.0, 0xFF7849, 0.0)
        ])
        c.drawRadialGradient(
            sunWash,
            startCenter: CGPoint(x: 388, y: 364), startRadius: 0,
            endCenter: CGPoint(x: 388, y: 364), endRadius: 320,
            options: []
        )

        let limbShade = makeGradient([
            (0.68, 0x14040C, 0.0),
            (0.88, 0x12030A, 0.18),
            (1.0, 0x0A0207, 0.46)
        ])
        c.drawRadialGradient(
            limbShade,
            startCenter: CGPoint(x: 474, y: 462), startRadius: 0,
            endCenter: CGPoint(x: 474, y: 462), endRadius: 372,
            options: []
        )

        // Tight top-left inner atmospheric sheen inside medallion
        let innerGlowPath = CGPath(ellipseIn: CGRect(x: 512 - 316.5, y: 512 - 316.5, width: 633, height: 633), transform: nil)
        let innerGlowGrad = makeGradient([
            (0.0, 0xFFEAD0, 0.32),
            (0.52, 0xFFC478, 0.08),
            (1.0, 0xFFC478, 0.0)
        ])
        strokePathWithGradient(
            in: c, path: innerGlowPath, lineWidth: 6.0, gradient: innerGlowGrad,
            start: CGPoint(x: 305, y: 282), end: CGPoint(x: 520, y: 495)
        )

        c.restoreGState() // End medallion clip

        // 4. Delicate Luminous Top-Left Warm Specular Rim
        let rimPath = CGPath(ellipseIn: CGRect(x: 512 - 319, y: 512 - 319, width: 638, height: 638), transform: nil)
        let rimGrad = makeGradient([
            (0.0, 0xFFF2DC, 0.82),
            (0.22, 0xFFCA8F, 0.46),
            (0.46, 0xDA634C, 0.12),
            (0.76, 0x5B142C, 0.16),
            (1.0, 0x2D0A1A, 0.34)
        ])
        strokePathWithGradient(
            in: c, path: rimPath, lineWidth: 2.6, gradient: rimGrad,
            start: CGPoint(x: 282, y: 268), end: CGPoint(x: 742, y: 756)
        )
    }
}

/// Deterministic ~2% editorial matte surface grain (avoids 8-bit gradient banding & adds tactile warmth)
func makeMatteGrainImage(size: Int) -> CGImage? {
    var pixels = [UInt8](repeating: 0, count: size * size * 4)
    var state: UInt64 = 0x9E3779B97F4A7C15
    for i in 0..<(size * size) {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        let n = UInt8((state >> 56) & 0xFF)
        let idx = i * 4
        pixels[idx] = n
        pixels[idx + 1] = n
        pixels[idx + 2] = n
        pixels[idx + 3] = 255
    }
    guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
    return CGImage(
        width: size,
        height: size,
        bitsPerComponent: 8,
        bitsPerPixel: 32,
        bytesPerRow: size * 4,
        space: srgbSpace,
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        provider: provider,
        decode: nil,
        shouldInterpolate: true,
        intent: .defaultIntent
    )
}

let cachedGrain512 = makeMatteGrainImage(size: 512)

func drawMatteGrain(in ctx: CGContext, box: CGRect) {
    guard let grain = cachedGrain512 else { return }
    ctx.saveGState()
    ctx.setBlendMode(.overlay)
    ctx.setAlpha(0.032)
    ctx.draw(grain, in: box)
    ctx.restoreGState()
}

// MARK: - Composite Renderer (macOS App Icon Grid: 824x824 Continuous Squircle in 1024x1024)

func renderMasterComposite(size: Int, applyMacSquircleMask: Bool) -> CGImage? {
    let ctx = makeContext(size: size)
    let sz = CGFloat(size)
    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // Official Apple macOS App Icon Grid: 100px outer margin on 1024px canvas -> 824x824 squircle
    let inset: CGFloat = applyMacSquircleMask ? sz * (100.0 / 1024.0) : 0.0
    let box = CGRect(x: inset, y: inset, width: sz - inset * 2, height: sz - inset * 2)
    let squircle = appleSquirclePath(in: box)

    if applyMacSquircleMask {
        // Authentic macOS multi-stage icon drop shadow (stays safely inside the 100px margin)
        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -sz * (14.0 / 1024.0)),
            blur: sz * (30.0 / 1024.0),
            color: hexColor(0x000000, alpha: 0.36)
        )
        ctx.addPath(squircle)
        ctx.setFillColor(hexColor(0x0D0710, alpha: 1.0))
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -sz * (4.0 / 1024.0)),
            blur: sz * (10.0 / 1024.0),
            color: hexColor(0x000000, alpha: 0.22)
        )
        ctx.addPath(squircle)
        ctx.setFillColor(hexColor(0x0D0710, alpha: 1.0))
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(squircle)
        ctx.clip()
    }

    drawBackdropLayer(in: ctx, box: box)
    drawMartianHaloLayer(in: ctx, box: box)
    drawMedallionLayer(in: ctx, box: box, includeDropShadow: true)
    drawMatteGrain(in: ctx, box: box)

    if applyMacSquircleMask {
        // Subtle macOS Liquid Glass inner edge rim along the squircle perimeter
        let innerBox = box.insetBy(dx: box.width * 0.0018, dy: box.width * 0.0018)
        let innerSquircle = appleSquirclePath(in: innerBox)
        let bezelGrad = makeGradient([
            (0.0, 0xFFF5EC, 0.28),
            (0.35, 0xFFE6D4, 0.11),
            (0.75, 0xFFFFFF, 0.05),
            (1.0, 0xFFFFFF, 0.14)
        ])
        strokePathWithGradient(
            in: ctx,
            path: innerSquircle,
            lineWidth: max(1.0, box.width * 0.0034),
            gradient: bezelGrad,
            start: CGPoint(x: box.midX, y: box.maxY),
            end: CGPoint(x: box.midX, y: box.minY)
        )
        ctx.restoreGState()
    }

    return ctx.makeImage()
}

/// Downsample master 1024px render cleanly to any smaller iconset size via high-quality CoreImage Lanczos
/// so small macOS Dock / Finder / Spotlight icons (16px, 32px, 64px) stay razor-sharp with zero aliasing.
func downsampleImage(_ master: CGImage, to targetSize: Int) -> CGImage? {
    if master.width == targetSize && master.height == targetSize {
        return master
    }
    let scale = Double(targetSize) / Double(master.width)
    let ciInput = CIImage(cgImage: master)
    guard let lanczos = CIFilter(name: "CILanczosScaleTransform") else {
        let ctx = makeContext(size: targetSize)
        ctx.interpolationQuality = .high
        ctx.draw(master, in: CGRect(x: 0, y: 0, width: targetSize, height: targetSize))
        return ctx.makeImage()
    }
    lanczos.setValue(ciInput, forKey: kCIInputImageKey)
    lanczos.setValue(scale, forKey: kCIInputScaleKey)
    lanczos.setValue(1.0, forKey: kCIInputAspectRatioKey)
    guard let ciOutput = lanczos.outputImage else { return nil }
    let ciContext = CIContext(options: [
        .workingColorSpace: p3Space,
        .outputColorSpace: p3Space
    ])
    return ciContext.createCGImage(
        ciOutput,
        from: CGRect(x: 0, y: 0, width: targetSize, height: targetSize)
    )
}

// 1. Render master 1024px macOS icon + all 10 Apple .iconset sizes
guard let master1024 = renderMasterComposite(size: 1024, applyMacSquircleMask: true) else {
    fputs("Failed to render master 1024px AppIcon\n", stderr)
    exit(1)
}

try savePNG(master1024, to: assetsIconDir.appendingPathComponent("AppIcon-1024.png"))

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
    if let img = downsampleImage(master1024, to: px) {
        try savePNG(img, to: iconsetDir.appendingPathComponent(name))
    }
}

// 2. Render truly separated, unmasked full-bleed Icon Composer layers (for macOS 26/27 Liquid Glass!)
let fullBox = CGRect(x: 0, y: 0, width: 1024, height: 1024)

let haloCtx = makeContext(size: 1024)
drawMartianHaloLayer(in: haloCtx, box: fullBox)
if let haloImg = haloCtx.makeImage() {
    try savePNG(haloImg, to: iconComposerAssetsDir.appendingPathComponent("martian-halo.png"))
}

let crestCtx = makeContext(size: 1024)
drawMedallionLayer(in: crestCtx, box: fullBox, includeDropShadow: false)
if let crestImg = crestCtx.makeImage() {
    try savePNG(crestImg, to: iconComposerAssetsDir.appendingPathComponent("martian-crest.png"))
}

let iconJson = """
{
  "fill" : {
    "linear-gradient" : [
      "display-p3:0.13333,0.08235,0.14902,1.00000",
      "display-p3:0.05098,0.02745,0.06275,1.00000"
    ]
  },
  "groups" : [
    {
      "layers" : [
        {
          "glass" : false,
          "image-name" : "martian-halo.png",
          "name" : "martian-halo"
        }
      ]
    },
    {
      "layers" : [
        {
          "glass" : true,
          "image-name" : "martian-crest.png",
          "name" : "martian-crest"
        }
      ],
      "shadow" : {
        "kind" : "neutral",
        "opacity" : 0.50
      },
      "specular" : true,
      "translucency" : {
        "enabled" : true,
        "value" : 0.22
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
print("Generated Martian Canyon Topographic Crest AppIcon.icns, AppIcon-1024.png, and layered AppIcon.icon!")
