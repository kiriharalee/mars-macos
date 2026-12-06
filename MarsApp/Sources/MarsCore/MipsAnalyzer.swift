import Foundation
import SwiftUI
import AppKit

// MARK: - Suggestion Mode (Original MARS vs Smart VS Code-style IDE)

public enum MipsSuggestionMode: String, CaseIterable, Identifiable, Sendable {
    case smart = "smart"
    case original = "original"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .smart: return "Smart IDE (VS Code)"
        case .original: return "Original MARS"
        }
    }

    public var shortLabel: String {
        switch self {
        case .smart: return "Smart"
        case .original: return "Original"
        }
    }

    public var symbolName: String {
        switch self {
        case .smart: return "sparkles"
        case .original: return "text.badge.checkmark"
        }
    }
}

// MARK: - Live Diagnostic Model (VS Code-style Inline Squiggles & Quick Fixes)

public enum MipsDiagnosticSeverity: String, Sendable {
    case error
    case warning
    case hint

    public var color: Color {
        switch self {
        case .error: return .red
        case .warning: return .orange
        case .hint: return .cyan
        }
    }

    public var nsColor: NSColor {
        switch self {
        case .error: return .systemRed
        case .warning: return .systemOrange
        case .hint: return .systemTeal
        }
    }

    public var symbolName: String {
        switch self {
        case .error: return "xmark.octagon.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .hint: return "lightbulb.fill"
        }
    }
}

public struct MipsLiveDiagnostic: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let line: Int                 // 1-based line number
    public let column: Int               // 1-based UTF-16 code unit offset
    public let length: Int               // length in UTF-16 code units
    public let severity: MipsDiagnosticSeverity
    public let code: String              // e.g. "MIPS001"
    public let message: String
    public let suggestion: String?
    public let replacementToken: String? // Optional 1-click quick-fix replacement
    public let expectedToken: String?    // Exact token text at (line, column, length) for safe Quick Fix

    public init(
        id: UUID = UUID(),
        line: Int,
        column: Int,
        length: Int,
        severity: MipsDiagnosticSeverity,
        code: String,
        message: String,
        suggestion: String? = nil,
        replacementToken: String? = nil,
        expectedToken: String? = nil
    ) {
        self.id = id
        self.line = line
        self.column = column
        self.length = length
        self.severity = severity
        self.code = code
        self.message = message
        self.suggestion = suggestion
        self.replacementToken = replacementToken
        self.expectedToken = expectedToken
    }
}

// MARK: - Context-Aware Autocomplete Candidate

public struct MipsCompletionItem: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable {
        case basicInstruction = "basic"
        case pseudoInstruction = "pseudo"
        case directive = "directive"
        case register = "register"
        case label = "label"
    }

    public var id: String { "\(kind.rawValue):\(insertText):\(title)" }
    public let kind: Kind
    public let title: String
    public let insertText: String
    public let detail: String
    public let badge: String
    public let expectsOperandSpace: Bool

    public init(
        kind: Kind,
        title: String,
        insertText: String,
        detail: String,
        badge: String,
        expectsOperandSpace: Bool = false
    ) {
        self.kind = kind
        self.title = title
        self.insertText = insertText
        self.detail = detail
        self.badge = badge
        self.expectsOperandSpace = expectsOperandSpace
    }
}

// MARK: - Live MIPS Static Analyzer (VS Code-style Diagnostics + Quick Fixes)

public enum MipsStaticAnalyzer {

    public static let validRegisters: Set<String> = [
        "$zero", "$at", "$v0", "$v1", "$a0", "$a1", "$a2", "$a3",
        "$t0", "$t1", "$t2", "$t3", "$t4", "$t5", "$t6", "$t7", "$t8", "$t9",
        "$s0", "$s1", "$s2", "$s3", "$s4", "$s5", "$s6", "$s7",
        "$k0", "$k1", "$gp", "$sp", "$fp", "$ra",
        "$0","$1","$2","$3","$4","$5","$6","$7","$8","$9","$10","$11","$12","$13","$14","$15",
        "$16","$17","$18","$19","$20","$21","$22","$23","$24","$25","$26","$27","$28","$29","$30","$31",
        "$f0","$f1","$f2","$f3","$f4","$f5","$f6","$f7","$f8","$f9","$f10","$f11","$f12","$f13","$f14","$f15",
        "$f16","$f17","$f18","$f19","$f20","$f21","$f22","$f23","$f24","$f25","$f26","$f27","$f28","$f29","$f30","$f31"
    ]

    public static let registerDocs: [(String, String)] = [
        ("$t0", "Temporary register 0 (caller-saved)"),
        ("$t1", "Temporary register 1 (caller-saved)"),
        ("$t2", "Temporary register 2 (caller-saved)"),
        ("$t3", "Temporary register 3 (caller-saved)"),
        ("$t4", "Temporary register 4 (caller-saved)"),
        ("$t5", "Temporary register 5 (caller-saved)"),
        ("$t6", "Temporary register 6 (caller-saved)"),
        ("$t7", "Temporary register 7 (caller-saved)"),
        ("$t8", "Temporary register 8 (caller-saved)"),
        ("$t9", "Temporary register 9 (caller-saved)"),
        ("$s0", "Saved register 0 (callee-saved)"),
        ("$s1", "Saved register 1 (callee-saved)"),
        ("$s2", "Saved register 2 (callee-saved)"),
        ("$s3", "Saved register 3 (callee-saved)"),
        ("$s4", "Saved register 4 (callee-saved)"),
        ("$s5", "Saved register 5 (callee-saved)"),
        ("$s6", "Saved register 6 (callee-saved)"),
        ("$s7", "Saved register 7 (callee-saved)"),
        ("$a0", "Argument 1 (syscall string/int input)"),
        ("$a1", "Argument 2 (syscall buffer/status)"),
        ("$a2", "Argument 3 (syscall length)"),
        ("$a3", "Argument 4"),
        ("$v0", "Function return value / Syscall service number"),
        ("$v1", "Function return value 2"),
        ("$sp", "Stack pointer"),
        ("$ra", "Return address (set by jal)"),
        ("$zero", "Constant 0 (hardwired, read-only)"),
        ("$fp", "Frame pointer"),
        ("$gp", "Global pointer"),
        ("$at", "Assembler temporary (reserved for pseudo-instructions)"),
        ("$k0", "Kernel temporary 0 (exception handler)"),
        ("$k1", "Kernel temporary 1 (exception handler)"),
        ("$f0", "FP return value / single or double pair ($f0-$f1)"),
        ("$f12", "FP argument 1 (print_float / print_double)"),
        ("$f2", "FP temporary ($f2-$f3)"),
        ("$f4", "FP temporary ($f4-$f5)")
    ]

    private static let everydayRegisters: Set<String> = [
        "$t0", "$t1", "$t2", "$t3", "$t4", "$t5", "$t6", "$t7", "$t8", "$t9",
        "$s0", "$s1", "$s2", "$s3", "$s4", "$s5", "$s6", "$s7",
        "$a0", "$a1", "$a2", "$a3", "$v0", "$v1",
        "$sp", "$ra", "$zero", "$fp"
    ]

    private static let coreEverydayOpcodes: Set<String> = [
        "li", "la", "lw", "sw", "lb", "sb", "move",
        "add", "addi", "addiu", "addu", "sub", "subu", "mul", "div", "rem",
        "and", "andi", "or", "ori", "xor", "nor",
        "sll", "srl", "sra", "slt", "slti",
        "beq", "bne", "blt", "ble", "bgt", "bge", "beqz", "bnez",
        "j", "jal", "jr", "nop", "syscall"
    ]

    private static let standaloneInstructions: Set<String> = [
        "syscall", "nop", "eret", "break"
    ]

    private static let standaloneDirectives: Set<String> = [
        ".data", ".text", ".kdata", ".ktext", ".end_macro"
    ]

    private static let commonDirectivesOrder: [String] = [
        ".data", ".text", ".word", ".asciiz", ".ascii", ".byte",
        ".space", ".globl", ".align", ".eqv", ".macro", ".end_macro"
    ]

    private static let knownDirectives: Set<String> = [
        ".data", ".text", ".word", ".ascii", ".asciiz", ".byte", ".align", ".half",
        ".space", ".double", ".float", ".extern", ".kdata", ".ktext", ".globl",
        ".set", ".eqv", ".macro", ".end_macro", ".include"
    ]

    private static let writeDestFirstOps: Set<String> = [
        "add", "addu", "addi", "addiu", "sub", "subu", "subi", "and", "andi", "or", "ori",
        "xor", "xori", "nor", "slt", "sltu", "slti", "sltiu", "sll", "srl", "sra",
        "sllv", "srlv", "srav", "mul", "mulo", "mulou", "rem", "remu", "abs", "neg",
        "negu", "not", "li", "la", "lui", "move", "lw", "lh", "lhu", "lb", "lbu",
        "mfhi", "mflo", "seq", "sge", "sgeu", "sgt", "sgtu", "sle", "sleu", "sne",
        "ror", "rol", "sge", "ulw", "ulh", "ulhu", "lwl", "lwr"
    ]

    private static let threeRegALUOps: Set<String> = ["add", "addu", "sub", "subu", "and", "or", "xor", "nor", "slt", "sltu"]
    private static let immALUOps: Set<String> = ["addi", "addiu", "andi", "ori", "xori", "slti", "sltiu"]
    private static let wordMemOps: Set<String> = ["lw", "sw", "lwc1", "swc1", "ll", "sc"]
    private static let shiftImmOps: Set<String> = ["sll", "srl", "sra"]

    // Double-precision FP register parity sets
    private static let allEvenDoubleOps: Set<String> = [
        "add.d", "sub.d", "mul.d", "div.d", "mov.d", "neg.d", "abs.d", "sqrt.d",
        "c.eq.d", "c.lt.d", "c.le.d", "movf.d", "movt.d", "movn.d", "movz.d"
    ]
    private static let destEvenDoubleOps: Set<String> = [
        "cvt.d.s", "cvt.d.w", "l.d", "ldc1", "mtc1.d"
    ]
    private static let srcEvenDoubleOps: Set<String> = [
        "cvt.s.d", "cvt.w.d", "s.d", "sdc1", "floor.w.d", "ceil.w.d", "round.w.d", "trunc.w.d", "mfc1.d"
    ]

    private static let branchLabelLastOps: Set<String> = [
        "beq", "bne", "blt", "ble", "bgt", "bge", "bltu", "bleu", "bgtu", "bgeu",
        "bgez", "bgtz", "blez", "bltz", "beqz", "bnez", "bgezal", "bltzal",
        "b", "j", "jal", "bc1t", "bc1f"
    ]
    private static let localBranchJumpOps: Set<String> = [
        "beq", "bne", "blt", "ble", "bgt", "bge", "bltu", "bleu", "bgtu", "bgeu",
        "bgez", "bgtz", "blez", "bltz", "beqz", "bnez", "b", "j", "bc1t", "bc1f"
    ]
    private static let callLinkOps: Set<String> = ["jal", "jalr", "bgezal", "bltzal"]
    private static let calleeSavedRegs: Set<String> = [
        "$s0", "$s1", "$s2", "$s3", "$s4", "$s5", "$s6", "$s7", "$fp",
        "$16", "$17", "$18", "$19", "$20", "$21", "$22", "$23", "$30"
    ]

    private static let validSyscallNumbers: Set<Int> = Set(
        Array(1...17) + [30, 31, 32, 33, 34, 35, 36, 40, 41, 42, 43, 44] + Array(50...59) + [60]
    )
    private static let valueReturningSyscalls: Set<Int> = [
        5, 6, 7, 9, 12, 13, 14, 15, 30, 41, 42, 43, 50, 51, 52, 53, 54
    ]

    // Hoisted compiled regexes
    private static let registerTokenRegex = try! NSRegularExpression(pattern: #"(?<![A-Za-z0-9_.])\$[A-Za-z0-9_]+"#, options: [])
    private static let identifierRegex = try! NSRegularExpression(pattern: #"^[A-Za-z_][A-Za-z0-9_.$]*$"#, options: [])
    private static let wordTokenRegex = try! NSRegularExpression(pattern: #"(?<![A-Za-z0-9_.$])[A-Za-z_][A-Za-z0-9_.$]*(?![A-Za-z0-9_.$])"#, options: [])

    // MARK: - Line Ending & UTF-16 Offset Helpers

    private static func normalizeNewlines(_ source: String) -> String {
        source.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }

    private static func utf16Column(in rawLine: String, of index: String.Index) -> Int {
        rawLine.utf16.distance(from: rawLine.utf16.startIndex, to: index) + 1
    }

    private static func utf16Length(of text: String) -> Int {
        text.utf16.count
    }

    private static func isValidIdentifier(_ text: String) -> Bool {
        let ns = text as NSString
        guard ns.length > 0 else { return false }
        return identifierRegex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) != nil
    }

    // MARK: - Label Extraction

    public static func extractLabels(from source: String) -> [(name: String, line: Int, isData: Bool)] {
        var result: [(String, Int, Bool)] = []
        var inData = false
        let lines = normalizeNewlines(source).components(separatedBy: "\n")
        for (idx, rawLine) in lines.enumerated() {
            let clean = stripCommentAndStrings(rawLine).trimmingCharacters(in: .whitespaces)
            let low = clean.lowercased()
            if low.hasPrefix(".data") || low.hasPrefix(".kdata") { inData = true }
            else if low.hasPrefix(".text") || low.hasPrefix(".ktext") { inData = false }
            if let colon = clean.firstIndex(of: ":") {
                let candidate = String(clean[..<colon]).trimmingCharacters(in: .whitespaces)
                if isValidIdentifier(candidate) {
                    result.append((candidate, idx + 1, inData))
                }
            }
        }
        return result
    }

    // MARK: - Include Collector

    private struct CollectedSymbols {
        var labelFirstLine: [String: Int] = [:]
        var includedLabels: Set<String> = []
        var definedSymbols: Set<String> = []
        var eqvMap: [String: String] = [:]
        var macroNames: Set<String> = []
        var branchTargets: Set<String> = []
        var hasUnresolvedInclude: Bool = false
    }

    private static func collectSymbols(
        lines: [String],
        isRootFile: Bool,
        sourceDirectoryURL: URL?,
        depth: Int,
        visitedPaths: inout Set<String>,
        into symbols: inout CollectedSymbols,
        diagnostics: inout [MipsLiveDiagnostic]
    ) {
        var inMacro = false

        for (idx, rawLine) in lines.enumerated() {
            let lineNum = idx + 1
            let noComment = stripComment(rawLine)
            let trimmed = noComment.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }

            let lower = trimmed.lowercased()
            if lower.hasPrefix(".macro") {
                inMacro = true
                let parts = trimmed.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "(" || $0 == "," })
                if parts.count >= 2 {
                    symbols.macroNames.insert(String(parts[1]).lowercased())
                }
                continue
            }
            if lower.hasPrefix(".end_macro") {
                inMacro = false
                continue
            }
            if lower.hasPrefix(".eqv") {
                if let (name, value) = parseEqvDirective(trimmed) {
                    symbols.eqvMap[name] = value
                }
                continue
            }
            if lower.hasPrefix(".globl") || lower.hasPrefix(".extern") {
                let parts = trimmed.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "," })
                for p in parts.dropFirst() {
                    symbols.definedSymbols.insert(String(p))
                }
                continue
            }
            if lower.hasPrefix(".include") {
                if let incPath = parseIncludePath(trimmed) {
                    if let dirURL = sourceDirectoryURL, depth < 4 {
                        let resolvedURL = dirURL.appendingPathComponent(incPath).standardizedFileURL
                        let key = resolvedURL.path
                        if !visitedPaths.contains(key) {
                            visitedPaths.insert(key)
                            if let incContent = try? String(contentsOf: resolvedURL, encoding: .utf8) {
                                let incLines = normalizeNewlines(incContent).components(separatedBy: "\n")
                                collectSymbols(
                                    lines: incLines,
                                    isRootFile: false,
                                    sourceDirectoryURL: resolvedURL.deletingLastPathComponent(),
                                    depth: depth + 1,
                                    visitedPaths: &visitedPaths,
                                    into: &symbols,
                                    diagnostics: &diagnostics
                                )
                            } else {
                                symbols.hasUnresolvedInclude = true
                            }
                        }
                    } else {
                        symbols.hasUnresolvedInclude = true
                    }
                } else {
                    symbols.hasUnresolvedInclude = true
                }
                continue
            }
            if inMacro { continue }

            // Collect label definition if present
            var rest = trimmed
            if let colon = findUnquotedColon(in: trimmed) {
                let before = String(trimmed[..<colon]).trimmingCharacters(in: .whitespaces)
                if isValidIdentifier(before) {
                    if isRootFile {
                        if let prevLine = symbols.labelFirstLine[before] {
                            let col = rawLine.range(of: before).map { utf16Column(in: rawLine, of: $0.lowerBound) } ?? 1
                            diagnostics.append(MipsLiveDiagnostic(
                                line: lineNum, column: col, length: utf16Length(of: before),
                                severity: .error, code: "MIPS002",
                                message: "Duplicate label '\(before)' (already defined on line \(prevLine)).",
                                suggestion: "Rename one of the labels so each label is unique.",
                                replacementToken: nil,
                                expectedToken: nil
                            ))
                        } else {
                            symbols.labelFirstLine[before] = lineNum
                            symbols.definedSymbols.insert(before)
                        }
                    } else {
                        symbols.includedLabels.insert(before)
                        symbols.definedSymbols.insert(before)
                    }
                    rest = String(trimmed[trimmed.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                }
            }

            // Collect local branch/jump targets in root file to distinguish loop/block labels from new functions
            if isRootFile && !rest.isEmpty && !rest.hasPrefix(".") {
                let op = String(rest.prefix(while: { !$0.isWhitespace && $0 != "," && $0 != "(" })).lowercased()
                if localBranchJumpOps.contains(op) {
                    let opPortion = String(rest.dropFirst(op.count)).trimmingCharacters(in: .whitespaces)
                    let ops = splitOperands(opPortion)
                    if let target = ops.last, isValidIdentifier(target) {
                        symbols.branchTargets.insert(target)
                    }
                }
            }
        }
    }

    // MARK: - Main Static Analysis Entry Point

    public static func analyze(
        source: String,
        knownOpcodes: Set<String>,
        extendedEnabled: Bool,
        sourceDirectoryURL: URL? = nil,
        assembleAll: Bool = false
    ) -> [MipsLiveDiagnostic] {
        var diagnostics: [MipsLiveDiagnostic] = []
        let lines = normalizeNewlines(source).components(separatedBy: "\n")

        // Pass 1: Collect labels, macros, .eqv constants, .globl symbols, and .include files
        var symbols = CollectedSymbols()
        var visitedIncludes = Set<String>()
        collectSymbols(
            lines: lines,
            isRootFile: true,
            sourceDirectoryURL: sourceDirectoryURL,
            depth: 0,
            visitedPaths: &visitedIncludes,
            into: &symbols,
            diagnostics: &diagnostics
        )

        let suppressExternalSymbolErrors = symbols.hasUnresolvedInclude || assembleAll
        let allKnownLabels = Set(symbols.labelFirstLine.keys).union(symbols.includedLabels)

        // Pass 2: Line-by-line semantic & bug inspection
        var inDataSection = false
        var insideMacro = false
        var currentFunctionName: String? = nil
        var functionHasEnded = false

        var lastKnownV0: Int? = nil
        var v0WrittenDynamically = false
        var hasSetA0Recently = false
        var hasExitSyscall = false
        var hasTextInstructions = false

        // $ra tracking (reset ONLY after jr $ra or exit syscall 10/17, NOT on loop labels!)
        var hasJal = false
        var savedRa = false

        // Per-function $sp tracking
        var spDeltaNet = 0
        var lastSpAdjustLine: Int? = nil
        var jrRaCountInFunc = 0
        var hasDynamicSpRestore = false

        func flushFunctionSpCheck() {
            if let spLine = lastSpAdjustLine,
               spDeltaNet != 0,
               jrRaCountInFunc <= 1,
               !hasDynamicSpRestore {
                let raw = lines[max(0, min(lines.count - 1, spLine - 1))]
                let firstNonWs = raw.firstIndex(where: { !$0.isWhitespace }) ?? raw.startIndex
                let col = utf16Column(in: raw, of: firstNonWs)
                let firstTok = String(raw[firstNonWs...].prefix(while: { !$0.isWhitespace }))
                diagnostics.append(MipsLiveDiagnostic(
                    line: spLine, column: col, length: max(4, utf16Length(of: firstTok)),
                    severity: .warning, code: "MIPS024",
                    message: "Unbalanced stack pointer ($sp) adjustments (net change: \(spDeltaNet > 0 ? "+\(spDeltaNet)" : "\(spDeltaNet)") bytes).",
                    suggestion: "Ensure every stack allocation ('addi $sp, $sp, -N') has a matching deallocation ('addi $sp, $sp, N').",
                    replacementToken: nil,
                    expectedToken: nil
                ))
            }
            spDeltaNet = 0
            lastSpAdjustLine = nil
            jrRaCountInFunc = 0
            hasDynamicSpRestore = false
        }

        for (idx, rawLine) in lines.enumerated() {
            let lineNum = idx + 1
            let noComment = stripComment(rawLine)
            let trimmed = noComment.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }

            // Compute UTF-16 start of trimmed statement inside rawLine
            let trimmedStartIdx = rawLine.firstIndex(where: { !$0.isWhitespace }) ?? rawLine.startIndex
            var stmtStartIdx = trimmedStartIdx
            var stmt = trimmed

            // Strip leading label if any
            if let colonInStmt = findUnquotedColon(in: stmt) {
                let candidate = String(stmt[..<colonInStmt]).trimmingCharacters(in: .whitespaces)
                if isValidIdentifier(candidate) {
                    // Any label can be a jump target -> reset statically known $v0
                    lastKnownV0 = nil
                    v0WrittenDynamically = false

                    if !inDataSection {
                        let isNewFunction = functionHasEnded && !symbols.branchTargets.contains(candidate)
                        if isNewFunction {
                            flushFunctionSpCheck()
                            hasJal = false
                            savedRa = false
                            functionHasEnded = false
                            currentFunctionName = candidate
                            hasSetA0Recently = false
                        } else if currentFunctionName == nil || candidate == "main" || (!symbols.branchTargets.contains(candidate) && spDeltaNet == 0 && jrRaCountInFunc == 0 && !hasJal) {
                            if candidate == "main" {
                                flushFunctionSpCheck()
                                hasJal = false
                                savedRa = false
                            }
                            if currentFunctionName == nil || candidate == "main" || !symbols.branchTargets.contains(candidate) {
                                currentFunctionName = candidate
                            }
                        }
                    }

                    let afterColon = stmt.index(after: colonInStmt)
                    let remainder = String(stmt[afterColon...])
                    let offsetFromTrimmed = stmt.distance(from: stmt.startIndex, to: afterColon)
                    let rawAfterColon = rawLine.index(trimmedStartIdx, offsetBy: offsetFromTrimmed, limitedBy: rawLine.endIndex) ?? rawLine.endIndex
                    stmtStartIdx = rawLine[rawAfterColon...].firstIndex(where: { !$0.isWhitespace }) ?? rawAfterColon
                    stmt = remainder.trimmingCharacters(in: .whitespaces)
                }
            }
            if stmt.isEmpty { continue }

            let opCol = utf16Column(in: rawLine, of: stmtStartIdx)
            let lowerStmt = stmt.lowercased()
            if lowerStmt.hasPrefix(".macro") { insideMacro = true; continue }
            if lowerStmt.hasPrefix(".end_macro") { insideMacro = false; continue }
            if insideMacro { continue }

            // Directives
            if stmt.hasPrefix(".") {
                let dirToken = String(stmt.prefix(while: { !$0.isWhitespace }))
                let dirLower = dirToken.lowercased()
                if dirLower == ".data" || dirLower == ".kdata" {
                    if !inDataSection {
                        flushFunctionSpCheck()
                    }
                    inDataSection = true
                } else if dirLower == ".text" || dirLower == ".ktext" {
                    inDataSection = false
                } else if !knownDirectives.contains(dirLower) {
                    let guess = nearestMatch(dirLower, in: knownDirectives)
                    diagnostics.append(MipsLiveDiagnostic(
                        line: lineNum, column: opCol, length: utf16Length(of: dirToken),
                        severity: .error, code: "MIPS003",
                        message: "Unknown assembler directive '\(dirToken)'.",
                        suggestion: guess.map { "Did you mean '\($0)'?" },
                        replacementToken: guess,
                        expectedToken: guess != nil ? dirToken : nil
                    ))
                }
                if (dirLower == ".ascii" || dirLower == ".asciiz") && hasUnclosedString(stmt) {
                    diagnostics.append(MipsLiveDiagnostic(
                        line: lineNum, column: opCol, length: utf16Length(of: stmt),
                        severity: .error, code: "MIPS004",
                        message: "Unterminated string literal in \(dirToken).",
                        suggestion: "Add a closing '\"' quote at the end of the string.",
                        replacementToken: nil,
                        expectedToken: nil
                    ))
                }
                continue
            }

            // Parse opcode (stopping at whitespace, comma, OR '(' for macro calls like print_int($t0))
            let rawOpcode = String(stmt.prefix(while: { !$0.isWhitespace && $0 != "," && $0 != "(" }))
            let rawOpLower = rawOpcode.lowercased()

            // Check for executable instruction accidentally placed inside .data / .kdata
            if inDataSection {
                if !rawOpcode.isEmpty && (knownOpcodes.contains(rawOpLower) || coreEverydayOpcodes.contains(rawOpLower)) {
                    diagnostics.append(MipsLiveDiagnostic(
                        line: lineNum, column: opCol, length: utf16Length(of: rawOpcode),
                        severity: .error, code: "MIPS025",
                        message: "Instruction '\(rawOpcode)' appears inside .data section — did you forget '.text'?",
                        suggestion: "Add a '.text' directive before your executable instructions.",
                        replacementToken: nil,
                        expectedToken: nil
                    ))
                }
                continue
            }

            hasTextInstructions = true

            // Skip user-defined macro invocations
            if symbols.macroNames.contains(rawOpLower) {
                lastKnownV0 = nil
                v0WrittenDynamically = false
                continue
            }

            // Expand .eqv aliases on statement for semantic inspection while keeping raw operands for column/label checks
            let expandedStmt = expandEqv(in: stmt, using: symbols.eqvMap)
            let opcode = String(expandedStmt.prefix(while: { !$0.isWhitespace && $0 != "," && $0 != "(" }))
            let opLower = opcode.lowercased()

            if symbols.macroNames.contains(opLower) {
                lastKnownV0 = nil
                v0WrittenDynamically = false
                continue
            }

            let rawOperandPortion = String(stmt.dropFirst(rawOpcode.count)).trimmingCharacters(in: .whitespaces)
            let rawOperands = splitOperands(rawOperandPortion)
            let expandedOperandPortion = String(expandedStmt.dropFirst(opcode.count)).trimmingCharacters(in: .whitespaces)
            let operands = splitOperands(expandedOperandPortion)

            // 1. Unknown opcode check (skip user macros and unresolved external includes/assembleAll)
            if !knownOpcodes.isEmpty && !knownOpcodes.contains(opLower) && !symbols.macroNames.contains(opLower) {
                if !suppressExternalSymbolErrors {
                    let guess = nearestMatch(opLower, in: knownOpcodes)
                    diagnostics.append(MipsLiveDiagnostic(
                        line: lineNum, column: opCol, length: utf16Length(of: rawOpcode),
                        severity: .error, code: "MIPS001",
                        message: "Unknown MIPS instruction '\(rawOpcode)'.",
                        suggestion: guess.map { "Did you mean '\($0)'?" } ?? (extendedEnabled ? nil : "Extended (pseudo) instructions are disabled in Settings."),
                        replacementToken: guess,
                        expectedToken: guess != nil ? rawOpcode : nil
                    ))
                }
                continue
            }

            // 2. Check invalid / wrong-case registers in operands (check raw operands for exact source positions)
            let stmtRangeInRaw = stmtStartIdx..<(rawLine.index(stmtStartIdx, offsetBy: stmt.count, limitedBy: rawLine.endIndex) ?? rawLine.endIndex)
            for op in rawOperands {
                // If operand is a .eqv alias, validate its expanded form only if it contains registers;
                // otherwise validate the raw operand directly so column offsets match rawLine.
                if let expandedAlias = symbols.eqvMap[op] {
                    checkRegisterToken(expandedAlias, line: lineNum, rawLine: rawLine, searchRange: stmtRangeInRaw, isFromEqv: true, into: &diagnostics)
                } else {
                    checkRegisterToken(op, line: lineNum, rawLine: rawLine, searchRange: stmtRangeInRaw, isFromEqv: false, into: &diagnostics)
                }
            }

            // 3. Writing to $zero warning (MIPS010)
            if writeDestFirstOps.contains(opLower), let first = operands.first?.lowercased(),
               (first == "$zero" || first == "$0") {
                diagnostics.append(MipsLiveDiagnostic(
                    line: lineNum, column: opCol, length: utf16Length(of: stmt),
                    severity: .warning, code: "MIPS010",
                    message: "Writing to \(first) has no effect — $zero is hardwired to 0.",
                    suggestion: "Use a temporary register like $t0 as the destination instead.",
                    replacementToken: nil,
                    expectedToken: nil
                ))
            }

            // 3b. Writing to $at when extended assembler is enabled (MIPS027)
            if extendedEnabled && writeDestFirstOps.contains(opLower),
               let first = operands.first?.lowercased(),
               (first == "$at" || first == "$1") {
                diagnostics.append(MipsLiveDiagnostic(
                    line: lineNum, column: opCol, length: utf16Length(of: stmt),
                    severity: .warning, code: "MIPS027",
                    message: "Writing to \(operands[0]) while pseudo-instructions are enabled — the assembler uses $at internally and may overwrite it.",
                    suggestion: "Use a temporary register like $t0–$t9 instead of $at.",
                    replacementToken: nil,
                    expectedToken: nil
                ))
            }

            // 4. add/and/or with immediate instead of addi/andi/ori (suppress noisy sub in extended mode!)
            if threeRegALUOps.contains(opLower), operands.count == 3, isNumericLiteral(operands[2]) {
                if !(opLower == "sub" && extendedEnabled) {
                    let immMap: [String: String] = [
                        "add": "addi", "addu": "addiu", "and": "andi", "or": "ori",
                        "xor": "xori", "slt": "slti", "sltu": "sltiu"
                    ]
                    let quickFixOp = immMap[opLower]
                    let immVariant = quickFixOp ?? "addi (with negative immediate)"
                    diagnostics.append(MipsLiveDiagnostic(
                        line: lineNum, column: opCol, length: utf16Length(of: rawOpcode),
                        severity: extendedEnabled ? .hint : .error, code: "MIPS011",
                        message: "'\(opLower)' takes 3 registers, but '\(operands[2])' is an immediate constant.",
                        suggestion: "Consider using '\(immVariant)' for immediate arithmetic.",
                        replacementToken: quickFixOp,
                        expectedToken: quickFixOp != nil ? rawOpcode : nil
                    ))
                }
            }

            // 5. addi/addiu/ori/andi/slti/sltiu with register as 3rd operand (MIPS012)
            if immALUOps.contains(opLower), operands.count == 3, operands[2].hasPrefix("$") {
                let regMap: [String: String] = [
                    "addi": "add", "addiu": "addu", "andi": "and", "ori": "or",
                    "xori": "xor", "slti": "slt", "sltiu": "sltu"
                ]
                let regVariant = regMap[opLower] ?? String(opLower.dropLast())
                diagnostics.append(MipsLiveDiagnostic(
                    line: lineNum, column: opCol, length: utf16Length(of: rawOpcode),
                    severity: .error, code: "MIPS012",
                    message: "'\(opLower)' expects an immediate integer as its 3rd operand, got register '\(operands[2])'.",
                    suggestion: "Did you mean '\(regVariant)'?",
                    replacementToken: regVariant,
                    expectedToken: rawOpcode
                ))
            }

            // 5b. Shift amount range check (0...31) on sll/srl/sra (MIPS026)
            if shiftImmOps.contains(opLower), operands.count == 3,
               let shamt = parseNumericValue(operands[2]),
               (shamt < 0 || shamt > 31) {
                diagnostics.append(MipsLiveDiagnostic(
                    line: lineNum, column: opCol, length: utf16Length(of: stmt),
                    severity: .error, code: "MIPS026",
                    message: "Shift amount \(shamt) in '\(opLower)' is out of range (must be 0–31).",
                    suggestion: "Use a shift amount between 0 and 31.",
                    replacementToken: nil,
                    expectedToken: nil
                ))
            }

            // 6. la with integer constant (suppress 0x-prefixed hex addresses) or li with label (ONLY real labels, NEVER .eqv!)
            if opLower == "la", operands.count == 2 {
                let targetExpanded = operands[1]
                let targetRaw = rawOperands.count >= 2 ? rawOperands[1] : targetExpanded
                if isNumericLiteral(targetExpanded) {
                    let lowerTarget = targetExpanded.lowercased()
                    if !lowerTarget.hasPrefix("0x") && !lowerTarget.hasPrefix("-0x") {
                        diagnostics.append(MipsLiveDiagnostic(
                            line: lineNum, column: opCol, length: utf16Length(of: rawOpcode),
                            severity: .warning, code: "MIPS013",
                            message: "'la' loads an address, but '\(targetRaw)' looks like a constant number.",
                            suggestion: "Did you mean 'li \(rawOperands.first ?? operands[0]), \(targetRaw)'?",
                            replacementToken: "li",
                            expectedToken: rawOpcode
                        ))
                    }
                } else if !suppressExternalSymbolErrors,
                          symbols.eqvMap[targetRaw] == nil,
                          isValidIdentifier(targetRaw),
                          !symbols.definedSymbols.contains(targetRaw) {
                    let guess = nearestMatch(targetRaw, in: symbols.definedSymbols)
                    let targetCol = findOperandColumn(targetRaw, in: rawLine, searchRange: stmtRangeInRaw) ?? opCol
                    diagnostics.append(MipsLiveDiagnostic(
                        line: lineNum, column: targetCol, length: utf16Length(of: targetRaw),
                        severity: .error, code: "MIPS018",
                        message: "Label '\(targetRaw)' in 'la' is not defined in this file.",
                        suggestion: guess.map { "Did you mean '\($0)'?" } ?? "Define '\(targetRaw):' in .data/.text or declare it '.globl'.",
                        replacementToken: guess,
                        expectedToken: guess != nil ? targetRaw : nil
                    ))
                }
            }

            if opLower == "li", rawOperands.count >= 2 {
                let rawArg = rawOperands[1]
                // Check ONLY against actual labels (never .eqv constants!)
                if symbols.eqvMap[rawArg] == nil && allKnownLabels.contains(rawArg) {
                    diagnostics.append(MipsLiveDiagnostic(
                        line: lineNum, column: opCol, length: utf16Length(of: rawOpcode),
                        severity: .error, code: "MIPS014",
                        message: "'li' loads an integer constant, but '\(rawArg)' is a label.",
                        suggestion: "Did you mean 'la \(rawOperands[0]), \(rawArg)' to load the label's address?",
                        replacementToken: "la",
                        expectedToken: rawOpcode
                    ))
                }
            }

            // 7. Word memory alignment & syntax check (MIPS015 / MIPS016)
            if wordMemOps.contains(opLower), operands.count == 2 {
                let addrExpr = operands[1]
                if addrExpr.hasPrefix("$") {
                    diagnostics.append(MipsLiveDiagnostic(
                        line: lineNum, column: opCol, length: utf16Length(of: stmt),
                        severity: .error, code: "MIPS015",
                        message: "'\(opLower)' requires parenthesized base address like '0(\(addrExpr))'.",
                        suggestion: "Change '\(addrExpr)' to '0(\(addrExpr))'.",
                        replacementToken: nil,
                        expectedToken: nil
                    ))
                } else if let openParen = addrExpr.firstIndex(of: "(") {
                    let offsetStr = String(addrExpr[..<openParen]).trimmingCharacters(in: .whitespaces)
                    if !offsetStr.isEmpty, let off = parseNumericValue(offsetStr), off % 4 != 0 {
                        diagnostics.append(MipsLiveDiagnostic(
                            line: lineNum, column: opCol, length: utf16Length(of: stmt),
                            severity: .warning, code: "MIPS016",
                            message: "Offset \(off) in '\(opLower)' is not 4-byte word aligned — may cause AddressErrorException.",
                            suggestion: "Use a multiple of 4 (e.g. \(off - (off % 4))) or use lb/sb for byte access.",
                            replacementToken: nil,
                            expectedToken: nil
                        ))
                    }
                }
            }

            // 8. Double-precision FP even register check (MIPS017 — split by dest/src/all)
            checkDoublePrecisionFPRegisters(
                opLower: opLower,
                operands: operands,
                line: lineNum,
                opCol: opCol,
                stmtUTF16Len: utf16Length(of: stmt),
                into: &diagnostics
            )

            // 9. Undefined branch/jump target label check (MIPS018)
            if branchLabelLastOps.contains(opLower),
               !suppressExternalSymbolErrors,
               let target = operands.last,
               !target.isEmpty, !target.hasPrefix("$"), !isNumericLiteral(target),
               !symbols.definedSymbols.contains(target) {
                let rawTarget = rawOperands.last ?? target
                let guess = nearestMatch(target, in: symbols.definedSymbols)
                let targetCol = findOperandColumn(rawTarget, in: rawLine, searchRange: stmtRangeInRaw) ?? opCol
                diagnostics.append(MipsLiveDiagnostic(
                    line: lineNum, column: targetCol, length: utf16Length(of: rawTarget),
                    severity: .error, code: "MIPS018",
                    message: "Target label '\(target)' is not defined in this file.",
                    suggestion: guess.map { "Did you mean '\($0)'?" } ?? "Define '\(target):' or declare it '.globl' if in another file.",
                    replacementToken: guess,
                    expectedToken: guess != nil ? rawTarget : nil
                ))
            }

            // 10. Track $ra saving & calls (MIPS023)
            if callLinkOps.contains(opLower) {
                hasJal = true
                lastKnownV0 = nil
                v0WrittenDynamically = false
            }
            if (opLower == "sw" || opLower == "sd"), operands.count >= 2,
               isRaRegister(operands[0]) {
                savedRa = true
            } else if operands.count >= 2,
                      calleeSavedRegs.contains(operands[0].lowercased()) {
                // Saving $ra into a callee-saved register ($s0-$s7 / $fp) via move/or/addu/add/ori
                if opLower == "move", isRaRegister(operands[1]) {
                    savedRa = true
                } else if (opLower == "or" || opLower == "addu" || opLower == "add"), operands.count == 3,
                          ((isRaRegister(operands[1]) && isZeroRegister(operands[2])) ||
                           (isZeroRegister(operands[1]) && isRaRegister(operands[2]))) {
                    savedRa = true
                } else if (opLower == "ori" || opLower == "addi" || opLower == "addiu"), operands.count == 3,
                          isRaRegister(operands[1]),
                          parseNumericValue(operands[2]) == 0 {
                    savedRa = true
                }
            }

            // 10b. Track per-function $sp adjustments (MIPS024)
            if let dest = operands.first?.lowercased(), (dest == "$sp" || dest == "$29") {
                if (opLower == "addi" || opLower == "addiu" || opLower == "add"),
                   operands.count == 3,
                   isSpRegister(operands[1]),
                   let delta = parseNumericValue(operands[2]) {
                    spDeltaNet += delta
                    lastSpAdjustLine = lineNum
                } else if (opLower == "sub" || opLower == "subu" || opLower == "subi"),
                          operands.count == 3,
                          isSpRegister(operands[1]),
                          let delta = parseNumericValue(operands[2]) {
                    spDeltaNet -= delta
                    lastSpAdjustLine = lineNum
                } else if writeDestFirstOps.contains(opLower) {
                    // Dynamic restore like `move $sp, $fp` or `lw $sp, 0($fp)` or variable register sub
                    hasDynamicSpRestore = true
                }
            }

            // 11. Track syscall $v0 / $a0 hygiene (MIPS020 / MIPS021 / MIPS022)
            if let dest = operands.first?.lowercased(), (dest == "$v0" || dest == "$2") {
                if opLower == "li", operands.count == 2, let code = parseNumericValue(operands[1]) {
                    lastKnownV0 = code
                    v0WrittenDynamically = false
                } else if (opLower == "addi" || opLower == "addiu" || opLower == "ori" || opLower == "add" || opLower == "addu"),
                          operands.count == 3,
                          isZeroRegister(operands[1]),
                          let code = parseNumericValue(operands[2]) {
                    lastKnownV0 = code
                    v0WrittenDynamically = false
                } else if (opLower == "add" || opLower == "addu" || opLower == "or"),
                          operands.count == 3,
                          isZeroRegister(operands[2]),
                          let code = parseNumericValue(operands[1]) {
                    lastKnownV0 = code
                    v0WrittenDynamically = false
                } else if writeDestFirstOps.contains(opLower) {
                    lastKnownV0 = nil
                    v0WrittenDynamically = true
                }
            }

            if let dest = operands.first?.lowercased(), (dest == "$a0" || dest == "$4"), writeDestFirstOps.contains(opLower) {
                hasSetA0Recently = true
            }

            if opLower == "syscall" {
                let inMainOrTopLevel = (currentFunctionName == nil || currentFunctionName == "main")
                if let v0 = lastKnownV0 {
                    if v0 == 10 || v0 == 17 {
                        hasExitSyscall = true
                        hasJal = false
                        savedRa = false
                        functionHasEnded = true
                    }
                    if !validSyscallNumbers.contains(v0) {
                        diagnostics.append(MipsLiveDiagnostic(
                            line: lineNum, column: opCol, length: utf16Length(of: rawOpcode),
                            severity: .warning, code: "MIPS020",
                            message: "Syscall invoked with $v0 = \(v0), which is not a standard MARS syscall number.",
                            suggestion: "Common syscalls: 1=print_int, 4=print_string, 5=read_int, 10=exit, 60=clear_screen.",
                            replacementToken: nil,
                            expectedToken: nil
                        ))
                    } else if (v0 == 1 || v0 == 4 || v0 == 11) && !hasSetA0Recently && inMainOrTopLevel {
                        diagnostics.append(MipsLiveDiagnostic(
                            line: lineNum, column: opCol, length: utf16Length(of: rawOpcode),
                            severity: .warning, code: "MIPS021",
                            message: "Syscall \(v0) expects an argument in $a0, which wasn't loaded before this call.",
                            suggestion: v0 == 4 ? "Load the string address with 'la $a0, label' before syscall." : "Load a value into $a0 before syscall.",
                            replacementToken: nil,
                            expectedToken: nil
                        ))
                    }
                    if valueReturningSyscalls.contains(v0) {
                        lastKnownV0 = nil
                        v0WrittenDynamically = false
                    }
                } else if !v0WrittenDynamically {
                    diagnostics.append(MipsLiveDiagnostic(
                        line: lineNum, column: opCol, length: utf16Length(of: rawOpcode),
                        severity: .hint, code: "MIPS022",
                        message: "Syscall invoked without a preceding 'li $v0, <service>' in view.",
                        suggestion: "Ensure $v0 holds the desired MARS syscall service code (e.g. 1, 4, 5, 10).",
                        replacementToken: nil,
                        expectedToken: nil
                    ))
                }
            }

            if opLower == "jr" {
                lastKnownV0 = nil
                v0WrittenDynamically = false
                if let targetReg = operands.first, isRaRegister(targetReg) {
                    jrRaCountInFunc += 1
                    if hasJal && !savedRa {
                        diagnostics.append(MipsLiveDiagnostic(
                            line: lineNum, column: opCol, length: utf16Length(of: stmt),
                            severity: .warning, code: "MIPS023",
                            message: "Returning via 'jr $ra' after 'jal' without saving $ra — may cause an infinite loop.",
                            suggestion: "Save $ra with 'sw $ra, 0($sp)' before calling 'jal' and restore it before 'jr $ra'.",
                            replacementToken: nil,
                            expectedToken: nil
                        ))
                    }
                    hasJal = false
                    savedRa = false
                    functionHasEnded = true
                }
            }
        }

        // Flush final function $sp balance check
        flushFunctionSpCheck()

        if hasTextInstructions && !hasExitSyscall && symbols.labelFirstLine["main"] != nil {
            let lastNonEmpty = max(1, lines.lastIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }).map { $0 + 1 } ?? 1)
            let raw = lines[max(0, min(lines.count - 1, lastNonEmpty - 1))]
            let firstNonWs = raw.firstIndex(where: { !$0.isWhitespace }) ?? raw.startIndex
            let col = utf16Column(in: raw, of: firstNonWs)
            let firstTok = String(raw[firstNonWs...].prefix(while: { !$0.isWhitespace && $0 != "#" }))
            diagnostics.append(MipsLiveDiagnostic(
                line: lastNonEmpty, column: col, length: max(4, utf16Length(of: firstTok)),
                severity: .hint, code: "MIPS028",
                message: "No explicit exit syscall (li $v0, 10; syscall) detected.",
                suggestion: "Add 'li $v0, 10' and 'syscall' at the end of main for clean termination.",
                replacementToken: nil,
                expectedToken: nil
            ))
        }

        return diagnostics
    }

    // MARK: - Context-Aware Completions ("Easiest First" Ranking + Exact-Match Suppression)

    public static func completions(
        beforeCaretOnLine: String,
        mode: MipsSuggestionMode,
        prefixLength: Int,
        instructions: [InstructionDoc],
        directives: [DirectiveDoc],
        source: String
    ) -> [MipsCompletionItem] {
        // Don't suggest inside comments (quote-aware so "#" in strings doesn't block)
        let stripped = stripComment(beforeCaretOnLine)
        if stripped.count < beforeCaretOnLine.count { return [] }
        // Don't suggest inside an unclosed string or char literal
        if hasUnclosedString(beforeCaretOnLine) { return [] }

        // Strip leading label if present (outside quotes)
        let activePortion: String
        if let colon = findUnquotedColon(in: beforeCaretOnLine) {
            activePortion = String(beforeCaretOnLine[beforeCaretOnLine.index(after: colon)...])
        } else {
            activePortion = beforeCaretOnLine
        }

        let trimmed = activePortion.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return [] }

        // Extract the current word token right before caret
        let token = String(activePortion.reversed().prefix(while: { c in
            c.isLetter || c.isNumber || c == "." || c == "$" || c == "_"
        }).reversed())
        guard !token.isEmpty else { return [] }

        let isFirstToken = (trimmed == token)
        let low = token.lowercased()

        // 1. Directive completion (both Original MARS and Smart IDE)
        if token.hasPrefix(".") && isFirstToken {
            let matching = directives
                .filter { $0.name.lowercased().hasPrefix(low) }
                .sorted { a, b in
                    let ra = directiveRank(a.name.lowercased())
                    let rb = directiveRank(b.name.lowercased())
                    if ra != rb { return ra < rb }
                    if a.name.count != b.name.count { return a.name.count < b.name.count }
                    return a.name.lowercased() < b.name.lowercased()
                }
            let items = matching.prefix(8).map { dir in
                let nameLow = dir.name.lowercased()
                return MipsCompletionItem(
                    kind: .directive,
                    title: dir.name,
                    insertText: dir.name,
                    detail: dir.description,
                    badge: "dir",
                    expectsOperandSpace: !standaloneDirectives.contains(nameLow)
                )
            }
            if items.count == 1 && items[0].insertText.lowercased() == low {
                return []
            }
            return Array(items)
        }

        // 2. First token on line -> Instruction completion ("Easiest First" ranking!)
        if isFirstToken {
            guard low.count >= max(1, prefixLength) else { return [] }

            let prefixMatches = instructions.filter { $0.name.lowercased().hasPrefix(low) }
            let fuzzyMatches: [InstructionDoc]
            if mode == .smart && prefixMatches.count < 5 {
                fuzzyMatches = instructions.filter {
                    let n = $0.name.lowercased()
                    return !n.hasPrefix(low) && n.contains(low)
                }
            } else {
                fuzzyMatches = []
            }

            // In Smart IDE mode, deduplicate by mnemonic (preferring basic over pseudo) so
            // everyday instructions don't crowd the list with duplicate variants.
            var candidates: [(doc: InstructionDoc, isPrefix: Bool)] =
                prefixMatches.map { ($0, true) } + fuzzyMatches.map { ($0, false) }

            if mode == .smart {
                var bestByName: [String: (doc: InstructionDoc, isPrefix: Bool)] = [:]
                for entry in candidates {
                    let key = entry.doc.name.lowercased()
                    if let existing = bestByName[key] {
                        let preferNew = (!existing.isPrefix && entry.isPrefix)
                            || (existing.isPrefix == entry.isPrefix && !existing.doc.isBasic && entry.doc.isBasic)
                            || (existing.isPrefix == entry.isPrefix && existing.doc.isBasic == entry.doc.isBasic && entry.doc.example.count < existing.doc.example.count)
                        if preferNew {
                            bestByName[key] = entry
                        }
                    } else {
                        bestByName[key] = entry
                    }
                }
                candidates = Array(bestByName.values)
            }

            candidates.sort { a, b in
                if a.isPrefix != b.isPrefix { return a.isPrefix && !b.isPrefix }
                let ta = instructionTier(a.doc)
                let tb = instructionTier(b.doc)
                if ta != tb { return ta < tb }
                let na = a.doc.name.lowercased()
                let nb = b.doc.name.lowercased()
                if na.count != nb.count { return na.count < nb.count }
                if na != nb { return na < nb }
                return a.doc.example < b.doc.example
            }

            let items = candidates.prefix(8).map { entry -> MipsCompletionItem in
                let inst = entry.doc
                let nameLow = inst.name.lowercased()
                return MipsCompletionItem(
                    kind: inst.isBasic ? .basicInstruction : .pseudoInstruction,
                    title: inst.example,
                    insertText: mode == .original ? inst.example : inst.name,
                    detail: inst.description,
                    badge: inst.isBasic ? "basic" : "pseudo",
                    expectsOperandSpace: mode == .smart && !standaloneInstructions.contains(nameLow)
                )
            }

            if items.count == 1 {
                let singleName = candidates[0].doc.name.lowercased()
                if singleName == low {
                    return []
                }
            }
            return Array(items)
        }

        // Original MARS mode only suggests opcodes & directives!
        guard mode == .smart else { return [] }

        // 3. Smart IDE: Register completion when typing '$' (everyday regs ranked first!)
        if token.hasPrefix("$") {
            let matching = registerDocs
                .filter { $0.0.lowercased().hasPrefix(low) }
                .sorted { a, b in
                    let ra = registerRank(a.0.lowercased())
                    let rb = registerRank(b.0.lowercased())
                    if ra != rb { return ra < rb }
                    if a.0.count != b.0.count { return a.0.count < b.0.count }
                    return a.0 < b.0
                }
            let items = matching.prefix(8).map {
                MipsCompletionItem(
                    kind: .register,
                    title: $0.0,
                    insertText: $0.0,
                    detail: $0.1,
                    badge: "reg",
                    expectsOperandSpace: false
                )
            }
            if items.count == 1 && items[0].insertText.lowercased() == low {
                return []
            }
            return Array(items)
        }

        // 4. Smart IDE: Label completion for branch/jump/la/lw/sw operands
        let firstWord = String(trimmed.prefix(while: { !$0.isWhitespace })).lowercased()
        if branchLabelLastOps.contains(firstWord) || firstWord == "la" || firstWord == "lw" || firstWord == "sw" {
            var seenNames: Set<String> = []
            let labels = extractLabels(from: source).filter { seenNames.insert($0.name).inserted }
            let items = labels
                .filter { $0.name.lowercased().hasPrefix(low) }
                .sorted { a, b in
                    if a.name.count != b.name.count { return a.name.count < b.name.count }
                    return a.name.lowercased() < b.name.lowercased()
                }
                .prefix(8)
                .map {
                    MipsCompletionItem(
                        kind: .label,
                        title: $0.name,
                        insertText: $0.name,
                        detail: "\($0.isData ? ".data" : ".text") label (line \($0.line))",
                        badge: $0.isData ? "data" : "label",
                        expectsOperandSpace: false
                    )
                }
            if items.count == 1 && items[0].insertText.lowercased() == low {
                return []
            }
            return Array(items)
        }

        return []
    }

    // MARK: - Completion Ranking Helpers

    private static func instructionTier(_ doc: InstructionDoc) -> Int {
        let name = doc.name.lowercased()
        if coreEverydayOpcodes.contains(name) { return 0 }
        if doc.isBasic { return 1 }
        return 2
    }

    private static func registerRank(_ name: String) -> Int {
        if everydayRegisters.contains(name) { return 0 }
        if name.hasPrefix("$f") { return 2 }
        return 1
    }

    private static func directiveRank(_ name: String) -> Int {
        if let idx = commonDirectivesOrder.firstIndex(of: name) {
            return idx
        }
        return commonDirectivesOrder.count + 1
    }

    // MARK: - Semantic Check Helpers

    private static func isZeroRegister(_ op: String) -> Bool {
        let l = op.lowercased()
        return l == "$zero" || l == "$0"
    }

    private static func isRaRegister(_ op: String) -> Bool {
        let l = op.lowercased()
        return l == "$ra" || l == "$31"
    }

    private static func isSpRegister(_ op: String) -> Bool {
        let l = op.lowercased()
        return l == "$sp" || l == "$29"
    }

    private static func checkDoublePrecisionFPRegisters(
        opLower: String,
        operands: [String],
        line: Int,
        opCol: Int,
        stmtUTF16Len: Int,
        into diagnostics: inout [MipsLiveDiagnostic]
    ) {
        let candidatesToCheck: [String]
        if allEvenDoubleOps.contains(opLower) {
            candidatesToCheck = operands
        } else if destEvenDoubleOps.contains(opLower) {
            // mtc1.d $rt, $fd has FP destination at operand index 1; others at index 0
            if opLower == "mtc1.d" {
                candidatesToCheck = operands.count >= 2 ? [operands[1]] : []
            } else {
                candidatesToCheck = operands.first.map { [$0] } ?? []
            }
        } else if srcEvenDoubleOps.contains(opLower) {
            // s.d $fs, addr / sdc1 $fs, addr have FP source at operand index 0; cvt.s.d/cvt.w.d/floor.w.d/mfc1.d at index 1
            if opLower == "s.d" || opLower == "sdc1" {
                candidatesToCheck = operands.first.map { [$0] } ?? []
            } else {
                candidatesToCheck = operands.count >= 2 ? [operands[1]] : []
            }
        } else {
            return
        }

        for op in candidatesToCheck where op.lowercased().hasPrefix("$f") {
            if let regNum = Int(op.dropFirst(2)), regNum % 2 != 0 {
                diagnostics.append(MipsLiveDiagnostic(
                    line: line, column: opCol, length: stmtUTF16Len,
                    severity: .error, code: "MIPS017",
                    message: "Double-precision instruction '\(opLower)' requires an even FP register, got '\(op)'.",
                    suggestion: "Use an even-numbered register like $f\(max(0, regNum - 1)).",
                    replacementToken: nil,
                    expectedToken: nil
                ))
            }
        }
    }

    private static func checkRegisterToken(
        _ operand: String,
        line: Int,
        rawLine: String,
        searchRange: Range<String.Index>,
        isFromEqv: Bool,
        into diagnostics: inout [MipsLiveDiagnostic]
    ) {
        // Ignore single-quoted character literals and double-quoted strings (e.g., '$', "$t")
        let trimmed = operand.trimmingCharacters(in: .whitespaces)
        if (trimmed.hasPrefix("'") && trimmed.hasSuffix("'")) || (trimmed.hasPrefix("\"") && trimmed.hasSuffix("\"")) {
            return
        }

        let ns = operand as NSString
        for m in registerTokenRegex.matches(in: operand, range: NSRange(location: 0, length: ns.length)) {
            let tok = ns.substring(with: m.range)
            let tokLower = tok.lowercased()

            let col: Int = {
                if !isFromEqv, let r = rawLine.range(of: tok, range: searchRange) {
                    return utf16Column(in: rawLine, of: r.lowerBound)
                }
                return utf16Column(in: rawLine, of: searchRange.lowerBound)
            }()
            let tokLen = utf16Length(of: tok)

            // MARS 4.5 explicitly rejects $s8 (register 30 is $fp)
            if tokLower == "$s8" {
                diagnostics.append(MipsLiveDiagnostic(
                    line: line, column: col, length: tokLen,
                    severity: .error, code: "MIPS005",
                    message: "MARS 4.5 does not recognize '\(tok)' — register 30 is named '$fp'.",
                    suggestion: "Replace '\(tok)' with '$fp'.",
                    replacementToken: isFromEqv ? nil : "$fp",
                    expectedToken: isFromEqv ? nil : tok
                ))
                continue
            }

            // Exact case-sensitive match passes
            if validRegisters.contains(tok) {
                continue
            }

            // Case-mismatch error (e.g. $T0, $SP, $F0 — rejected by MARS 4.5!)
            if validRegisters.contains(tokLower) {
                diagnostics.append(MipsLiveDiagnostic(
                    line: line, column: col, length: tokLen,
                    severity: .error, code: "MIPS005",
                    message: "Register names in MARS are case-sensitive: '\(tok)' must be lowercase.",
                    suggestion: "Replace '\(tok)' with '\(tokLower)'.",
                    replacementToken: isFromEqv ? nil : tokLower,
                    expectedToken: isFromEqv ? nil : tok
                ))
                continue
            }

            // Truly invalid register name
            let guess = nearestMatch(tokLower, in: validRegisters)
            diagnostics.append(MipsLiveDiagnostic(
                line: line, column: col, length: tokLen,
                severity: .error, code: "MIPS005",
                message: "Invalid MIPS register '\(tok)'.",
                suggestion: guess.map { "Did you mean '\($0)'?" } ?? "Valid registers: $t0–$t9, $s0–$s7, $a0–$a3, $v0–$v1, $sp, $ra, $zero, $f0–$f31.",
                replacementToken: isFromEqv ? nil : guess,
                expectedToken: (isFromEqv || guess == nil) ? nil : tok
            ))
        }
    }

    private static func findOperandColumn(_ token: String, in rawLine: String, searchRange: Range<String.Index>) -> Int? {
        if let r = rawLine.range(of: token, options: .backwards, range: searchRange) {
            return utf16Column(in: rawLine, of: r.lowerBound)
        }
        return nil
    }

    // MARK: - Quote-Aware Lexing, .eqv Expansion & Directive Parsing

    private static func stripComment(_ line: String) -> String {
        var inDouble = false
        var inSingle = false
        var escaped = false
        for idx in line.indices {
            let c = line[idx]
            if escaped {
                escaped = false
                continue
            }
            if c == "\\" && (inDouble || inSingle) {
                escaped = true
                continue
            }
            if c == "\"" && !inSingle {
                inDouble.toggle()
                continue
            }
            if c == "'" && !inDouble {
                inSingle.toggle()
                continue
            }
            if c == "#" && !inDouble && !inSingle {
                return String(line[..<idx])
            }
        }
        return line
    }

    private static func stripStrings(_ line: String) -> String {
        var out = ""
        out.reserveCapacity(line.count)
        var inDouble = false
        var inSingle = false
        var escaped = false
        for c in line {
            if escaped {
                escaped = false
                out.append(" ")
                continue
            }
            if c == "\\" && (inDouble || inSingle) {
                escaped = true
                out.append(" ")
                continue
            }
            if c == "\"" && !inSingle {
                inDouble.toggle()
                out.append(" ")
                continue
            }
            if c == "'" && !inDouble {
                inSingle.toggle()
                out.append(" ")
                continue
            }
            out.append((inDouble || inSingle) ? " " : c)
        }
        return out
    }

    private static func stripCommentAndStrings(_ line: String) -> String {
        stripStrings(stripComment(line))
    }

    private static func hasUnclosedString(_ line: String) -> Bool {
        var inDouble = false
        var inSingle = false
        var escaped = false
        for c in line {
            if escaped {
                escaped = false
                continue
            }
            if c == "\\" && (inDouble || inSingle) {
                escaped = true
                continue
            }
            if c == "\"" && !inSingle {
                inDouble.toggle()
            } else if c == "'" && !inDouble {
                inSingle.toggle()
            }
        }
        return inDouble || inSingle
    }

    private static func findUnquotedColon(in text: String) -> String.Index? {
        var inDouble = false
        var inSingle = false
        var escaped = false
        for idx in text.indices {
            let c = text[idx]
            if escaped { escaped = false; continue }
            if c == "\\" && (inDouble || inSingle) { escaped = true; continue }
            if c == "\"" && !inSingle { inDouble.toggle(); continue }
            if c == "'" && !inDouble { inSingle.toggle(); continue }
            if c == ":" && !inDouble && !inSingle { return idx }
        }
        return nil
    }

    private static func parseEqvDirective(_ trimmed: String) -> (name: String, value: String)? {
        // Drop ".eqv" prefix (case-insensitive)
        guard trimmed.lowercased().hasPrefix(".eqv") else { return nil }
        var rest = trimmed.dropFirst(4).drop(while: { $0.isWhitespace })
        guard !rest.isEmpty else { return nil }
        let name = String(rest.prefix(while: { !$0.isWhitespace && $0 != "," }))
        guard !name.isEmpty else { return nil }
        rest = rest.dropFirst(name.count).drop(while: { $0.isWhitespace })
        if rest.first == "," {
            rest = rest.dropFirst().drop(while: { $0.isWhitespace })
        }
        let value = String(rest).trimmingCharacters(in: .whitespaces)
        return (name, value)
    }

    private static func parseIncludePath(_ trimmed: String) -> String? {
        guard let firstQuote = trimmed.firstIndex(of: "\"") else { return nil }
        let afterFirst = trimmed.index(after: firstQuote)
        guard let secondQuote = trimmed[afterFirst...].firstIndex(of: "\"") else { return nil }
        let path = String(trimmed[afterFirst..<secondQuote]).trimmingCharacters(in: .whitespaces)
        return path.isEmpty ? nil : path
    }

    private static func expandEqv(in stmt: String, using eqvMap: [String: String]) -> String {
        guard !eqvMap.isEmpty else { return stmt }
        var current = stmt
        // Bounded expansion (max 3 passes) to prevent self-referential loops
        for _ in 0..<3 {
            var changed = false
            var out = ""
            out.reserveCapacity(current.count)
            var idx = current.startIndex
            var inDouble = false
            var inSingle = false
            var escaped = false

            while idx < current.endIndex {
                let c = current[idx]
                if escaped {
                    out.append(c)
                    escaped = false
                    idx = current.index(after: idx)
                    continue
                }
                if c == "\\" && (inDouble || inSingle) {
                    out.append(c)
                    escaped = true
                    idx = current.index(after: idx)
                    continue
                }
                if c == "\"" && !inSingle {
                    inDouble.toggle()
                    out.append(c)
                    idx = current.index(after: idx)
                    continue
                }
                if c == "'" && !inDouble {
                    inSingle.toggle()
                    out.append(c)
                    idx = current.index(after: idx)
                    continue
                }
                if !inDouble && !inSingle && (c.isLetter || c == "_") {
                    var end = idx
                    while end < current.endIndex {
                        let ch = current[end]
                        if ch.isLetter || ch.isNumber || ch == "_" || ch == "." || ch == "$" {
                            end = current.index(after: end)
                        } else {
                            break
                        }
                    }
                    let word = String(current[idx..<end])
                    let prevChar = idx > current.startIndex ? current[current.index(before: idx)] : nil
                    if prevChar != "$", let replacement = eqvMap[word], replacement != word {
                        out.append(replacement)
                        changed = true
                    } else {
                        out.append(word)
                    }
                    idx = end
                    continue
                }
                out.append(c)
                idx = current.index(after: idx)
            }

            current = out
            if !changed { break }
        }
        return current
    }

    /// Quote- and parenthesis-aware MIPS operand splitter supporting commas AND whitespace separators,
    /// character literals like `'#'`/`','`/`'"'`, strings, `offset($reg)`, and `label + 4`.
    private static func splitOperands(_ s: String) -> [String] {
        guard !s.isEmpty else { return [] }
        var rawTokens: [String] = []
        var current = ""
        var inDouble = false
        var inSingle = false
        var escaped = false
        var parenDepth = 0

        for c in s {
            if escaped {
                current.append(c)
                escaped = false
                continue
            }
            if c == "\\" && (inDouble || inSingle) {
                current.append(c)
                escaped = true
                continue
            }
            if c == "\"" && !inSingle {
                inDouble.toggle()
                current.append(c)
                continue
            }
            if c == "'" && !inDouble {
                inSingle.toggle()
                current.append(c)
                continue
            }
            if !inDouble && !inSingle {
                if c == "(" {
                    parenDepth += 1
                    current.append(c)
                    continue
                }
                if c == ")" {
                    parenDepth = max(0, parenDepth - 1)
                    current.append(c)
                    continue
                }
                if parenDepth == 0 && (c == "," || c == " " || c == "\t") {
                    if !current.isEmpty {
                        rawTokens.append(current)
                        current.removeAll(keepingCapacity: true)
                    }
                    continue
                }
            }
            current.append(c)
        }
        if !current.isEmpty {
            rawTokens.append(current)
        }

        // Merge spacing in expressions like `label + 4`, `label - 4`, or `4 ($sp)`
        var merged: [String] = []
        var i = 0
        while i < rawTokens.count {
            let tok = rawTokens[i]
            if (tok == "+" || tok == "-"), !merged.isEmpty, i + 1 < rawTokens.count {
                merged[merged.count - 1] += tok + rawTokens[i + 1]
                i += 2
                continue
            }
            if tok.hasPrefix("("), !merged.isEmpty, !merged[merged.count - 1].hasPrefix("$") {
                merged[merged.count - 1] += tok
                i += 1
                continue
            }
            merged.append(tok)
            i += 1
        }
        return merged
    }

    private static func parseNumericValue(_ s: String) -> Int? {
        if case .success(let val) = MarsFormat.parseInt32Strict(s) {
            return Int(val)
        }
        return MarsFormat.parseIntLiteral(s)
    }

    private static func isNumericLiteral(_ s: String) -> Bool {
        if s.hasPrefix("'") && s.hasSuffix("'") && s.count >= 3 { return true }
        return parseNumericValue(s) != nil
    }

    /// Deterministic nearest-match helper (sorted candidates, preferring prefix match then alphabetical).
    private static func nearestMatch(_ target: String, in candidates: Set<String>) -> String? {
        let sorted = candidates.sorted()
        var best: String? = nil
        var bestDist = 3 // max edit distance 2
        var bestPrefix = false
        for c in sorted {
            let d = levenshtein(target, c)
            let isPrefix = !target.isEmpty && (c.hasPrefix(target) || target.hasPrefix(c))
            if d < bestDist || (d == bestDist && isPrefix && !bestPrefix) {
                bestDist = d
                bestPrefix = isPrefix
                best = c
            }
        }
        return best
    }

    private static func levenshtein(_ a: String, _ b: String) -> Int {
        let aChars = Array(a)
        let bChars = Array(b)
        if aChars.isEmpty { return bChars.count }
        if bChars.isEmpty { return aChars.count }
        if abs(aChars.count - bChars.count) > 2 { return 3 }
        var prev = Array(0...bChars.count)
        var curr = Array(repeating: 0, count: bChars.count + 1)
        for i in 1...aChars.count {
            curr[0] = i
            for j in 1...bChars.count {
                let cost = aChars[i - 1] == bChars[j - 1] ? 0 : 1
                curr[j] = min(prev[j] + 1, curr[j - 1] + 1, prev[j - 1] + cost)
            }
            swap(&prev, &curr)
        }
        return prev[bChars.count]
    }
}
