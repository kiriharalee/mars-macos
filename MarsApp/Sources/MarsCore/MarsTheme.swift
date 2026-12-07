import SwiftUI
import AppKit
import CoreText

// MARK: - Cursor Style, Blink Mode, Visual FX & Liquid Glass Style

public enum MarsCursorStyle: String, CaseIterable, Identifiable, Sendable, Codable {
    case bar = "bar"
    case thickBar = "thick_bar"
    case block = "block"
    case hollowBlock = "hollow_block"
    case underline = "underline"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .bar: return "Sleek Bar"
        case .thickBar: return "Bold Pill"
        case .block: return "Terminal Block"
        case .hollowBlock: return "Hollow Frame"
        case .underline: return "Underline Beam"
        }
    }

    public var shortLabel: String {
        switch self {
        case .bar: return "Bar"
        case .thickBar: return "Pill"
        case .block: return "Block"
        case .hollowBlock: return "Frame"
        case .underline: return "Line"
        }
    }

    public var symbolName: String {
        switch self {
        case .bar: return "character.cursor.ibeam"
        case .thickBar: return "rectangle.portrait.fill"
        case .block: return "square.fill"
        case .hollowBlock: return "square"
        case .underline: return "underline"
        }
    }
}

public enum MarsCursorBlinkMode: String, CaseIterable, Identifiable, Sendable, Codable {
    case smoothPulse = "smooth_pulse"
    case classicBlink = "classic_blink"
    case solid = "solid"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .smoothPulse: return "Smooth Breathe"
        case .classicBlink: return "Classic Blink"
        case .solid: return "Solid (No Blink)"
        }
    }

    public var shortLabel: String {
        switch self {
        case .smoothPulse: return "Breathe"
        case .classicBlink: return "Blink"
        case .solid: return "Solid"
        }
    }
}

public enum MarsCursorTrailStyle: String, CaseIterable, Identifiable, Sendable, Codable {
    case comet = "comet"
    case elastic = "elastic"
    case ghosts = "ghosts"
    case laser = "laser"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .comet: return "Luminous Comet"
        case .elastic: return "Elastic Ribbon"
        case .ghosts: return "Ghost Echoes"
        case .laser: return "Plasma Beam"
        }
    }

    public var shortLabel: String {
        switch self {
        case .comet: return "Comet"
        case .elastic: return "Elastic"
        case .ghosts: return "Echoes"
        case .laser: return "Beam"
        }
    }

    public var symbolName: String {
        switch self {
        case .comet: return "sparkle"
        case .elastic: return "wind"
        case .ghosts: return "square.stack.3d.down.right"
        case .laser: return "bolt.horizontal.fill"
        }
    }
}

public enum MarsKeystrokeFXStyle: String, CaseIterable, Identifiable, Sendable, Codable {
    case ember = "ember"
    case ripple = "ripple"
    case prism = "prism"
    case binary = "binary"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .ember: return "Ember Sparks"
        case .ripple: return "Halo Ripple"
        case .prism: return "Syntax Prisms"
        case .binary: return "Bit Burst (0/1)"
        }
    }

    public var shortLabel: String {
        switch self {
        case .ember: return "Embers"
        case .ripple: return "Ripple"
        case .prism: return "Prisms"
        case .binary: return "Bits"
        }
    }

    public var symbolName: String {
        switch self {
        case .ember: return "flame.fill"
        case .ripple: return "circle.circle"
        case .prism: return "diamond.fill"
        case .binary: return "number.square"
        }
    }
}

public enum MarsCursorGlowIntensity: String, CaseIterable, Identifiable, Sendable, Codable {
    case off = "off"
    case subtle = "subtle"
    case balanced = "balanced"
    case vivid = "vivid"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .off: return "Off"
        case .subtle: return "Subtle"
        case .balanced: return "Balanced"
        case .vivid: return "Vivid"
        }
    }

    public var shadowRadius: CGFloat {
        switch self {
        case .off: return 0
        case .subtle: return 3.0
        case .balanced: return 5.5
        case .vivid: return 9.0
        }
    }

    public var shadowAlpha: CGFloat {
        switch self {
        case .off: return 0
        case .subtle: return 0.42
        case .balanced: return 0.72
        case .vivid: return 0.96
        }
    }

    public var innerCoreOpacity: CGFloat {
        switch self {
        case .off: return 0
        case .subtle: return 0.25
        case .balanced: return 0.48
        case .vivid: return 0.72
        }
    }
}

public enum MarsGlassStyle: String, CaseIterable, Identifiable, Sendable, Codable {
    case crystal = "crystal"
    case balanced = "balanced"
    case frosted = "frosted"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .crystal: return "Crystal"
        case .balanced: return "Balanced"
        case .frosted: return "Frosted"
        }
    }

    public var subtitle: String {
        switch self {
        case .crystal: return "Luminous translucency with crisp specular highlights"
        case .balanced: return "Apple HIG depth balancing clarity and refraction"
        case .frosted: return "Higher tint density for maximum reading contrast"
        }
    }

    /// Tint opacity applied over `.glassEffect(.regular)` for floating overlays (autocomplete, tour, banners).
    public var floatingTintOpacity: Double {
        switch self {
        case .crystal: return 0.28
        case .balanced: return 0.46
        case .frosted: return 0.72
        }
    }

    /// Tint opacity blended over `.ultraThinMaterial` for pane headers & status bars.
    public var barTintOpacity: Double {
        switch self {
        case .crystal: return 0.42
        case .balanced: return 0.62
        case .frosted: return 0.84
        }
    }

    /// Subtle theme tint laid inside the native Liquid Glass inspector column.
    public var inspectorTintOpacity: Double {
        switch self {
        case .crystal: return 0.04
        case .balanced: return 0.10
        case .frosted: return 0.24
        }
    }

    /// Subtle ambient top-edge accent aura so floating toolbars, sidebars & inspector refract rich color.
    public var ambientAuraOpacity: Double {
        switch self {
        case .crystal: return 0.14
        case .balanced: return 0.09
        case .frosted: return 0.045
        }
    }

    /// Specular rim highlight alpha on custom Liquid Glass surfaces.
    public var specularStrokeOpacity: Double {
        switch self {
        case .crystal: return 0.26
        case .balanced: return 0.18
        case .frosted: return 0.12
        }
    }
}

// MARK: - Theme Color Roles (Categorized for Theme Studio UI)

public enum MarsThemeColorGroup: String, CaseIterable, Identifiable, Sendable {
    case surfaces = "Surfaces"
    case syntax = "Syntax"
    case highlights = "Highlights"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .surfaces: return "Surfaces & Chrome"
        case .syntax: return "Syntax Palette"
        case .highlights: return "Selection & Highlights"
        }
    }
}

public enum MarsThemeColorRole: String, CaseIterable, Identifiable, Sendable {
    // Surfaces
    case accent
    case canvas
    case gutter
    case surface
    case elevated
    case caret
    case mutedText

    // Syntax
    case text
    case comment
    case directive
    case opcode
    case register
    case label
    case string
    case number

    // Highlights
    case selection
    case searchMatch
    case pcHighlight
    case regChange
    case dataChange

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .accent: return "Accent"
        case .canvas: return "Editor Canvas"
        case .gutter: return "Line Gutter"
        case .surface: return "Panel Surface"
        case .elevated: return "Elevated Surface"
        case .caret: return "Cursor Caret"
        case .mutedText: return "Muted UI Text"
        case .text: return "Primary Text"
        case .comment: return "Comments"
        case .directive: return "Directives"
        case .opcode: return "Opcodes"
        case .register: return "Registers"
        case .label: return "Labels"
        case .string: return "Strings & Chars"
        case .number: return "Numbers"
        case .selection: return "Editor Selection"
        case .searchMatch: return "Search Match"
        case .pcHighlight: return "Active PC Row"
        case .regChange: return "Register Change"
        case .dataChange: return "Memory Change"
        }
    }

    public var group: MarsThemeColorGroup {
        switch self {
        case .accent, .canvas, .gutter, .surface, .elevated, .caret, .mutedText:
            return .surfaces
        case .text, .comment, .directive, .opcode, .register, .label, .string, .number:
            return .syntax
        case .selection, .searchMatch, .pcHighlight, .regChange, .dataChange:
            return .highlights
        }
    }

    public static func roles(in group: MarsThemeColorGroup) -> [MarsThemeColorRole] {
        allCases.filter { $0.group == group }
    }
}

// MARK: - Curated All-Dark Liquid Glass Themes

public struct MarsTheme: Identifiable, Hashable, Sendable, Codable {
    public var id: String
    public var name: String
    public var tagline: String

    // Hex colors (all dark-tuned for macOS Liquid Glass)
    public var accentHex: UInt32
    public var canvasHex: UInt32
    public var gutterHex: UInt32
    public var surfaceHex: UInt32
    public var elevatedHex: UInt32
    public var caretHex: UInt32

    // Syntax highlighting palette
    public var textHex: UInt32
    public var commentHex: UInt32
    public var directiveHex: UInt32
    public var opcodeHex: UInt32
    public var registerHex: UInt32
    public var labelHex: UInt32
    public var stringHex: UInt32
    public var numberHex: UInt32

    // Semantic highlight tints
    public var pcHighlightHex: UInt32
    public var regChangeHex: UInt32
    public var dataChangeHex: UInt32

    // Selection, search match, muted text & custom metadata
    public var selectionHex: UInt32
    public var searchMatchHex: UInt32
    public var mutedTextHex: UInt32
    public var isCustom: Bool

    public init(
        id: String,
        name: String,
        tagline: String,
        accentHex: UInt32,
        canvasHex: UInt32,
        gutterHex: UInt32,
        surfaceHex: UInt32,
        elevatedHex: UInt32,
        caretHex: UInt32,
        textHex: UInt32,
        commentHex: UInt32,
        directiveHex: UInt32,
        opcodeHex: UInt32,
        registerHex: UInt32,
        labelHex: UInt32,
        stringHex: UInt32,
        numberHex: UInt32,
        pcHighlightHex: UInt32,
        regChangeHex: UInt32,
        dataChangeHex: UInt32,
        selectionHex: UInt32? = nil,
        searchMatchHex: UInt32? = nil,
        mutedTextHex: UInt32? = nil,
        isCustom: Bool = false
    ) {
        self.id = id
        self.name = name
        self.tagline = tagline
        self.accentHex = accentHex & 0xFFFFFF
        self.canvasHex = canvasHex & 0xFFFFFF
        self.gutterHex = gutterHex & 0xFFFFFF
        self.surfaceHex = surfaceHex & 0xFFFFFF
        self.elevatedHex = elevatedHex & 0xFFFFFF
        self.caretHex = caretHex & 0xFFFFFF
        self.textHex = textHex & 0xFFFFFF
        self.commentHex = commentHex & 0xFFFFFF
        self.directiveHex = directiveHex & 0xFFFFFF
        self.opcodeHex = opcodeHex & 0xFFFFFF
        self.registerHex = registerHex & 0xFFFFFF
        self.labelHex = labelHex & 0xFFFFFF
        self.stringHex = stringHex & 0xFFFFFF
        self.numberHex = numberHex & 0xFFFFFF
        self.pcHighlightHex = pcHighlightHex & 0xFFFFFF
        self.regChangeHex = regChangeHex & 0xFFFFFF
        self.dataChangeHex = dataChangeHex & 0xFFFFFF
        self.selectionHex = (selectionHex ?? MarsTheme.blendHex(canvasHex, with: accentHex, alpha: 0.34)) & 0xFFFFFF
        self.searchMatchHex = (searchMatchHex ?? 0xF5C242) & 0xFFFFFF
        self.mutedTextHex = (mutedTextHex ?? 0xA0A7B8) & 0xFFFFFF
        self.isCustom = isCustom
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, tagline
        case accentHex, canvasHex, gutterHex, surfaceHex, elevatedHex, caretHex
        case textHex, commentHex, directiveHex, opcodeHex, registerHex, labelHex, stringHex, numberHex
        case pcHighlightHex, regChangeHex, dataChangeHex
        case selectionHex, searchMatchHex, mutedTextHex, isCustom
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = MarsTheme.builtIn[0]
        let decodedCanvas = (try c.decodeIfPresent(UInt32.self, forKey: .canvasHex) ?? fallback.canvasHex) & 0xFFFFFF
        let decodedAccent = (try c.decodeIfPresent(UInt32.self, forKey: .accentHex) ?? fallback.accentHex) & 0xFFFFFF

        self.id = try c.decodeIfPresent(String.self, forKey: .id) ?? "custom_\(UUID().uuidString.prefix(8))"
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Custom Theme"
        self.tagline = try c.decodeIfPresent(String.self, forKey: .tagline) ?? "Custom dark workspace theme"
        self.accentHex = decodedAccent
        self.canvasHex = decodedCanvas
        self.gutterHex = (try c.decodeIfPresent(UInt32.self, forKey: .gutterHex) ?? fallback.gutterHex) & 0xFFFFFF
        self.surfaceHex = (try c.decodeIfPresent(UInt32.self, forKey: .surfaceHex) ?? fallback.surfaceHex) & 0xFFFFFF
        self.elevatedHex = (try c.decodeIfPresent(UInt32.self, forKey: .elevatedHex) ?? fallback.elevatedHex) & 0xFFFFFF
        self.caretHex = (try c.decodeIfPresent(UInt32.self, forKey: .caretHex) ?? decodedAccent) & 0xFFFFFF
        self.textHex = (try c.decodeIfPresent(UInt32.self, forKey: .textHex) ?? fallback.textHex) & 0xFFFFFF
        self.commentHex = (try c.decodeIfPresent(UInt32.self, forKey: .commentHex) ?? fallback.commentHex) & 0xFFFFFF
        self.directiveHex = (try c.decodeIfPresent(UInt32.self, forKey: .directiveHex) ?? fallback.directiveHex) & 0xFFFFFF
        self.opcodeHex = (try c.decodeIfPresent(UInt32.self, forKey: .opcodeHex) ?? fallback.opcodeHex) & 0xFFFFFF
        self.registerHex = (try c.decodeIfPresent(UInt32.self, forKey: .registerHex) ?? fallback.registerHex) & 0xFFFFFF
        self.labelHex = (try c.decodeIfPresent(UInt32.self, forKey: .labelHex) ?? fallback.labelHex) & 0xFFFFFF
        self.stringHex = (try c.decodeIfPresent(UInt32.self, forKey: .stringHex) ?? fallback.stringHex) & 0xFFFFFF
        self.numberHex = (try c.decodeIfPresent(UInt32.self, forKey: .numberHex) ?? fallback.numberHex) & 0xFFFFFF
        self.pcHighlightHex = (try c.decodeIfPresent(UInt32.self, forKey: .pcHighlightHex) ?? decodedAccent) & 0xFFFFFF
        self.regChangeHex = (try c.decodeIfPresent(UInt32.self, forKey: .regChangeHex) ?? fallback.regChangeHex) & 0xFFFFFF
        self.dataChangeHex = (try c.decodeIfPresent(UInt32.self, forKey: .dataChangeHex) ?? fallback.dataChangeHex) & 0xFFFFFF
        self.selectionHex = (try c.decodeIfPresent(UInt32.self, forKey: .selectionHex) ?? MarsTheme.blendHex(decodedCanvas, with: decodedAccent, alpha: 0.34)) & 0xFFFFFF
        self.searchMatchHex = (try c.decodeIfPresent(UInt32.self, forKey: .searchMatchHex) ?? 0xF5C242) & 0xFFFFFF
        self.mutedTextHex = (try c.decodeIfPresent(UInt32.self, forKey: .mutedTextHex) ?? 0xA0A7B8) & 0xFFFFFF
        self.isCustom = try c.decodeIfPresent(Bool.self, forKey: .isCustom) ?? false
    }

    // MARK: - SwiftUI Colors

    public var accentColor: Color { Color(hex: accentHex) }
    public var canvasColor: Color { Color(hex: canvasHex) }
    public var gutterColor: Color { Color(hex: gutterHex) }
    public var surfaceColor: Color { Color(hex: surfaceHex) }
    public var elevatedColor: Color { Color(hex: elevatedHex) }
    public var caretColor: Color { Color(hex: caretHex) }
    public var textColor: Color { Color(hex: textHex) }
    public var commentColor: Color { Color(hex: commentHex) }
    public var directiveColor: Color { Color(hex: directiveHex) }
    public var opcodeColor: Color { Color(hex: opcodeHex) }
    public var registerColor: Color { Color(hex: registerHex) }
    public var labelColor: Color { Color(hex: labelHex) }
    public var stringColor: Color { Color(hex: stringHex) }
    public var numberColor: Color { Color(hex: numberHex) }
    public var pcHighlightColor: Color { Color(hex: pcHighlightHex) }
    public var regChangeColor: Color { Color(hex: regChangeHex) }
    public var dataChangeColor: Color { Color(hex: dataChangeHex) }
    public var selectionColor: Color { Color(hex: selectionHex) }
    public var searchMatchColor: Color { Color(hex: searchMatchHex) }
    public var mutedTextColor: Color { Color(hex: mutedTextHex) }

    /// Automatically chooses dark ink (`0x0B0E14`) or crisp white (`0xFFFFFF`)
    /// so button labels placed on `accentColor` always achieve maximum WCAG contrast (>= 4.5:1).
    public var accentButtonForegroundHex: UInt32 {
        let darkInk: UInt32 = 0x0B0E14
        let whiteInk: UInt32 = 0xFFFFFF
        return Self.contrastRatio(accentHex, darkInk) >= Self.contrastRatio(accentHex, whiteInk)
            ? darkInk
            : whiteInk
    }

    public var accentButtonForegroundColor: Color {
        accentButtonForegroundHex == 0xFFFFFF ? .white : Color(hex: 0x0B0E14)
    }

    // MARK: - AppKit NSColors

    public var canvasNSColor: NSColor { NSColor(hex: canvasHex) }
    public var gutterNSColor: NSColor { NSColor(hex: gutterHex) }
    public var surfaceNSColor: NSColor { NSColor(hex: surfaceHex) }
    public var elevatedNSColor: NSColor { NSColor(hex: elevatedHex) }
    public var accentNSColor: NSColor { NSColor(hex: accentHex) }
    public var caretNSColor: NSColor { NSColor(hex: caretHex) }
    public var textNSColor: NSColor { NSColor(hex: textHex) }
    public var commentNSColor: NSColor { NSColor(hex: commentHex) }
    public var directiveNSColor: NSColor { NSColor(hex: directiveHex) }
    public var opcodeNSColor: NSColor { NSColor(hex: opcodeHex) }
    public var registerNSColor: NSColor { NSColor(hex: registerHex) }
    public var labelNSColor: NSColor { NSColor(hex: labelHex) }
    public var stringNSColor: NSColor { NSColor(hex: stringHex) }
    public var numberNSColor: NSColor { NSColor(hex: numberHex) }
    public var selectionNSColor: NSColor { NSColor(hex: selectionHex) }
    public var searchMatchNSColor: NSColor { NSColor(hex: searchMatchHex) }
    public var mutedTextNSColor: NSColor { NSColor(hex: mutedTextHex) }

    public var swatchColors: [Color] {
        [Color(hex: canvasHex), Color(hex: accentHex), Color(hex: opcodeHex), Color(hex: registerHex), Color(hex: labelHex)]
    }

    // MARK: - Role Accessors & Customization

    public func hex(for role: MarsThemeColorRole) -> UInt32 {
        switch role {
        case .accent: return accentHex
        case .canvas: return canvasHex
        case .gutter: return gutterHex
        case .surface: return surfaceHex
        case .elevated: return elevatedHex
        case .caret: return caretHex
        case .mutedText: return mutedTextHex
        case .text: return textHex
        case .comment: return commentHex
        case .directive: return directiveHex
        case .opcode: return opcodeHex
        case .register: return registerHex
        case .label: return labelHex
        case .string: return stringHex
        case .number: return numberHex
        case .selection: return selectionHex
        case .searchMatch: return searchMatchHex
        case .pcHighlight: return pcHighlightHex
        case .regChange: return regChangeHex
        case .dataChange: return dataChangeHex
        }
    }

    public mutating func setHex(_ hex: UInt32, for role: MarsThemeColorRole) {
        let masked = hex & 0xFFFFFF
        switch role {
        case .accent: accentHex = masked
        case .canvas: canvasHex = masked
        case .gutter: gutterHex = masked
        case .surface: surfaceHex = masked
        case .elevated: elevatedHex = masked
        case .caret: caretHex = masked
        case .mutedText: mutedTextHex = masked
        case .text: textHex = masked
        case .comment: commentHex = masked
        case .directive: directiveHex = masked
        case .opcode: opcodeHex = masked
        case .register: registerHex = masked
        case .label: labelHex = masked
        case .string: stringHex = masked
        case .number: numberHex = masked
        case .selection: selectionHex = masked
        case .searchMatch: searchMatchHex = masked
        case .pcHighlight: pcHighlightHex = masked
        case .regChange: regChangeHex = masked
        case .dataChange: dataChangeHex = masked
        }
    }

    public func withHex(_ hex: UInt32, for role: MarsThemeColorRole) -> MarsTheme {
        var copy = self
        copy.setHex(hex, for: role)
        return copy
    }

    public func duplicatedAsCustom(name: String, id: String? = nil) -> MarsTheme {
        var copy = self
        copy.id = id ?? "custom_\(UUID().uuidString.lowercased().prefix(12))"
        copy.name = name
        copy.tagline = "Custom theme based on \(self.name)"
        copy.isCustom = true
        return copy
    }

    // MARK: - WCAG 2.1 Luminance, Contrast & Hex Utilities

    public static func relativeLuminance(hex: UInt32) -> Double {
        func linearize(_ channel: UInt32) -> Double {
            let c = Double(channel & 0xFF) / 255.0
            return c <= 0.03928 ? (c / 12.92) : pow((c + 0.055) / 1.055, 2.4)
        }
        let r = linearize(hex >> 16)
        let g = linearize(hex >> 8)
        let b = linearize(hex)
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    public static func contrastRatio(_ hex1: UInt32, _ hex2: UInt32) -> Double {
        let l1 = relativeLuminance(hex: hex1)
        let l2 = relativeLuminance(hex: hex2)
        let hi = max(l1, l2)
        let lo = min(l1, l2)
        return (hi + 0.05) / (lo + 0.05)
    }

    public static func blendHex(_ base: UInt32, with overlay: UInt32, alpha: Double) -> UInt32 {
        let a = max(0.0, min(1.0, alpha))
        let r1 = Double((base >> 16) & 0xFF), g1 = Double((base >> 8) & 0xFF), b1 = Double(base & 0xFF)
        let r2 = Double((overlay >> 16) & 0xFF), g2 = Double((overlay >> 8) & 0xFF), b2 = Double(overlay & 0xFF)
        let r = UInt32((r1 * (1.0 - a) + r2 * a).rounded()) & 0xFF
        let g = UInt32((g1 * (1.0 - a) + g2 * a).rounded()) & 0xFF
        let b = UInt32((b1 * (1.0 - a) + b2 * a).rounded()) & 0xFF
        return (r << 16) | (g << 8) | b
    }

    public static func hexString(_ hex: UInt32) -> String {
        String(format: "#%06X", hex & 0xFFFFFF)
    }

    public static func parseHexColor(_ input: String) -> UInt32? {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") {
            s.removeFirst()
        } else if s.hasPrefix("0x") || s.hasPrefix("0X") {
            s.removeFirst(2)
        }
        if s.count == 3 {
            let expanded = s.map { "\($0)\($0)" }.joined()
            return UInt32(expanded, radix: 16)
        }
        guard s.count == 6 else { return nil }
        return UInt32(s, radix: 16)
    }

    // MARK: - Built-in Curated Themes (All WCAG AA >= 4.8:1 comments & >= 4.5:1 muted text)

    public static let builtIn: [MarsTheme] = [
        MarsTheme(
            id: "martian_obsidian",
            name: "Martian Obsidian",
            tagline: "Signature dark volcanic slate with luminous ember accents",
            accentHex: 0xFF5A36,
            canvasHex: 0x110E13,
            gutterHex: 0x0C0A0E,
            surfaceHex: 0x161219,
            elevatedHex: 0x1E1822,
            caretHex: 0xFF6B47,
            textHex: 0xF2ECEE,
            commentHex: 0x78A088,
            directiveHex: 0xD685FF,
            opcodeHex: 0xFF7B54,
            registerHex: 0xFFC56C,
            labelHex: 0x5CE1E6,
            stringHex: 0xFF8CA5,
            numberHex: 0x99B6FF,
            pcHighlightHex: 0xFF5A36,
            regChangeHex: 0x3BD671,
            dataChangeHex: 0x4EA1FF,
            selectionHex: 0x4D2926,
            searchMatchHex: 0xF5C242,
            mutedTextHex: 0xA89EA4
        ),
        MarsTheme(
            id: "midnight_glass",
            name: "Midnight Glass",
            tagline: "Refined Apple dark graphite with electric sapphire highlights",
            accentHex: 0x3898FF,
            canvasHex: 0x101319,
            gutterHex: 0x0C0E13,
            surfaceHex: 0x151922,
            elevatedHex: 0x1C222E,
            caretHex: 0x5AC8FA,
            textHex: 0xEEF2F8,
            commentHex: 0x789B84,
            directiveHex: 0xC882FF,
            opcodeHex: 0x5BA8FF,
            registerHex: 0xFFAC6E,
            labelHex: 0x54D6C4,
            stringHex: 0xFF7D78,
            numberHex: 0xA8C8FF,
            pcHighlightHex: 0x3898FF,
            regChangeHex: 0x32D74B,
            dataChangeHex: 0x64D2FF,
            selectionHex: 0x1E3A5F,
            searchMatchHex: 0xF5C242,
            mutedTextHex: 0x9BA6B8
        ),
        MarsTheme(
            id: "cyberpunk_neon",
            name: "Cyberpunk Neon",
            tagline: "Deep midnight indigo energized with synth magenta & neon cyan",
            accentHex: 0xFF2E97,
            canvasHex: 0x0B0C18,
            gutterHex: 0x080912,
            surfaceHex: 0x101223,
            elevatedHex: 0x171A31,
            caretHex: 0x00F5D4,
            textHex: 0xF0F1FF,
            commentHex: 0x8193CC,
            directiveHex: 0xFF55C4,
            opcodeHex: 0x00E5FF,
            registerHex: 0xFFE066,
            labelHex: 0x7CFF6B,
            stringHex: 0xFF729F,
            numberHex: 0xBD93F9,
            pcHighlightHex: 0xFF2E97,
            regChangeHex: 0x00F5D4,
            dataChangeHex: 0x00C8FF,
            selectionHex: 0x4A1B47,
            searchMatchHex: 0xFFE066,
            mutedTextHex: 0xA0A7CC
        ),
        MarsTheme(
            id: "tokyo_night",
            name: "Tokyo Night",
            tagline: "Iconic twilight indigo with calm periwinkle & peach tones",
            accentHex: 0x7AA2F7,
            canvasHex: 0x16161E,
            gutterHex: 0x121219,
            surfaceHex: 0x1A1B26,
            elevatedHex: 0x24283B,
            caretHex: 0xBB9AF7,
            textHex: 0xC0CAF5,
            commentHex: 0x8594CC,
            directiveHex: 0xBB9AF7,
            opcodeHex: 0x7AA2F7,
            registerHex: 0xFF9E64,
            labelHex: 0x2AC3DE,
            stringHex: 0x9ECE6A,
            numberHex: 0xE0AF68,
            pcHighlightHex: 0x7AA2F7,
            regChangeHex: 0x9ECE6A,
            dataChangeHex: 0x2AC3DE,
            selectionHex: 0x2E3C64,
            searchMatchHex: 0xE0AF68,
            mutedTextHex: 0x9AA5CE
        ),
        MarsTheme(
            id: "nordic_frost",
            name: "Nordic Frost",
            tagline: "Crisp arctic charcoal with glacier cyan & aurora gold",
            accentHex: 0x88C0D0,
            canvasHex: 0x191E27,
            gutterHex: 0x141820,
            surfaceHex: 0x1F2531,
            elevatedHex: 0x293040,
            caretHex: 0x88C0D0,
            textHex: 0xECEFF4,
            commentHex: 0x8FA1BF,
            directiveHex: 0xB48EAD,
            opcodeHex: 0x88C0D0,
            registerHex: 0xEBCB8B,
            labelHex: 0x8FBCBB,
            stringHex: 0xA3BE8C,
            numberHex: 0xD08770,
            pcHighlightHex: 0x88C0D0,
            regChangeHex: 0xA3BE8C,
            dataChangeHex: 0x81A1C1,
            selectionHex: 0x33475B,
            searchMatchHex: 0xEBCB8B,
            mutedTextHex: 0xA3B1C6
        ),
        MarsTheme(
            id: "solar_ember",
            name: "Solar Ember",
            tagline: "Warm espresso dark with ochre gold & terracotta warmth",
            accentHex: 0xFE8019,
            canvasHex: 0x181615,
            gutterHex: 0x131110,
            surfaceHex: 0x1E1B1A,
            elevatedHex: 0x282422,
            caretHex: 0xFABD2F,
            textHex: 0xEBDBB2,
            commentHex: 0xA39385,
            directiveHex: 0xD3869B,
            opcodeHex: 0xFB4934,
            registerHex: 0xFABD2F,
            labelHex: 0x8EC07C,
            stringHex: 0xB8BB26,
            numberHex: 0x83A598,
            pcHighlightHex: 0xFE8019,
            regChangeHex: 0xB8BB26,
            dataChangeHex: 0x83A598,
            selectionHex: 0x4E3320,
            searchMatchHex: 0xFABD2F,
            mutedTextHex: 0xB2A294
        ),
        MarsTheme(
            id: "emerald_terminal",
            name: "Emerald Terminal",
            tagline: "Modern RISC workstation dark with luminous phosphor jade",
            accentHex: 0x2CE59B,
            canvasHex: 0x0A1210,
            gutterHex: 0x070D0B,
            surfaceHex: 0x0E1815,
            elevatedHex: 0x15231E,
            caretHex: 0x34F5A8,
            textHex: 0xE2F6EE,
            commentHex: 0x6CA18F,
            directiveHex: 0x7DD3FC,
            opcodeHex: 0x34E89E,
            registerHex: 0xFBBF24,
            labelHex: 0x2DD4BF,
            stringHex: 0xFDA4AF,
            numberHex: 0xA78BFA,
            pcHighlightHex: 0x2CE59B,
            regChangeHex: 0x34E89E,
            dataChangeHex: 0x38BDF8,
            selectionHex: 0x144536,
            searchMatchHex: 0xFBBF24,
            mutedTextHex: 0x8EB5A7
        )
    ]

    public static var all: [MarsTheme] { builtIn }

    public static func resolved(id: String) -> MarsTheme {
        builtIn.first(where: { $0.id == id }) ?? builtIn[0]
    }
}

// MARK: - Theme Store (Built-in Overrides + Custom Themes + JSON Import/Export)

public struct MarsThemeStore: Equatable, Sendable, Codable {
    public var builtInOverrides: [String: MarsTheme]
    public var customThemes: [MarsTheme]

    public init(builtInOverrides: [String: MarsTheme] = [:], customThemes: [MarsTheme] = []) {
        self.builtInOverrides = builtInOverrides
        self.customThemes = customThemes
    }

    public var allThemes: [MarsTheme] {
        let resolvedBuiltIns = MarsTheme.builtIn.map { base in
            builtInOverrides[base.id] ?? base
        }
        return resolvedBuiltIns + customThemes
    }

    public func resolved(id: String) -> MarsTheme {
        if let override = builtInOverrides[id] {
            return override
        }
        if let custom = customThemes.first(where: { $0.id == id }) {
            return custom
        }
        return MarsTheme.resolved(id: id)
    }

    public func isBuiltIn(_ id: String) -> Bool {
        MarsTheme.builtIn.contains(where: { $0.id == id })
    }

    public func isBuiltInOverridden(_ id: String) -> Bool {
        builtInOverrides[id] != nil
    }

    public mutating func upsert(_ theme: MarsTheme) {
        if isBuiltIn(theme.id) {
            var copy = theme
            copy.isCustom = false
            builtInOverrides[theme.id] = copy
        } else {
            var copy = theme
            copy.isCustom = true
            if let idx = customThemes.firstIndex(where: { $0.id == copy.id }) {
                customThemes[idx] = copy
            } else {
                customThemes.append(copy)
            }
        }
    }

    public mutating func resetBuiltInOverride(id: String) {
        builtInOverrides.removeValue(forKey: id)
    }

    public mutating func deleteCustomTheme(id: String) {
        customThemes.removeAll(where: { $0.id == id })
    }

    public func encodeJSON() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(self)
        return String(decoding: data, as: UTF8.self)
    }

    public static func decodeJSON(_ json: String) -> MarsThemeStore {
        guard !json.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let data = json.data(using: .utf8),
              let store = try? JSONDecoder().decode(MarsThemeStore.self, from: data) else {
            return MarsThemeStore()
        }
        return store
    }

    public static func encodeThemeJSON(_ theme: MarsTheme) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(theme)
        return String(decoding: data, as: UTF8.self)
    }

    public static func decodeThemeJSON(_ json: String) throws -> MarsTheme {
        guard let data = json.data(using: .utf8) else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Invalid UTF-8 theme JSON."))
        }
        return try JSONDecoder().decode(MarsTheme.self, from: data)
    }
}

// MARK: - Color / NSColor Hex Conversions

public extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }

    func toHexUInt32() -> UInt32? {
        NSColor(self).usingColorSpace(.sRGB)?.toHexUInt32()
    }
}

public extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        self.init(srgbRed: r, green: g, blue: b, alpha: alpha)
    }

    func toHexUInt32() -> UInt32 {
        let rgb = self.usingColorSpace(.sRGB) ?? self
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        rgb.getRed(&r, green: &g, blue: &b, alpha: &a)
        let ri = UInt32((max(0, min(1, r)) * 255.0).rounded()) & 0xFF
        let gi = UInt32((max(0, min(1, g)) * 255.0).rounded()) & 0xFF
        let bi = UInt32((max(0, min(1, b)) * 255.0).rounded()) & 0xFF
        return (ri << 16) | (gi << 8) | bi
    }
}

// MARK: - Monospace Font Picker & Resolver

public enum MarsFonts {
    public static let systemMonoSentinel = "SF Mono (System)"

    /// Fast CoreText-based monospace family enumeration (avoids slow NSFont instantiation of all system fonts).
    public static let availableMonospaceFamilies: [String] = {
        var monoSet = Set<String>()
        let traits: [CFString: Any] = [
            kCTFontSymbolicTrait: CTFontSymbolicTraits.monoSpaceTrait.rawValue
        ]
        let attrs: [CFString: Any] = [
            kCTFontTraitsAttribute: traits
        ]
        let descriptor = CTFontDescriptorCreateWithAttributes(attrs as CFDictionary)
        if let matches = CTFontDescriptorCreateMatchingFontDescriptors(descriptor, nil) as? [CTFontDescriptor] {
            for desc in matches {
                if let family = CTFontDescriptorCopyAttribute(desc, kCTFontFamilyNameAttribute) as? String,
                   !family.isEmpty,
                   !family.hasPrefix(".") {
                    monoSet.insert(family)
                }
            }
        }
        if monoSet.isEmpty {
            monoSet = ["Menlo", "Monaco", "PT Mono", "Courier New", "Andale Mono"]
        }
        let preferred = [
            "JetBrains Mono", "Fira Code", "Cascadia Code", "Iosevka", "Hack",
            "MesloLGS NF", "Menlo", "Monaco", "PT Mono", "Courier New", "Andale Mono"
        ]
        var ordered: [String] = [systemMonoSentinel]
        for p in preferred where monoSet.contains(p) {
            ordered.append(p)
            monoSet.remove(p)
        }
        ordered.append(contentsOf: monoSet.sorted())
        return ordered
    }()

    @MainActor private static var nsFontCache: [String: NSFont] = [:]

    @MainActor
    public static func nsMonoFont(family: String, size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        let roundedSize = (size * 2.0).rounded() / 2.0
        let weightBucket = Int((weight.rawValue * 1000.0).rounded())
        let key = "\(family)|\(roundedSize)|\(weightBucket)"
        if let cached = nsFontCache[key] {
            return cached
        }
        let resolved: NSFont
        if family == systemMonoSentinel || family.isEmpty {
            resolved = NSFont.monospacedSystemFont(ofSize: roundedSize, weight: weight)
        } else {
            let desc = NSFontDescriptor(fontAttributes: [
                .family: family,
                .traits: [NSFontDescriptor.TraitKey.weight: weight.rawValue]
            ])
            if let f = NSFont(descriptor: desc, size: roundedSize),
               f.familyName?.caseInsensitiveCompare(family) == .orderedSame {
                resolved = f
            } else {
                let fm = NSFontManager.shared
                let isBold = weight.rawValue >= NSFont.Weight.semibold.rawValue
                let traits: NSFontTraitMask = isBold ? .boldFontMask : []
                let appKitWeight: Int = {
                    if weight.rawValue >= NSFont.Weight.bold.rawValue { return 9 }
                    if weight.rawValue >= NSFont.Weight.semibold.rawValue { return 8 }
                    if weight.rawValue >= NSFont.Weight.medium.rawValue { return 6 }
                    return 5
                }()
                if let f = fm.font(withFamily: family, traits: traits, weight: appKitWeight, size: roundedSize) {
                    resolved = f
                } else if let f = NSFont(name: family, size: roundedSize) {
                    resolved = f
                } else {
                    resolved = NSFont.monospacedSystemFont(ofSize: roundedSize, weight: weight)
                }
            }
        }
        nsFontCache[key] = resolved
        return resolved
    }

    public static func swiftUIMonoFont(family: String, size: CGFloat, weight: Font.Weight = .regular) -> Font {
        if family == systemMonoSentinel || family.isEmpty {
            return .system(size: size, weight: weight, design: .monospaced)
        }
        return .custom(family, size: size).weight(weight)
    }
}
