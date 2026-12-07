import Foundation
import SwiftUI

/// Explicit alias to the SwiftUI `State` property wrapper (avoids macOS 27 CLT missing `SwiftUIMacros` plugin).
public typealias ViewState<Value> = SwiftUI.State<Value>

// MARK: - Validation Error & Formatting Helpers

public enum MarsValidationError: LocalizedError, Equatable, Sendable {
    case empty
    case invalidFormat(String)
    case outOfRange(String)

    public var errorDescription: String? {
        switch self {
        case .empty:
            return "Value cannot be empty."
        case .invalidFormat(let msg):
            return msg
        case .outOfRange(let msg):
            return msg
        }
    }
}

public enum MarsFormat {
    public static func hex32(_ value: Int32) -> String {
        String(format: "0x%08x", UInt32(bitPattern: value))
    }

    public static func hex32(_ value: Int) -> String {
        hex32(Int32(truncatingIfNeeded: value))
    }

    public static func hex64(_ value: UInt64) -> String {
        String(format: "0x%016llx", value)
    }

    /// Formats a 32-bit word as space-separated 4-bit nibbles (e.g. `0000 0000 ... 0010 1010`).
    public static func binary32Grouped(_ value: Int) -> String {
        let u = UInt32(bitPattern: Int32(truncatingIfNeeded: value))
        var out = ""
        out.reserveCapacity(39)
        for bit in stride(from: 31, through: 0, by: -1) {
            out.append(((u >> bit) & 1) == 1 ? "1" : "0")
            if bit > 0 && bit % 4 == 0 {
                out.append(" ")
            }
        }
        return out
    }

    public static func formatAddress(_ value: Int, hex: Bool) -> String {
        if hex {
            return hex32(value)
        }
        let u = UInt32(bitPattern: Int32(truncatingIfNeeded: value))
        return String(u)
    }

    public static func formatUnsigned(_ value: Int, hex: Bool) -> String {
        formatAddress(value, hex: hex)
    }

    public static func formatValue(_ value: Int, hex: Bool) -> String {
        if hex {
            return hex32(value)
        }
        return String(Int32(truncatingIfNeeded: value))
    }

    public static func wordToAscii(_ value: Int) -> String {
        let u = UInt32(bitPattern: Int32(truncatingIfNeeded: value))
        // MARS is little-endian: byte 0 is lowest byte
        var chars: [String] = []
        chars.reserveCapacity(4)
        for shift in stride(from: 0, through: 24, by: 8) {
            let b = Int((u >> shift) & 0xFF)
            chars.append(asciiToken(b))
        }
        return chars.joined(separator: " ")
    }

    private static func asciiToken(_ b: Int) -> String {
        switch b {
        case 0: return "\\0"
        case 9: return "\\t"
        case 10: return "\\n"
        case 13: return "\\r"
        case 32: return "␣"
        case 33...126:
            return String(UnicodeScalar(b)!)
        default:
            return "·"
        }
    }

    /// Backward-compatible lenient parser for 32-bit integer literals.
    public static func parseIntLiteral(_ raw: String) -> Int? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        if s.hasPrefix("0x") || s.hasPrefix("0X") {
            let hex = String(s.dropFirst(2))
            if let u = UInt32(hex, radix: 16) {
                return Int(Int32(bitPattern: u))
            }
            return nil
        }
        if s.hasPrefix("-0x") || s.hasPrefix("-0X") {
            let hex = String(s.dropFirst(3))
            if let v = Int64(hex, radix: 16) {
                return Int(Int32(truncatingIfNeeded: -v))
            }
            return nil
        }
        if let v = Int64(s, radix: 10) {
            return Int(Int32(truncatingIfNeeded: v))
        }
        return nil
    }

    /// Strict 32-bit integer parser supporting decimal (`Int32.min...UInt32.max`), hex (`0x`, `-0x`),
    /// binary (`0b`, `-0b`), and character literals (`'a'`, `'\n'`). Rejects overflow and trailing junk.
    public static func parseInt32Strict(_ raw: String) -> Result<Int32, MarsValidationError> {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.empty) }

        // Character literal: 'a', '\n', '\0', etc.
        if trimmed.hasPrefix("'") && trimmed.hasSuffix("'") && trimmed.count >= 3 {
            let inner = String(trimmed.dropFirst().dropLast())
            if let scalarVal = parseCharLiteralBody(inner) {
                return .success(Int32(scalarVal))
            }
            return .failure(.invalidFormat("Invalid character literal '\(trimmed)'."))
        }

        let cleaned = trimmed.replacingOccurrences(of: "_", with: "")
        guard !cleaned.isEmpty else { return .failure(.empty) }

        let isNegative = cleaned.hasPrefix("-")
        let body: String
        if isNegative || cleaned.hasPrefix("+") {
            body = String(cleaned.dropFirst())
        } else {
            body = cleaned
        }
        guard !body.isEmpty else {
            return .failure(.invalidFormat("Expected digits after sign in '\(trimmed)'."))
        }

        // Hexadecimal
        if body.hasPrefix("0x") || body.hasPrefix("0X") {
            let digits = String(body.dropFirst(2))
            guard !digits.isEmpty, digits.allSatisfy({ $0.isHexDigit }) else {
                return .failure(.invalidFormat("Invalid hexadecimal integer '\(trimmed)'."))
            }
            guard let mag = UInt64(digits, radix: 16) else {
                return .failure(.outOfRange("Hexadecimal value '\(trimmed)' exceeds 32-bit range."))
            }
            if isNegative {
                if mag > 0x8000_0000 {
                    return .failure(.outOfRange("Value '\(trimmed)' is below Int32.min (-2147483648)."))
                }
                if mag == 0x8000_0000 {
                    return .success(Int32.min)
                }
                return .success(-Int32(mag))
            } else {
                if mag > UInt64(UInt32.max) {
                    return .failure(.outOfRange("Value '\(trimmed)' exceeds 32-bit unsigned max (0xFFFFFFFF)."))
                }
                return .success(Int32(bitPattern: UInt32(mag)))
            }
        }

        // Binary
        if body.hasPrefix("0b") || body.hasPrefix("0B") {
            let digits = String(body.dropFirst(2))
            guard !digits.isEmpty, digits.allSatisfy({ $0 == "0" || $0 == "1" }) else {
                return .failure(.invalidFormat("Invalid binary integer '\(trimmed)'."))
            }
            guard let mag = UInt64(digits, radix: 2) else {
                return .failure(.outOfRange("Binary value '\(trimmed)' exceeds 32-bit range."))
            }
            if isNegative {
                if mag > 0x8000_0000 {
                    return .failure(.outOfRange("Value '\(trimmed)' is below Int32.min (-2147483648)."))
                }
                if mag == 0x8000_0000 {
                    return .success(Int32.min)
                }
                return .success(-Int32(mag))
            } else {
                if mag > UInt64(UInt32.max) {
                    return .failure(.outOfRange("Value '\(trimmed)' exceeds 32-bit unsigned max."))
                }
                return .success(Int32(bitPattern: UInt32(mag)))
            }
        }

        // Decimal
        guard body.allSatisfy({ $0 >= "0" && $0 <= "9" }) else {
            return .failure(.invalidFormat("Invalid 32-bit integer '\(trimmed)'."))
        }
        guard let signed = Int64(cleaned, radix: 10) else {
            return .failure(.outOfRange("Integer '\(trimmed)' is outside 32-bit range (\(Int32.min)...\(UInt32.max))."))
        }
        if signed < Int64(Int32.min) || signed > Int64(UInt32.max) {
            return .failure(.outOfRange("Integer '\(trimmed)' is outside 32-bit range (\(Int32.min)...\(UInt32.max))."))
        }
        if signed >= 0 {
            return .success(Int32(bitPattern: UInt32(signed)))
        }
        return .success(Int32(signed))
    }

    /// Strict 32-bit hexadecimal parser (unconditional radix 16 after stripping optional `0x`, spaces, underscores).
    public static func parseHex32Strict(_ raw: String) -> Result<UInt32, MarsValidationError> {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.empty) }
        var body = trimmed
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "_", with: "")
        if body.hasPrefix("0x") || body.hasPrefix("0X") {
            body.removeFirst(2)
        }
        guard !body.isEmpty else {
            return .failure(.invalidFormat("Missing hexadecimal digits in '\(trimmed)'."))
        }
        guard body.allSatisfy({ $0.isHexDigit }) else {
            return .failure(.invalidFormat("Invalid hexadecimal string '\(trimmed)'."))
        }
        guard let value = UInt32(body, radix: 16) else {
            return .failure(.outOfRange("Hexadecimal value '\(trimmed)' exceeds 32 bits (max 0xFFFFFFFF)."))
        }
        return .success(value)
    }

    /// Strict 64-bit hexadecimal parser (unconditional radix 16 after stripping optional `0x`, spaces, underscores).
    public static func parseHex64Strict(_ raw: String) -> Result<UInt64, MarsValidationError> {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.empty) }
        var body = trimmed
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "_", with: "")
        if body.hasPrefix("0x") || body.hasPrefix("0X") {
            body.removeFirst(2)
        }
        guard !body.isEmpty else {
            return .failure(.invalidFormat("Missing hexadecimal digits in '\(trimmed)'."))
        }
        guard body.allSatisfy({ $0.isHexDigit }) else {
            return .failure(.invalidFormat("Invalid 64-bit hexadecimal string '\(trimmed)'."))
        }
        guard let value = UInt64(body, radix: 16) else {
            return .failure(.outOfRange("Hexadecimal value '\(trimmed)' exceeds 64 bits."))
        }
        return .success(value)
    }

    /// Strict IEEE 754 single-precision float parser (`nan`, `inf`, `-inf`, `-0.0`, scientific notation).
    public static func parseFloatStrict(_ raw: String) -> Result<Float, MarsValidationError> {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.empty) }
        let lower = trimmed.lowercased()
        switch lower {
        case "nan", "+nan", "-nan":
            return .success(.nan)
        case "inf", "+inf", "infinity", "+infinity":
            return .success(.infinity)
        case "-inf", "-infinity":
            return .success(-.infinity)
        default:
            break
        }
        guard let value = Float(trimmed) else {
            return .failure(.invalidFormat("Invalid floating-point value '\(trimmed)'."))
        }
        if !value.isFinite {
            return .failure(.outOfRange("Value '\(trimmed)' overflows 32-bit Float range."))
        }
        return .success(value)
    }

    /// Strict IEEE 754 double-precision float parser (`nan`, `inf`, `-inf`, `-0.0`, scientific notation).
    public static func parseDoubleStrict(_ raw: String) -> Result<Double, MarsValidationError> {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.empty) }
        let lower = trimmed.lowercased()
        switch lower {
        case "nan", "+nan", "-nan":
            return .success(.nan)
        case "inf", "+inf", "infinity", "+infinity":
            return .success(.infinity)
        case "-inf", "-infinity":
            return .success(-.infinity)
        default:
            break
        }
        guard let value = Double(trimmed) else {
            return .failure(.invalidFormat("Invalid double-precision value '\(trimmed)'."))
        }
        if !value.isFinite {
            return .failure(.outOfRange("Value '\(trimmed)' overflows 64-bit Double range."))
        }
        return .success(value)
    }

    private static func parseCharLiteralBody(_ inner: String) -> UInt32? {
        if inner.count == 1, let scalar = inner.unicodeScalars.first, inner.unicodeScalars.count == 1, scalar.value <= 0xFF {
            return scalar.value
        }
        if inner.hasPrefix("\\"), inner.count == 2 {
            switch inner.last {
            case "n": return 10
            case "t": return 9
            case "r": return 13
            case "0": return 0
            case "\\": return 92
            case "'": return 39
            case "\"": return 34
            default: return nil
            }
        }
        return nil
    }
}

// MARK: - Console Line Classification

public enum ConsoleLineKind: String, Sendable, Hashable, Codable {
    case stdout
    case stdinEcho
    case stderr
    case systemBanner
    case info
}

public struct ConsoleEntry: Identifiable, Hashable, Sendable, Codable {
    public let id: UUID
    public let kind: ConsoleLineKind
    public let text: String

    public init(id: UUID = UUID(), kind: ConsoleLineKind, text: String) {
        self.id = id
        self.kind = kind
        self.text = text
    }
}

// MARK: - MIPS Register ABI & CP0 Exception Metadata

public struct MipsRegisterInfo: Sendable {
    public static func abiRole(for name: String) -> (short: String, detail: String)? {
        let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let key = normalized.hasPrefix("$") ? normalized : "$\(normalized)"

        switch key {
        case "$zero", "$0":
            return ("Zero", "Hardwired constant 0 (writes are ignored)")
        case "$at", "$1":
            return ("Asm Temp", "Assembler temporary reserved for pseudo-instructions")
        case "$v0", "$2":
            return ("Ret / Sys", "Function return value 0 and syscall service number")
        case "$v1", "$3":
            return ("Ret 1", "Function return value 1")
        case "$a0", "$4":
            return ("Arg 0", "Function argument 0 / primary syscall argument")
        case "$a1", "$5":
            return ("Arg 1", "Function argument 1 / syscall argument")
        case "$a2", "$6":
            return ("Arg 2", "Function argument 2 / syscall argument")
        case "$a3", "$7":
            return ("Arg 3", "Function argument 3")
        case "$t0", "$8":
            return ("Temp 0", "Caller-saved temporary register 0")
        case "$t1", "$9":
            return ("Temp 1", "Caller-saved temporary register 1")
        case "$t2", "$10":
            return ("Temp 2", "Caller-saved temporary register 2")
        case "$t3", "$11":
            return ("Temp 3", "Caller-saved temporary register 3")
        case "$t4", "$12":
            return ("Temp 4", "Caller-saved temporary register 4")
        case "$t5", "$13":
            return ("Temp 5", "Caller-saved temporary register 5")
        case "$t6", "$14":
            return ("Temp 6", "Caller-saved temporary register 6")
        case "$t7", "$15":
            return ("Temp 7", "Caller-saved temporary register 7")
        case "$s0", "$16":
            return ("Saved 0", "Callee-saved register 0 (preserved across calls)")
        case "$s1", "$17":
            return ("Saved 1", "Callee-saved register 1 (preserved across calls)")
        case "$s2", "$18":
            return ("Saved 2", "Callee-saved register 2 (preserved across calls)")
        case "$s3", "$19":
            return ("Saved 3", "Callee-saved register 3 (preserved across calls)")
        case "$s4", "$20":
            return ("Saved 4", "Callee-saved register 4 (preserved across calls)")
        case "$s5", "$21":
            return ("Saved 5", "Callee-saved register 5 (preserved across calls)")
        case "$s6", "$22":
            return ("Saved 6", "Callee-saved register 6 (preserved across calls)")
        case "$s7", "$23":
            return ("Saved 7", "Callee-saved register 7 (preserved across calls)")
        case "$t8", "$24":
            return ("Temp 8", "Caller-saved temporary register 8")
        case "$t9", "$25":
            return ("Temp 9", "Caller-saved temporary register 9")
        case "$k0", "$26":
            return ("Kernel 0", "Reserved for OS kernel / exception handler")
        case "$k1", "$27":
            return ("Kernel 1", "Reserved for OS kernel / exception handler")
        case "$gp", "$28":
            return ("Global Ptr", "Global data pointer (static data segment base)")
        case "$sp", "$29":
            return ("Stack Ptr", "Stack pointer (grows downward, word-aligned)")
        case "$fp", "$30":
            return ("Frame Ptr", "Frame pointer (callee-saved)")
        case "$ra", "$31":
            return ("Return Addr", "Return address written by jal / jalr")
        case "$pc", "pc":
            return ("Program Ctr", "Address of the next instruction to execute")
        case "$hi", "hi":
            return ("Mul/Div Hi", "High 32 bits of product / remainder of division")
        case "$lo", "lo":
            return ("Mul/Div Lo", "Low 32 bits of product / quotient of division")
        case "$vaddr", "$badvaddr":
            return ("BadVAddr", "CP0 $8: Bad virtual address causing memory exception")
        case "$status":
            return ("Status", "CP0 $12: Interrupt mask and processor status flags")
        case "$cause":
            return ("Cause", "CP0 $13: Exception code (bits 2..6) and pending interrupts")
        case "$epc":
            return ("EPC", "CP0 $14: Program counter where exception occurred")
        default:
            return nil
        }
    }

    /// Decodes the MIPS Coprocessor 0 `Cause` register ExcCode field `((cause >> 2) & 0x1F)`.
    public static func decodeCP0Exception(cause: Int32) -> (code: Int, mnemonic: String, description: String)? {
        let code = Int((UInt32(bitPattern: cause) >> 2) & 0x1F)
        switch code {
        case 0:
            return (0, "Int", "External or hardware interrupt")
        case 4:
            return (4, "AdEL", "Address error exception on load or instruction fetch")
        case 5:
            return (5, "AdES", "Address error exception on store")
        case 6:
            return (6, "IBE", "Bus error on instruction fetch")
        case 7:
            return (7, "DBE", "Bus error on data load or store")
        case 8:
            return (8, "Sys", "Syscall exception")
        case 9:
            return (9, "Bp", "Breakpoint exception")
        case 10:
            return (10, "RI", "Reserved (illegal) instruction exception")
        case 11:
            return (11, "CpU", "Coprocessor unusable exception")
        case 12:
            return (12, "Ov", "Arithmetic overflow exception")
        case 13:
            return (13, "Tr", "Trap exception")
        case 15:
            return (15, "FPE", "Floating-point exception (divide by zero / invalid op)")
        case 16:
            return (16, "FPOv", "Floating-point overflow exception")
        case 17:
            return (17, "FPUv", "Floating-point underflow exception")
        default:
            return nil
        }
    }
}

// MARK: - Workspace Mode & Navigation

public enum WorkspaceMode: String, CaseIterable, Identifiable, Sendable {
    case edit = "Edit"
    case execute = "Execute"
    public var id: String { rawValue }
}

public enum ConsoleTab: String, CaseIterable, Identifiable, Sendable {
    case messages = "MARS Messages"
    case runIO = "Run I/O"
    public var id: String { rawValue }
}

public enum RegisterBankTab: String, CaseIterable, Identifiable, Sendable {
    case registers = "Registers"
    case cp1 = "Coproc 1"
    case cp0 = "Coproc 0"
    public var id: String { rawValue }
}

public enum NativeToolKind: String, CaseIterable, Identifiable, Hashable, Sendable {
    case bitmapDisplay = "Bitmap Display"
    case keyboardDisplay = "Keyboard & Display MMIO"
    case digitalLabSim = "Digital Lab Sim"
    case floatRepresentation = "Floating Point Representation"
    case instructionStats = "Instruction Counter & Statistics"
    case cacheSimulator = "Data Cache Simulator"
    case memoryVisualization = "Memory Reference Visualization"

    public var id: String { rawValue }

    public var symbolName: String {
        switch self {
        case .bitmapDisplay: return "squareshape.split.3x3"
        case .keyboardDisplay: return "keyboard"
        case .digitalLabSim: return "cpu"
        case .floatRepresentation: return "number.square"
        case .instructionStats: return "chart.bar.xaxis"
        case .cacheSimulator: return "memorychip"
        case .memoryVisualization: return "square.grid.4x3.fill"
        }
    }

    public var sidebarTitle: String {
        switch self {
        case .bitmapDisplay: return "Bitmap Display"
        case .keyboardDisplay: return "Keyboard & Display MMIO"
        case .digitalLabSim: return "Digital Lab Sim"
        case .floatRepresentation: return "Float Representation"
        case .instructionStats: return "Instruction Statistics"
        case .cacheSimulator: return "Data Cache Simulator"
        case .memoryVisualization: return "Memory Visualizer"
        }
    }

    public var subtitle: String {
        switch self {
        case .bitmapDisplay: return "Live memory-mapped RGB pixel framebuffer"
        case .keyboardDisplay: return "MMIO receiver/transmitter terminal & interrupts"
        case .digitalLabSim: return "Dual 7-segment display, hex keypad & timer"
        case .floatRepresentation: return "Interactive IEEE 754 bit-level float inspector"
        case .instructionStats: return "Live R/I/J format & category execution metrics"
        case .cacheSimulator: return "Configurable direct / associative data cache"
        case .memoryVisualization: return "Real-time data segment access heatmap"
        }
    }
}

// MARK: - Document Model

public enum MarsExternalChangeStatus: Equatable, Sendable {
    case unchanged
    case initialized(modificationDate: Date)
    case touchedWithoutContentChange(modificationDate: Date)
    case matchesLocalContent(modificationDate: Date, diskContent: String)
    case modified(modificationDate: Date, diskContent: String?)
}

@MainActor
@Observable
public final class MarsDocument: Identifiable {
    public let id: UUID
    public var title: String
    public var fileURL: URL?
    public var content: String
    public var isDirty: Bool
    public var cursorLine: Int = 1
    public var cursorColumn: Int = 1
    public var selectionLength: Int = 0
    public var selectedLineCount: Int = 0
    public var pendingJumpLine: Int? = nil
    public var pendingJumpToken: Int = 0
    public var lastKnownModificationDate: Date? = nil
    public var lastKnownDiskContent: String? = nil
    public var isStarter: Bool = false
    public var externalModificationDetected: Bool = false

    public init(
        id: UUID = UUID(),
        title: String,
        fileURL: URL? = nil,
        content: String = "",
        isDirty: Bool = false,
        lastKnownModificationDate: Date? = nil,
        lastKnownDiskContent: String? = nil,
        isStarter: Bool = false,
        externalModificationDetected: Bool = false
    ) {
        self.id = id
        self.title = title
        self.fileURL = fileURL
        self.content = content
        self.isDirty = isDirty
        self.lastKnownModificationDate = lastKnownModificationDate
        self.lastKnownDiskContent = lastKnownDiskContent
        self.isStarter = isStarter
        self.externalModificationDetected = externalModificationDetected
    }

    public var displayName: String {
        fileURL?.lastPathComponent ?? title
    }

    public func jumpTo(line: Int) {
        pendingJumpLine = max(1, line)
        pendingJumpToken &+= 1
    }

    public nonisolated static func fileModificationDate(_ url: URL) -> Date? {
        var freshURL = url
        freshURL.removeAllCachedResourceValues()
        if let vals = try? freshURL.resourceValues(forKeys: [.contentModificationDateKey]),
           let date = vals.contentModificationDate {
            return date
        }
        return (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    public nonisolated static func readFileString(from url: URL) throws -> String {
        if let utf8 = try? String(contentsOf: url, encoding: .utf8) {
            return utf8
        }
        var usedEncoding: String.Encoding = .utf8
        return try String(contentsOf: url, usedEncoding: &usedEncoding)
    }

    public nonisolated static func contentsMatch(_ lhs: String, _ rhs: String) -> Bool {
        lhs.utf8.elementsEqual(rhs.utf8)
    }

    public func evaluateExternalChange(tolerance: TimeInterval = 0.001) -> MarsExternalChangeStatus {
        guard let url = fileURL,
              let diskDate = Self.fileModificationDate(url) else {
            return .unchanged
        }
        guard let knownDate = lastKnownModificationDate else {
            return .initialized(modificationDate: diskDate)
        }
        guard diskDate.timeIntervalSince(knownDate) > tolerance else {
            return .unchanged
        }
        guard let diskContent = try? Self.readFileString(from: url) else {
            return .modified(modificationDate: diskDate, diskContent: nil)
        }
        if let knownContent = lastKnownDiskContent,
           Self.contentsMatch(diskContent, knownContent) {
            return .touchedWithoutContentChange(modificationDate: diskDate)
        }
        if !isDirty, Self.contentsMatch(diskContent, content) {
            return .touchedWithoutContentChange(modificationDate: diskDate)
        }
        if isDirty, Self.contentsMatch(diskContent, content) {
            return .matchesLocalContent(modificationDate: diskDate, diskContent: diskContent)
        }
        return .modified(modificationDate: diskDate, diskContent: diskContent)
    }

    public func acknowledgeExternalDiskState() {
        externalModificationDetected = false
        if let url = fileURL {
            let diskDate = Self.fileModificationDate(url)
            lastKnownDiskContent = try? Self.readFileString(from: url)
            lastKnownModificationDate = diskDate ?? Date()
        }
    }
}

// MARK: - 2D Rect Coverage Helper (Active-Line Highlight Invalidation)

public enum MarsRectCoverage {
    /// Subtracts `subtractions` from `sources`, returning the uncovered non-empty strips.
    public static func subtract(_ subtractions: [CGRect], from sources: [CGRect], epsilon: CGFloat = 0.01) -> [CGRect] {
        var remaining = sources.filter { !$0.isNull && !$0.isEmpty }
        guard !remaining.isEmpty else { return [] }

        for sub in subtractions where !sub.isNull && !sub.isEmpty {
            var next: [CGRect] = []
            next.reserveCapacity(remaining.count)
            for r in remaining {
                let overlap = r.intersection(sub)
                guard !overlap.isNull && !overlap.isEmpty else {
                    next.append(r)
                    continue
                }
                if overlap.minY > r.minY + epsilon {
                    next.append(CGRect(x: r.minX, y: r.minY, width: r.width, height: overlap.minY - r.minY))
                }
                if overlap.maxY < r.maxY - epsilon {
                    next.append(CGRect(x: r.minX, y: overlap.maxY, width: r.width, height: r.maxY - overlap.maxY))
                }
                if overlap.minX > r.minX + epsilon {
                    next.append(CGRect(x: r.minX, y: overlap.minY, width: overlap.minX - r.minX, height: overlap.height))
                }
                if overlap.maxX < r.maxX - epsilon {
                    next.append(CGRect(x: overlap.maxX, y: overlap.minY, width: r.maxX - overlap.maxX, height: overlap.height))
                }
            }
            remaining = next
            if remaining.isEmpty { break }
        }
        return remaining
    }

    /// Inserts `rect` into `rects`, coalescing any touching or overlapping horizontal/vertical strips.
    public static func insertCoalesced(_ rect: CGRect, into rects: inout [CGRect], epsilon: CGFloat = 0.01) {
        guard !rect.isNull && !rect.isEmpty else { return }
        var merged = rect
        var didMerge = true
        while didMerge {
            didMerge = false
            var idx = rects.count - 1
            while idx >= 0 {
                let existing = rects[idx]
                let sameHorizontalBand = abs(existing.minY - merged.minY) <= epsilon
                    && abs(existing.height - merged.height) <= epsilon
                    && merged.minX <= existing.maxX + epsilon
                    && merged.maxX >= existing.minX - epsilon
                let sameVerticalBand = abs(existing.minX - merged.minX) <= epsilon
                    && abs(existing.width - merged.width) <= epsilon
                    && merged.minY <= existing.maxY + epsilon
                    && merged.maxY >= existing.minY - epsilon
                if sameHorizontalBand || sameVerticalBand {
                    merged = merged.union(existing)
                    rects.remove(at: idx)
                    didMerge = true
                }
                idx -= 1
            }
        }
        rects.append(merged)
    }
}

// MARK: - Beginner CS40A Contextual MIPS Tips

public enum MarsBeginnerTip: String, CaseIterable, Identifiable, Codable, Sendable {
    case editorBasics
    case readyToRun
    case afterProgramRun
    case cliffTermination
    case assembleError
    case runtimeException
    case breakpointPaused

    public var id: String { rawValue }

    public var symbol: String {
        switch self {
        case .editorBasics: return "lightbulb.max.fill"
        case .readyToRun: return "play.circle.fill"
        case .afterProgramRun: return "checkmark.circle.fill"
        case .cliffTermination: return "exclamationmark.triangle.fill"
        case .assembleError: return "hammer.circle.fill"
        case .runtimeException: return "ladybug.fill"
        case .breakpointPaused: return "pause.circle.fill"
        }
    }

    public var title: String {
        switch self {
        case .editorBasics: return "Quick MIPS Tip — Editing & Assembling"
        case .readyToRun: return "Assembled — Run or Step Through Code"
        case .afterProgramRun: return "Program Finished — Return to Editor"
        case .cliffTermination: return "Program Dropped Off the Bottom"
        case .assembleError: return "Assembler Error — Jump to Line"
        case .runtimeException: return "Runtime Exception — Check CP0"
        case .breakpointPaused: return "Paused at Breakpoint"
        }
    }

    public var message: String {
        switch self {
        case .editorBasics:
            return "Put variables under .data and instructions under .text. Press Tab to accept opcode suggestions, click line numbers for breakpoints, and press ⌘B (F3) to assemble."
        case .readyToRun:
            return "Press ⌘R (F5) to run, ⌘' (F7) to step one instruction, or ⇧⌘' (F8) to backstep while watching registers update on the right."
        case .afterProgramRun:
            return "Click Edit in the top-left toolbar (or press ⌘1) to return to your code. View output in Run I/O below, or press ⇧⌘R (F12) to reset and run again."
        case .cliffTermination:
            return "End main cleanly with  li $v0, 10  followed by  syscall  so execution exits properly. Click Edit (⌘1) in the top-left toolbar to return to your code."
        case .assembleError:
            return "Click any error in MARS Messages below to jump straight to that line. Check that labels end with ':', registers start with '$', and strings use .asciiz."
        case .runtimeException:
            return "Check CP0 ($cause & $epc) in the right panel and MARS Messages below. Common causes: unaligned lw/sw (address not divisible by 4) or invalid memory address. Press ⌘1 to return to the Editor."
        case .breakpointPaused:
            return "Inspect live registers on the right and memory below. Press ⌘' (F7) to step, ⇧⌘' (F8) to backstep, ⌘R (F5) to continue, or ⌘1 to return to the Editor."
        }
    }

    public var isEditorTip: Bool {
        switch self {
        case .editorBasics, .assembleError: return true
        default: return false
        }
    }

    public var isExecuteTip: Bool { !isEditorTip }
}

public struct MarsBeginnerTipsTracker: Equatable, Sendable {
    public static let defaultMaxShowsPerTip = 3

    public var isEnabled: Bool
    public var maxShowsPerTip: Int
    public var shownCounts: [String: Int]

    public init(
        isEnabled: Bool = true,
        maxShowsPerTip: Int = MarsBeginnerTipsTracker.defaultMaxShowsPerTip,
        shownCounts: [String: Int] = [:]
    ) {
        self.isEnabled = isEnabled
        self.maxShowsPerTip = max(1, maxShowsPerTip)
        self.shownCounts = shownCounts
    }

    public func shownCount(for tip: MarsBeginnerTip) -> Int {
        shownCounts[tip.rawValue, default: 0]
    }

    public func remainingShows(for tip: MarsBeginnerTip) -> Int {
        max(0, maxShowsPerTip - shownCount(for: tip))
    }

    public var hasAnyRemainingTip: Bool {
        MarsBeginnerTip.allCases.contains { remainingShows(for: $0) > 0 }
    }

    /// Consumes one display quota for `tip` if enabled and still under `maxShowsPerTip`.
    /// Returns the 1-based show index (e.g., 1, 2, 3) when the tip should be displayed, or `nil` otherwise.
    @discardableResult
    public mutating func recordTrigger(for tip: MarsBeginnerTip) -> Int? {
        guard isEnabled else { return nil }
        let current = shownCount(for: tip)
        guard current < maxShowsPerTip else { return nil }
        let next = current + 1
        shownCounts[tip.rawValue] = next
        return next
    }

    public mutating func disableAll() {
        isEnabled = false
    }

    public mutating func setEnabled(_ enabled: Bool, resetIfExhausted: Bool = true) {
        isEnabled = enabled
        if enabled && resetIfExhausted {
            // Reset any tip that already hit the cap so explicitly turning tips back on shows them again.
            for tip in MarsBeginnerTip.allCases where shownCount(for: tip) >= maxShowsPerTip {
                shownCounts[tip.rawValue] = 0
            }
        }
    }

    public mutating func resetAllAndEnable() {
        isEnabled = true
        shownCounts.removeAll()
    }
}

// MARK: - Backend Data Models

public struct AssemblerErrorItem: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let filename: String
    public let line: Int
    public let position: Int
    public let message: String
    public let isWarning: Bool

    public init(
        id: UUID = UUID(),
        filename: String,
        line: Int,
        position: Int,
        message: String,
        isWarning: Bool
    ) {
        self.id = id
        self.filename = filename
        self.line = line
        self.position = position
        self.message = message
        self.isWarning = isWarning
    }
}

public struct TextSegmentRow: Identifiable, Hashable, Sendable {
    public var id: Int { address }
    public let address: Int
    public let code: Int
    public let basic: String
    public let source: String
    public let sourceLine: Int
    public let sourceFile: String

    public init(
        address: Int,
        code: Int,
        basic: String,
        source: String,
        sourceLine: Int,
        sourceFile: String
    ) {
        self.address = address
        self.code = code
        self.basic = basic
        self.source = source
        self.sourceLine = sourceLine
        self.sourceFile = sourceFile
    }
}

public struct LabelSymbol: Identifiable, Hashable, Sendable {
    public var id: String { "\(scope):\(name):\(address)" }
    public let name: String
    public let address: Int
    public let isData: Bool
    public let scope: String

    public init(name: String, address: Int, isData: Bool, scope: String) {
        self.name = name
        self.address = address
        self.isData = isData
        self.scope = scope
    }
}

public struct RegisterItem: Identifiable, Hashable, Sendable {
    public var id: Int { number }
    public let number: Int
    public let name: String
    public let value: Int

    public init(number: Int, name: String, value: Int) {
        self.number = number
        self.name = name
        self.value = value
    }
}

public struct CP1RegisterItem: Identifiable, Hashable, Sendable {
    public var id: Int { number }
    public let number: Int
    public let name: String
    public let rawInt: Int
    public let floatValue: String
    public let doubleRawHex: String
    public let doubleValue: String

    public init(
        number: Int,
        name: String,
        rawInt: Int,
        floatValue: String,
        doubleRawHex: String,
        doubleValue: String
    ) {
        self.number = number
        self.name = name
        self.rawInt = rawInt
        self.floatValue = floatValue
        self.doubleRawHex = doubleRawHex
        self.doubleValue = doubleValue
    }
}

public struct MemoryWord: Identifiable, Hashable, Sendable {
    public var id: Int { address }
    public let address: Int
    public let value: Int

    public init(address: Int, value: Int) {
        self.address = address
        self.value = value
    }
}

public struct MemoryConfigInfo: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let items: [MemoryConfigAddressItem]

    public init(id: String, name: String, items: [MemoryConfigAddressItem]) {
        self.id = id
        self.name = name
        self.items = items
    }
}

public struct MemoryConfigAddressItem: Identifiable, Hashable, Sendable {
    public var id: String { name }
    public let name: String
    public let address: Int

    public init(name: String, address: Int) {
        self.name = name
        self.address = address
    }
}

public struct ActiveMemoryMap: Hashable, Sendable {
    public var id: String = "Default"
    public var name: String = "Default"
    public var textBase: Int = 0x00400000
    public var dataBase: Int = 0x10010000
    public var dataSegmentBase: Int = 0x10000000
    public var externBase: Int = 0x10000000
    public var globalPointer: Int = 0x10008000
    public var heapBase: Int = 0x10040000
    public var stackPointer: Int = 0x7fffeffc
    public var stackBase: Int = 0x7ffffffc
    public var kernelTextBase: Int = Int(Int32(bitPattern: 0x80000000))
    public var kernelDataBase: Int = Int(Int32(bitPattern: 0x90000000))
    public var exceptionHandler: Int = Int(Int32(bitPattern: 0x80000180))
    public var mmioBase: Int = Int(Int32(bitPattern: 0xffff0000))

    public init() {}

    public static let `default` = ActiveMemoryMap()
}

public struct DumpSegmentInfo: Identifiable, Hashable, Sendable {
    public var id: String { name }
    public let name: String
    public let baseAddress: Int
    public let highAddress: Int

    public init(name: String, baseAddress: Int, highAddress: Int) {
        self.name = name
        self.baseAddress = baseAddress
        self.highAddress = highAddress
    }

    public var label: String {
        "\(name) (\(MarsFormat.hex32(baseAddress)) – \(MarsFormat.hex32(highAddress)))"
    }
}

public struct DumpFormatInfo: Identifiable, Hashable, Sendable {
    public var id: String { commandDescriptor }
    public let name: String
    public let commandDescriptor: String
    public let description: String
    public let fileExtension: String

    public init(name: String, commandDescriptor: String, description: String, fileExtension: String) {
        self.name = name
        self.commandDescriptor = commandDescriptor
        self.description = description
        self.fileExtension = fileExtension
    }
}

public struct InstructionDoc: Identifiable, Hashable, Sendable {
    public var id: String { "\(name):\(example)" }
    public let name: String
    public let example: String
    public let description: String
    public let isBasic: Bool

    public init(name: String, example: String, description: String, isBasic: Bool) {
        self.name = name
        self.example = example
        self.description = description
        self.isBasic = isBasic
    }
}

public struct DirectiveDoc: Identifiable, Hashable, Sendable {
    public var id: String { name }
    public let name: String
    public let description: String

    public init(name: String, description: String) {
        self.name = name
        self.description = description
    }
}

public struct ClassicToolInfo: Identifiable, Hashable, Sendable {
    public var id: String { className }
    public let className: String
    public let name: String
    public let description: String

    public init(className: String, name: String, description: String) {
        self.className = className
        self.name = name
        self.description = description
    }
}

public struct TelemetrySnapshot: Hashable, Sendable {
    public var totalInstructions: Int = 0
    public var countR: Int = 0
    public var countI: Int = 0
    public var countJ: Int = 0
    public var catAlu: Int = 0
    public var catJump: Int = 0
    public var catBranch: Int = 0
    public var catMemory: Int = 0
    public var catOther: Int = 0
    public var cacheAccesses: Int = 0
    public var cacheHits: Int = 0
    public var cacheMisses: Int = 0
    public var sevenSegLeft: Int = 0
    public var sevenSegRight: Int = 0
    public var mmioDisplayText: String = ""
    public var mmioRxCtrl: Int = 0
    public var mmioTxCtrl: Int = 1

    public init(
        totalInstructions: Int = 0,
        countR: Int = 0,
        countI: Int = 0,
        countJ: Int = 0,
        catAlu: Int = 0,
        catJump: Int = 0,
        catBranch: Int = 0,
        catMemory: Int = 0,
        catOther: Int = 0,
        cacheAccesses: Int = 0,
        cacheHits: Int = 0,
        cacheMisses: Int = 0,
        sevenSegLeft: Int = 0,
        sevenSegRight: Int = 0,
        mmioDisplayText: String = "",
        mmioRxCtrl: Int = 0,
        mmioTxCtrl: Int = 1
    ) {
        self.totalInstructions = totalInstructions
        self.countR = countR
        self.countI = countI
        self.countJ = countJ
        self.catAlu = catAlu
        self.catJump = catJump
        self.catBranch = catBranch
        self.catMemory = catMemory
        self.catOther = catOther
        self.cacheAccesses = cacheAccesses
        self.cacheHits = cacheHits
        self.cacheMisses = cacheMisses
        self.sevenSegLeft = sevenSegLeft
        self.sevenSegRight = sevenSegRight
        self.mmioDisplayText = mmioDisplayText
        self.mmioRxCtrl = mmioRxCtrl
        self.mmioTxCtrl = mmioTxCtrl
    }

    public var cacheHitRate: Double {
        cacheAccesses > 0 ? Double(cacheHits) / Double(cacheAccesses) : 0.0
    }
}

public struct ExecutionStateSnapshot: Sendable {
    public var assembled: Bool = false
    public var running: Bool = false
    public var started: Bool = false
    public var reset: Bool = true
    public var pc: Int = 0x00400000
    public var lastExecutedPC: Int = -1
    public var inDelaySlot: Bool = false
    public var canBackstep: Bool = false
    public var lastWrittenDataAddress: Int? = nil
    public var gpr: [RegisterItem] = []
    public var cp0: [RegisterItem] = []
    public var cp1: [CP1RegisterItem] = []
    public var cp1Flags: [Bool] = Array(repeating: false, count: 8)
    public var changedGpr: Set<Int> = []
    public var changedCp0: Set<Int> = []
    public var changedCp1: Set<Int> = []
    public var memoryMap: ActiveMemoryMap = .default
    public var telemetry: TelemetrySnapshot = TelemetrySnapshot()

    public init() {}
}

// MARK: - MARS Settings Model

public struct MarsSettingsModel: Equatable, Sendable {
    // Assembler & Execution (synced with real MARS backend)
    public var extendedAssembler: Bool = true
    public var assembleOnOpen: Bool = false
    public var assembleAll: Bool = false
    public var labelWindowVisibility: Bool = false
    public var displayAddressesInHex: Bool = true
    public var displayValuesInHex: Bool = true
    public var exceptionHandlerEnabled: Bool = false
    public var exceptionHandlerPath: String = ""
    public var delayedBranching: Bool = false
    public var warningsAreErrors: Bool = false
    public var programArguments: Bool = false
    public var dataSegmentHighlighting: Bool = true
    public var registersHighlighting: Bool = true
    public var startAtMain: Bool = false
    public var popupSyscallInput: Bool = false
    public var selfModifyingCode: Bool = false
    public var memoryConfiguration: String = "Default"

    // Native Editor Preferences (stored in UserDefaults)
    public var editorFontFamily: String = MarsFonts.systemMonoSentinel
    public var editorFontSize: Double = 13.5
    public var editorTabSize: Int = 4
    public var showLineNumbers: Bool = true
    public var highlightCurrentLine: Bool = true
    public var autoIndent: Bool = true
    public var popupInstructionGuidance: Bool = true
    public var popupPrefixLength: Int = 2

    // Global UI Scale (0.85 .. 1.50)
    public var uiScale: Double = 1.0

    // Suggestion Mode & Auto-Save
    public var suggestionMode: MipsSuggestionMode = .smart
    public var autoSaveEnabled: Bool = true

    // All-Dark Theme, Liquid Glass Depth & Visual Typing FX (stored in UserDefaults)
    public var themeId: String = "martian_obsidian"
    public var glassStyle: MarsGlassStyle = .balanced
    public var cursorStyle: MarsCursorStyle = .bar
    public var cursorBlinkMode: MarsCursorBlinkMode = .smoothPulse
    public var cursorTrailStyle: MarsCursorTrailStyle = .comet
    public var keystrokeFXStyle: MarsKeystrokeFXStyle = .ember
    public var cursorGlowIntensity: MarsCursorGlowIntensity = .balanced
    public var typingEffectsEnabled: Bool = true
    public var smoothCursorEnabled: Bool = true
    public var cursorTrailEnabled: Bool = true
    public var keystrokeGlowEnabled: Bool = true
    public var activeLineGlowEnabled: Bool = true
    public var cursorJumpPingEnabled: Bool = true
    public var syntaxAdaptiveCaretEnabled: Bool = false

    public init() {}
}

// MARK: - Fast Zero-Regex Disassembly Tokenizer & Same-Symbol Occurrence Matcher

public enum MipsDisassemblyTokenKind: Equatable, Sendable {
    case opcode
    case register
    case number
    case punctuation
    case plain
}

public struct MipsDisassemblyToken: Equatable, Sendable {
    public let text: String
    public let kind: MipsDisassemblyTokenKind

    public init(text: String, kind: MipsDisassemblyTokenKind) {
        self.text = text
        self.kind = kind
    }
}

public enum MipsTokenHighlight {
    /// Single-pass fast tokenizer for MARS basic disassembly lines (e.g. `addi $8,$0,0x0000002a`).
    public static func tokenizeBasicInstruction(_ line: String) -> [MipsDisassemblyToken] {
        guard !line.isEmpty else { return [] }
        let chars = Array(line)
        let n = chars.count
        var i = 0
        var seenOpcode = false
        var tokens: [MipsDisassemblyToken] = []
        tokens.reserveCapacity(10)

        func isIdentChar(_ c: Character) -> Bool {
            c.isLetter || c.isNumber || c == "_" || c == "."
        }

        while i < n {
            let c = chars[i]

            // Whitespace run
            if c.isWhitespace {
                let start = i
                while i < n && chars[i].isWhitespace { i += 1 }
                tokens.append(MipsDisassemblyToken(text: String(chars[start..<i]), kind: .plain))
                continue
            }

            // Punctuation
            if c == "," || c == "(" || c == ")" || c == ":" {
                tokens.append(MipsDisassemblyToken(text: String(c), kind: .punctuation))
                i += 1
                continue
            }

            // Register ($t0, $8, $f12, $zero, etc.)
            if c == "$" {
                let start = i
                i += 1
                while i < n && (chars[i].isLetter || chars[i].isNumber) { i += 1 }
                let slice = String(chars[start..<i])
                tokens.append(MipsDisassemblyToken(text: slice, kind: slice.count > 1 ? .register : .plain))
                continue
            }

            // Numeric literal (0x..., -0x..., decimal, -decimal)
            if c.isNumber || (c == "-" && i + 1 < n && chars[i + 1].isNumber) {
                let start = i
                if c == "-" { i += 1 }
                if i + 1 < n && chars[i] == "0" && (chars[i + 1] == "x" || chars[i + 1] == "X") {
                    i += 2
                    while i < n && chars[i].isHexDigit { i += 1 }
                } else {
                    while i < n && (chars[i].isNumber || chars[i] == "." || chars[i] == "e" || chars[i] == "E") {
                        if (chars[i] == "e" || chars[i] == "E") && i + 1 < n && (chars[i + 1] == "+" || chars[i + 1] == "-") {
                            i += 2
                        } else {
                            i += 1
                        }
                    }
                }
                tokens.append(MipsDisassemblyToken(text: String(chars[start..<i]), kind: .number))
                continue
            }

            // Word / Opcode
            if isIdentChar(c) {
                let start = i
                while i < n && isIdentChar(chars[i]) { i += 1 }
                let word = String(chars[start..<i])
                if !seenOpcode {
                    seenOpcode = true
                    tokens.append(MipsDisassemblyToken(text: word, kind: .opcode))
                } else {
                    tokens.append(MipsDisassemblyToken(text: word, kind: .plain))
                }
                continue
            }

            // Fallback single char
            tokens.append(MipsDisassemblyToken(text: String(c), kind: .plain))
            i += 1
        }
        return tokens
    }

    @inline(__always)
    private static func isSymbolUTF16(_ u: unichar) -> Bool {
        // A-Z, a-z, 0-9, '_', '$', '.'
        (u >= 65 && u <= 90)
            || (u >= 97 && u <= 122)
            || (u >= 48 && u <= 57)
            || u == 95 || u == 36 || u == 46
    }

    @inline(__always)
    private static func isPureNumber(_ token: String) -> Bool {
        guard !token.isEmpty else { return false }
        var chars = token[...]
        if chars.first == "-" { chars = chars.dropFirst() }
        if chars.hasPrefix("0x") || chars.hasPrefix("0X") {
            let digits = chars.dropFirst(2)
            return !digits.isEmpty && digits.allSatisfy(\.isHexDigit)
        }
        return !chars.isEmpty && chars.allSatisfy(\.isNumber)
    }

    /// Finds matching whole-word occurrences of the MIPS symbol (`$reg`, label, opcode, `.directive`)
    /// at `caretLocation`, skipping comments (`#...`) and quoted string/char literals.
    /// Returns an empty list if there are fewer than 2 occurrences or the caret is inside a comment/string/number.
    public static func findSymbolOccurrences(
        in ns: NSString,
        caretLocation: Int,
        maxMatches: Int = 200
    ) -> (token: String, ranges: [NSRange]) {
        let len = ns.length
        guard len > 1, len <= 250_000 else { return ("", []) }
        let loc = max(0, min(caretLocation, len))

        // Determine if caret touches a symbol char (prefer left if right isn't symbol)
        var anchor = loc
        if anchor < len && isSymbolUTF16(ns.character(at: anchor)) {
            // ok
        } else if anchor > 0 && isSymbolUTF16(ns.character(at: anchor - 1)) {
            anchor -= 1
        } else {
            return ("", [])
        }

        // Check line context so we don't highlight occurrences when caret is in a comment or string
        let lineRange = ns.lineRange(for: NSRange(location: anchor, length: 0))
        var inDouble = false
        var inSingle = false
        var escaped = false
        var p = lineRange.location
        while p <= anchor && p < len {
            let ch = ns.character(at: p)
            if escaped {
                escaped = false
            } else if ch == 92 && (inDouble || inSingle) { // '\'
                escaped = true
            } else if ch == 34 && !inSingle { // '"'
                inDouble.toggle()
            } else if ch == 39 && !inDouble { // '\''
                inSingle.toggle()
            } else if ch == 35 && !inDouble && !inSingle { // '#'
                return ("", [])
            }
            p += 1
        }
        if inDouble || inSingle { return ("", []) }

        var start = anchor
        while start > 0 && isSymbolUTF16(ns.character(at: start - 1)) {
            start -= 1
        }
        var end = anchor + 1
        while end < len && isSymbolUTF16(ns.character(at: end)) {
            end += 1
        }
        let tokenLen = end - start
        guard tokenLen >= 2, tokenLen <= 64 else { return ("", []) }

        let token = ns.substring(with: NSRange(location: start, length: tokenLen))
        if isPureNumber(token) { return ("", []) }

        // Scan document once skipping comments and strings
        let targetUnits = Array(token.utf16)
        let firstUnit = targetUnits[0]
        var ranges: [NSRange] = []
        ranges.reserveCapacity(12)

        var idx = 0
        var scanDouble = false
        var scanSingle = false
        var scanEscaped = false
        var inComment = false

        while idx < len {
            let ch = ns.character(at: idx)
            if ch == 10 || ch == 13 {
                scanDouble = false
                scanSingle = false
                scanEscaped = false
                inComment = false
                idx += 1
                continue
            }
            if inComment {
                idx += 1
                continue
            }
            if scanEscaped {
                scanEscaped = false
                idx += 1
                continue
            }
            if ch == 92 && (scanDouble || scanSingle) {
                scanEscaped = true
                idx += 1
                continue
            }
            if ch == 34 && !scanSingle {
                scanDouble.toggle()
                idx += 1
                continue
            }
            if ch == 39 && !scanDouble {
                scanSingle.toggle()
                idx += 1
                continue
            }
            if scanDouble || scanSingle {
                idx += 1
                continue
            }
            if ch == 35 {
                inComment = true
                idx += 1
                continue
            }

            if ch == firstUnit && idx + tokenLen <= len {
                let prevIsSym = idx > 0 && isSymbolUTF16(ns.character(at: idx - 1))
                let nextIsSym = (idx + tokenLen) < len && isSymbolUTF16(ns.character(at: idx + tokenLen))
                if !prevIsSym && !nextIsSym {
                    var matched = true
                    var k = 1
                    while k < tokenLen {
                        if ns.character(at: idx + k) != targetUnits[k] {
                            matched = false
                            break
                        }
                        k += 1
                    }
                    if matched {
                        ranges.append(NSRange(location: idx, length: tokenLen))
                        if ranges.count >= maxMatches { break }
                        idx += tokenLen
                        continue
                    }
                }
            }
            idx += 1
        }

        guard ranges.count >= 2 else { return ("", []) }
        return (token, ranges)
    }
}

// MARK: - Interactive Input & Syscall Dialog Requests

public struct PendingInputRequest: Identifiable, Sendable {
    public var id: Int { requestId }
    public let requestId: Int
    public let kind: String // int, float, double, string, char
    public let prompt: String
    public let maxLength: Int
    public let popup: Bool

    public init(requestId: Int, kind: String, prompt: String, maxLength: Int, popup: Bool) {
        self.requestId = requestId
        self.kind = kind
        self.prompt = prompt
        self.maxLength = maxLength
        self.popup = popup
    }
}

public struct PendingDialogRequest: Identifiable, Sendable {
    public var id: Int { requestId }
    public let requestId: Int
    public let kind: String // message, confirm, input
    public let expectedKind: String
    public let message: String
    public let messageType: Int

    public init(requestId: Int, kind: String, expectedKind: String, message: String, messageType: Int) {
        self.requestId = requestId
        self.kind = kind
        self.expectedKind = expectedKind
        self.message = message
        self.messageType = messageType
    }
}

// MARK: - Run Speed Table (37 clean ticks: 0.05..30 inst/s + index 36 = Max Speed)

public enum MarsRunSpeed {
    public static let table: [Double] = [
        0.05, 0.1, 0.2, 0.3, 0.4, 0.5, 1, 2, 3, 4, 5,
        6, 7, 8, 9, 10, 11, 12, 13, 14, 15,
        16, 17, 18, 19, 20, 21, 22, 23, 24, 25,
        26, 27, 28, 29, 30, 40
    ]
    public static let maxIndex: Int = 36
    public static let interactionLimit: Int = 35

    public static func clampedIndex(_ index: Int) -> Int {
        max(0, min(maxIndex, index))
    }

    public static func speed(for index: Int) -> Double {
        table[clampedIndex(index)]
    }

    public static func label(for index: Int) -> String {
        let clamped = clampedIndex(index)
        if clamped <= interactionLimit {
            let v = table[clamped]
            if v < 1 {
                return String(format: "%.2g inst/s", v)
            }
            return "\(Int(v)) inst/s"
        }
        return "Max Speed"
    }
}

// MARK: - Data Segment Base Presets (matches MARS DataSegmentWindow.java)

public enum DataSegmentPreset: String, CaseIterable, Identifiable, Sendable {
    case data = ".data"
    case gp = "current $gp"
    case sp = "current $sp"
    case heap = "heap"
    case extern = ".extern"
    case kdata = ".kdata"
    case mmio = "MMIO"
    case text = ".text"

    public var id: String { rawValue }

    public func address(memoryMap: ActiveMemoryMap, gpr: [RegisterItem]) -> Int {
        switch self {
        case .data: return memoryMap.dataBase
        case .gp: return gpr.first(where: { $0.number == 28 })?.value ?? memoryMap.globalPointer
        case .sp: return gpr.first(where: { $0.number == 29 })?.value ?? memoryMap.stackPointer
        case .heap: return memoryMap.heapBase
        case .extern: return memoryMap.externBase
        case .kdata: return memoryMap.kernelDataBase
        case .mmio: return memoryMap.mmioBase
        case .text: return memoryMap.textBase
        }
    }

    public func label(memoryMap: ActiveMemoryMap, gpr: [RegisterItem], hex: Bool) -> String {
        let addr = address(memoryMap: memoryMap, gpr: gpr)
        return "\(MarsFormat.formatAddress(addr, hex: hex)) (\(rawValue))"
    }
}

// MARK: - Starter Templates

public struct MipsTemplate: Identifiable, Sendable {
    public let id: UUID
    public let name: String
    public let subtitle: String
    public let filename: String
    public let code: String

    public init(id: UUID = UUID(), name: String, subtitle: String, filename: String, code: String) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.filename = filename
        self.code = code
    }

    public static let all: [MipsTemplate] = [
        MipsTemplate(
            name: "Hello World",
            subtitle: "Classic MIPS syscall 4 & 10 starter",
            filename: "hello.asm",
            code: """
            # MARS MIPS Assembly — Hello World
            .data
            greeting: .asciiz "Hello from MARS for macOS!\\n"

            .text
            .globl main
            main:
                li   $v0, 4             # syscall 4: print_string
                la   $a0, greeting
                syscall

                li   $v0, 10            # syscall 10: exit
                syscall
            """
        ),
        MipsTemplate(
            name: "Fibonacci Sequence",
            subtitle: "Iterative loop computing first 15 Fibonacci numbers",
            filename: "fibonacci.asm",
            code: """
            # Compute and print the first 15 Fibonacci numbers
            .data
            title:  .asciiz "Fibonacci sequence:\\n"
            sep:    .asciiz ", "
            nl:     .asciiz "\\n"
            fibs:   .word   0:15

            .text
            .globl main
            main:
                li   $v0, 4
                la   $a0, title
                syscall

                la   $s0, fibs          # array pointer
                li   $t0, 0             # F(0)
                li   $t1, 1             # F(1)
                li   $t2, 0             # index i
                li   $t3, 15            # count

            loop:
                beq  $t2, $t3, done
                sw   $t0, 0($s0)

                li   $v0, 1
                move $a0, $t0
                syscall

                addi $t2, $t2, 1
                beq  $t2, $t3, skip_sep
                li   $v0, 4
                la   $a0, sep
                syscall

            skip_sep:
                add  $t4, $t0, $t1
                move $t0, $t1
                move $t1, $t4
                addi $s0, $s0, 4
                j    loop

            done:
                li   $v0, 4
                la   $a0, nl
                syscall

                li   $v0, 10
                syscall
            """
        ),
        MipsTemplate(
            name: "Interactive Sum (Syscalls)",
            subtitle: "Reads two integers via Run I/O or Popup and prints their sum",
            filename: "interactive_sum.asm",
            code: """
            # Interactive MIPS Calculator — tests syscall 5 (read_int) and syscall 1 (print_int)
            .data
            prompt1: .asciiz "Enter first integer: "
            prompt2: .asciiz "Enter second integer: "
            result:  .asciiz "Sum = "
            nl:      .asciiz "\\n"

            .text
            .globl main
            main:
                li   $v0, 4
                la   $a0, prompt1
                syscall

                li   $v0, 5             # read_int -> $v0
                syscall
                move $s0, $v0

                li   $v0, 4
                la   $a0, prompt2
                syscall

                li   $v0, 5
                syscall
                move $s1, $v0

                add  $s2, $s0, $s1

                li   $v0, 4
                la   $a0, result
                syscall

                li   $v0, 1
                move $a0, $s2
                syscall

                li   $v0, 4
                la   $a0, nl
                syscall

                li   $v0, 10
                syscall
            """
        ),
        MipsTemplate(
            name: "Bitmap Display Sunset",
            subtitle: "Draws a Martian gradient on the Bitmap Display tool ($gp, 64x64)",
            filename: "bitmap_mars.asm",
            code: """
            # Bitmap Display Demo — Open Tools -> Bitmap Display
            # Settings: Base = 0x10008000 ($gp), Unit = 8x8, Display = 512x512 (64x64 units)
            .text
            .globl main
            main:
                li   $s0, 0x10008000    # framebuffer base ($gp)
                li   $t0, 0             # y = 0..63
            y_loop:
                li   $t1, 0             # x = 0..63
            x_loop:
                # Compute warm Martian sunset RGB: R = 255 - y*2, G = 40 + x*2, B = 32 + y*2
                sll  $t2, $t0, 1
                li   $t3, 255
                sub  $t3, $t3, $t2      # R
                sll  $t4, $t1, 1
                addi $t4, $t4, 40       # G
                sll  $t5, $t0, 1
                addi $t5, $t5, 32       # B

                sll  $t3, $t3, 16
                sll  $t4, $t4, 8
                or   $t6, $t3, $t4
                or   $t6, $t6, $t5

                sw   $t6, 0($s0)
                addi $s0, $s0, 4
                addi $t1, $t1, 1
                blt  $t1, 64, x_loop

                addi $t0, $t0, 1
                blt  $t0, 64, y_loop

                li   $v0, 10
                syscall
            """
        ),
        MipsTemplate(
            name: "Blank Assembly File",
            subtitle: "Empty .data and .text skeleton",
            filename: "untitled.asm",
            code: """
            .data

            .text
            .globl main
            main:

                li   $v0, 10
                syscall
            """
        )
    ]
}
