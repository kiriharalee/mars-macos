import SwiftUI
import AppKit

// MARK: - Cursor Style & Blink Mode

public enum MarsCursorStyle: String, CaseIterable, Identifiable, Sendable {
    case bar = "bar"
    case thickBar = "thick_bar"
    case block = "block"
    case underline = "underline"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .bar: return "Sleek Bar"
        case .thickBar: return "Bold Pill"
        case .block: return "Terminal Block"
        case .underline: return "Underline Beam"
        }
    }

    public var shortLabel: String {
        switch self {
        case .bar: return "Bar"
        case .thickBar: return "Pill"
        case .block: return "Block"
        case .underline: return "Line"
        }
    }

    public var symbolName: String {
        switch self {
        case .bar: return "character.cursor.ibeam"
        case .thickBar: return "rectangle.portrait.fill"
        case .block: return "square.fill"
        case .underline: return "underline"
        }
    }
}

public enum MarsCursorBlinkMode: String, CaseIterable, Identifiable, Sendable {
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
}

// MARK: - Curated All-Dark Liquid Glass Themes

public struct MarsTheme: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let tagline: String

    // Hex colors (all dark-tuned for macOS Liquid Glass)
    public let accentHex: UInt32
    public let canvasHex: UInt32
    public let gutterHex: UInt32
    public let surfaceHex: UInt32
    public let elevatedHex: UInt32
    public let caretHex: UInt32

    // Syntax highlighting palette
    public let textHex: UInt32
    public let commentHex: UInt32
    public let directiveHex: UInt32
    public let opcodeHex: UInt32
    public let registerHex: UInt32
    public let labelHex: UInt32
    public let stringHex: UInt32
    public let numberHex: UInt32

    // Semantic highlight tints
    public let pcHighlightHex: UInt32
    public let regChangeHex: UInt32
    public let dataChangeHex: UInt32

    public var accentColor: Color { Color(hex: accentHex) }
    public var canvasColor: Color { Color(hex: canvasHex) }
    public var gutterColor: Color { Color(hex: gutterHex) }
    public var surfaceColor: Color { Color(hex: surfaceHex) }
    public var elevatedColor: Color { Color(hex: elevatedHex) }
    public var caretColor: Color { Color(hex: caretHex) }
    public var pcHighlightColor: Color { Color(hex: pcHighlightHex) }
    public var regChangeColor: Color { Color(hex: regChangeHex) }
    public var dataChangeColor: Color { Color(hex: dataChangeHex) }

    public var canvasNSColor: NSColor { NSColor(hex: canvasHex) }
    public var gutterNSColor: NSColor { NSColor(hex: gutterHex) }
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

    public var swatchColors: [Color] {
        [Color(hex: canvasHex), Color(hex: accentHex), Color(hex: opcodeHex), Color(hex: registerHex), Color(hex: labelHex)]
    }

    public static let all: [MarsTheme] = [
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
            commentHex: 0x6F937D,
            directiveHex: 0xD685FF,
            opcodeHex: 0xFF7B54,
            registerHex: 0xFFC56C,
            labelHex: 0x5CE1E6,
            stringHex: 0xFF8CA5,
            numberHex: 0x99B6FF,
            pcHighlightHex: 0xFF5A36,
            regChangeHex: 0x3BD671,
            dataChangeHex: 0x4EA1FF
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
            commentHex: 0x6D8C78,
            directiveHex: 0xC882FF,
            opcodeHex: 0x5BA8FF,
            registerHex: 0xFFAC6E,
            labelHex: 0x54D6C4,
            stringHex: 0xFF7D78,
            numberHex: 0xA8C8FF,
            pcHighlightHex: 0x3898FF,
            regChangeHex: 0x32D74B,
            dataChangeHex: 0x64D2FF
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
            commentHex: 0x6272A4,
            directiveHex: 0xFF55C4,
            opcodeHex: 0x00E5FF,
            registerHex: 0xFFE066,
            labelHex: 0x7CFF6B,
            stringHex: 0xFF729F,
            numberHex: 0xBD93F9,
            pcHighlightHex: 0xFF2E97,
            regChangeHex: 0x00F5D4,
            dataChangeHex: 0x00C8FF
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
            commentHex: 0x5B6690,
            directiveHex: 0xBB9AF7,
            opcodeHex: 0x7AA2F7,
            registerHex: 0xFF9E64,
            labelHex: 0x2AC3DE,
            stringHex: 0x9ECE6A,
            numberHex: 0xE0AF68,
            pcHighlightHex: 0x7AA2F7,
            regChangeHex: 0x9ECE6A,
            dataChangeHex: 0x2AC3DE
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
            commentHex: 0x67758F,
            directiveHex: 0xB48EAD,
            opcodeHex: 0x88C0D0,
            registerHex: 0xEBCB8B,
            labelHex: 0x8FBCBB,
            stringHex: 0xA3BE8C,
            numberHex: 0xD08770,
            pcHighlightHex: 0x88C0D0,
            regChangeHex: 0xA3BE8C,
            dataChangeHex: 0x81A1C1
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
            commentHex: 0x84766A,
            directiveHex: 0xD3869B,
            opcodeHex: 0xFB4934,
            registerHex: 0xFABD2F,
            labelHex: 0x8EC07C,
            stringHex: 0xB8BB26,
            numberHex: 0x83A598,
            pcHighlightHex: 0xFE8019,
            regChangeHex: 0xB8BB26,
            dataChangeHex: 0x83A598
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
            commentHex: 0x527A6C,
            directiveHex: 0x7DD3FC,
            opcodeHex: 0x34E89E,
            registerHex: 0xFBBF24,
            labelHex: 0x2DD4BF,
            stringHex: 0xFDA4AF,
            numberHex: 0xA78BFA,
            pcHighlightHex: 0x2CE59B,
            regChangeHex: 0x34E89E,
            dataChangeHex: 0x38BDF8
        )
    ]

    public static func resolved(id: String) -> MarsTheme {
        all.first(where: { $0.id == id }) ?? all[0]
    }
}

public extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

public extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        self.init(srgbRed: r, green: g, blue: b, alpha: alpha)
    }
}

// MARK: - Monospace Font Picker & Resolver

public enum MarsFonts {
    public static let systemMonoSentinel = "SF Mono (System)"

    public static let availableMonospaceFamilies: [String] = {
        let fm = NSFontManager.shared
        let allFamilies = fm.availableFontFamilies
        var monoSet = Set<String>()
        for family in allFamilies {
            if let members = fm.availableMembers(ofFontFamily: family),
               let first = members.first,
               let psName = first.first as? String,
               let font = NSFont(name: psName, size: 13) {
                if font.isFixedPitch || fm.traits(of: font).contains(.fixedPitchFontMask) {
                    monoSet.insert(family)
                }
            }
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
        let isBold = weight.rawValue >= NSFont.Weight.semibold.rawValue
        let key = "\(family)|\(roundedSize)|\(isBold ? 1 : 0)"
        if let cached = nsFontCache[key] {
            return cached
        }
        let resolved: NSFont
        if family == systemMonoSentinel || family.isEmpty {
            resolved = NSFont.monospacedSystemFont(ofSize: roundedSize, weight: weight)
        } else {
            let fm = NSFontManager.shared
            let traits: NSFontTraitMask = isBold ? .boldFontMask : []
            if let f = fm.font(withFamily: family, traits: traits, weight: isBold ? 9 : 5, size: roundedSize) {
                resolved = f
            } else if let f = NSFont(name: family, size: roundedSize) {
                resolved = f
            } else {
                resolved = NSFont.monospacedSystemFont(ofSize: roundedSize, weight: weight)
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

