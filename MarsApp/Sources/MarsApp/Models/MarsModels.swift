import Foundation
import SwiftUI

/// Explicit alias to the SwiftUI `State` property wrapper (avoids macOS 27 CLT missing `SwiftUIMacros` plugin).
public typealias ViewState<Value> = SwiftUI.State<Value>

// MARK: - Formatting Helpers

public enum MarsFormat {
    public static func hex32(_ value: Int32) -> String {
        String(format: "0x%08x", UInt32(bitPattern: value))
    }

    public static func hex32(_ value: Int) -> String {
        hex32(Int32(truncatingIfNeeded: value))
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
        case 32: return "  "
        case 33...126:
            return String(UnicodeScalar(b)!)
        default:
            return "·"
        }
    }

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
}

// MARK: - Workspace Mode & Navigation

public enum WorkspaceMode: String, CaseIterable, Identifiable {
    case edit = "Edit"
    case execute = "Execute"
    public var id: String { rawValue }
}

public enum ConsoleTab: String, CaseIterable, Identifiable {
    case messages = "MARS Messages"
    case runIO = "Run I/O"
    public var id: String { rawValue }
}

public enum RegisterBankTab: String, CaseIterable, Identifiable {
    case registers = "Registers"
    case cp1 = "Coproc 1"
    case cp0 = "Coproc 0"
    public var id: String { rawValue }
}

public enum NativeToolKind: String, CaseIterable, Identifiable, Hashable {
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
    public var pendingJumpLine: Int? = nil
    public var pendingJumpToken: Int = 0

    public init(id: UUID = UUID(), title: String, fileURL: URL? = nil, content: String = "", isDirty: Bool = false) {
        self.id = id
        self.title = title
        self.fileURL = fileURL
        self.content = content
        self.isDirty = isDirty
    }

    public var displayName: String {
        fileURL?.lastPathComponent ?? title
    }

    public func jumpTo(line: Int) {
        pendingJumpLine = max(1, line)
        pendingJumpToken &+= 1
    }
}

// MARK: - Backend Data Models

public struct AssemblerErrorItem: Identifiable, Hashable, Sendable {
    public let id = UUID()
    public let filename: String
    public let line: Int
    public let position: Int
    public let message: String
    public let isWarning: Bool
}

public struct TextSegmentRow: Identifiable, Hashable, Sendable {
    public var id: Int { address }
    public let address: Int
    public let code: Int
    public let basic: String
    public let source: String
    public let sourceLine: Int
    public let sourceFile: String
}

public struct LabelSymbol: Identifiable, Hashable, Sendable {
    public var id: String { "\(scope):\(name):\(address)" }
    public let name: String
    public let address: Int
    public let isData: Bool
    public let scope: String
}

public struct RegisterItem: Identifiable, Hashable, Sendable {
    public var id: Int { number }
    public let number: Int
    public let name: String
    public let value: Int
}

public struct CP1RegisterItem: Identifiable, Hashable, Sendable {
    public var id: Int { number }
    public let number: Int
    public let name: String
    public let rawInt: Int
    public let floatValue: String
    public let doubleRawHex: String
    public let doubleValue: String
}

public struct MemoryWord: Identifiable, Hashable, Sendable {
    public var id: Int { address }
    public let address: Int
    public let value: Int
}

public struct MemoryConfigInfo: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let items: [MemoryConfigAddressItem]
}

public struct MemoryConfigAddressItem: Identifiable, Hashable, Sendable {
    public var id: String { name }
    public let name: String
    public let address: Int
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

    public static let `default` = ActiveMemoryMap()
}

public struct DumpSegmentInfo: Identifiable, Hashable, Sendable {
    public var id: String { name }
    public let name: String
    public let baseAddress: Int
    public let highAddress: Int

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
}

public struct InstructionDoc: Identifiable, Hashable, Sendable {
    public var id: String { "\(name):\(example)" }
    public let name: String
    public let example: String
    public let description: String
    public let isBasic: Bool
}

public struct DirectiveDoc: Identifiable, Hashable, Sendable {
    public var id: String { name }
    public let name: String
    public let description: String
}

public struct ClassicToolInfo: Identifiable, Hashable, Sendable {
    public var id: String { className }
    public let className: String
    public let name: String
    public let description: String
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

    // All-Dark Theme & Visual Typing FX (stored in UserDefaults)
    public var themeId: String = "martian_obsidian"
    public var cursorStyle: MarsCursorStyle = .bar
    public var cursorBlinkMode: MarsCursorBlinkMode = .smoothPulse
    public var typingEffectsEnabled: Bool = true
    public var smoothCursorEnabled: Bool = true
    public var cursorTrailEnabled: Bool = true
    public var keystrokeGlowEnabled: Bool = true
    public var activeLineGlowEnabled: Bool = true
}

// MARK: - Interactive Input & Syscall Dialog Requests

public struct PendingInputRequest: Identifiable, Sendable {
    public var id: Int { requestId }
    public let requestId: Int
    public let kind: String // int, float, double, string, char
    public let prompt: String
    public let maxLength: Int
    public let popup: Bool
}

public struct PendingDialogRequest: Identifiable, Sendable {
    public var id: Int { requestId }
    public let requestId: Int
    public let kind: String // message, confirm, input
    public let expectedKind: String
    public let message: String
    public let messageType: Int
}

// MARK: - Run Speed Table (matches MARS RunSpeedPanel.java exactly!)

public enum MarsRunSpeed {
    public static let table: [Double] = [
        0.05, 0.1, 0.2, 0.3, 0.4, 0.5, 1, 2, 3, 4, 5,
        6, 7, 8, 9, 10, 11, 12, 13, 14, 15,
        16, 17, 18, 19, 20, 21, 22, 23, 24, 25,
        26, 27, 28, 29, 30, 40, 40, 40, 40, 40, 40
    ]
    public static let maxIndex: Int = 40
    public static let interactionLimit: Int = 35

    public static func speed(for index: Int) -> Double {
        let clamped = max(0, min(maxIndex, index))
        return table[clamped]
    }

    public static func label(for index: Int) -> String {
        let clamped = max(0, min(maxIndex, index))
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

public enum DataSegmentPreset: String, CaseIterable, Identifiable {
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
    public let id = UUID()
    public let name: String
    public let subtitle: String
    public let filename: String
    public let code: String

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
