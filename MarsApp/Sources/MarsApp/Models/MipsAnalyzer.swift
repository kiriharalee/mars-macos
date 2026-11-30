import Foundation
import SwiftUI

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
    public let id = UUID()
    public let line: Int          // 1-based
    public let column: Int        // 1-based
    public let length: Int        // character length on that line
    public let severity: MipsDiagnosticSeverity
    public let code: String       // e.g. "MIPS001"
    public let message: String
    public let suggestion: String?
    public let replacementToken: String? // Optional 1-click quick-fix replacement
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
        ("$v0", "Function return value / Syscall service number"),
        ("$v1", "Function return value 2"),
        ("$a0", "Argument 1 (syscall string/int input)"),
        ("$a1", "Argument 2 (syscall buffer/status)"),
        ("$a2", "Argument 3 (syscall length)"),
        ("$a3", "Argument 4"),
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
        ("$sp", "Stack pointer"),
        ("$ra", "Return address (set by jal)"),
        ("$fp", "Frame pointer"),
        ("$gp", "Global pointer"),
        ("$zero", "Constant 0 (hardwired, read-only)"),
        ("$f0", "FP return value / single or double pair ($f0-$f1)"),
        ("$f12", "FP argument 1 (print_float / print_double)"),
        ("$f2", "FP temporary ($f2-$f3)"),
        ("$f4", "FP temporary ($f4-$f5)")
    ]

    private static let knownDirectives: Set<String> = [
        ".data", ".text", ".word", ".ascii", ".asciiz", ".byte", ".align", ".half",
        ".space", ".double", ".float", ".extern", ".kdata", ".ktext", ".globl",
        ".set", ".eqv", ".macro", ".end_macro", ".include"
    ]

    private static let writeDestFirstOps: Set<String> = [
        "add", "addu", "addi", "addiu", "sub", "subu", "and", "andi", "or", "ori",
        "xor", "xori", "nor", "slt", "sltu", "slti", "sltiu", "sll", "srl", "sra",
        "sllv", "srlv", "srav", "mul", "mulo", "mulou", "rem", "remu", "abs", "neg",
        "negu", "not", "li", "la", "lui", "move", "lw", "lh", "lhu", "lb", "lbu",
        "mfhi", "mflo", "seq", "sge", "sgeu", "sgt", "sgtu", "sle", "sleu", "sne"
    ]

    private static let threeRegALUOps: Set<String> = ["add", "addu", "sub", "subu", "and", "or", "xor", "nor", "slt", "sltu"]
    private static let immALUOps: Set<String> = ["addi", "addiu", "andi", "ori", "xori", "slti", "sltiu"]
    private static let wordMemOps: Set<String> = ["lw", "sw", "lwc1", "swc1", "ll", "sc"]
    private static let doubleFPOps: Set<String> = ["l.d", "s.d", "ldc1", "sdc1", "add.d", "sub.d", "mul.d", "div.d", "mov.d", "neg.d", "abs.d", "sqrt.d", "c.eq.d", "c.lt.d", "c.le.d", "cvt.s.d", "cvt.w.d"]
    private static let branchLabelLastOps: Set<String> = ["beq", "bne", "blt", "ble", "bgt", "bge", "bltu", "bleu", "bgtu", "bgeu", "bgez", "bgtz", "blez", "bltz", "beqz", "bnez", "bgezal", "bltzal", "b", "j", "jal", "bc1t", "bc1f"]
    private static let validSyscallNumbers: Set<Int> = Set(Array(1...17) + [30, 31, 32, 33, 34, 35, 36, 40, 41, 42, 43, 44] + Array(50...59))

    public static func extractLabels(from source: String) -> [(name: String, line: Int, isData: Bool)] {
        var result: [(String, Int, Bool)] = []
        var inData = false
        let lines = source.components(separatedBy: "\n")
        for (idx, rawLine) in lines.enumerated() {
            let clean = stripCommentAndStrings(rawLine).trimmingCharacters(in: .whitespaces)
            if clean.hasPrefix(".data") || clean.hasPrefix(".kdata") { inData = true }
            else if clean.hasPrefix(".text") || clean.hasPrefix(".ktext") { inData = false }
            if let colon = clean.firstIndex(of: ":") {
                let candidate = String(clean[..<colon]).trimmingCharacters(in: .whitespaces)
                if !candidate.isEmpty && candidate.range(of: #"^[A-Za-z_][A-Za-z0-9_.$]*$"#, options: .regularExpression) != nil {
                    result.append((candidate, idx + 1, inData))
                }
            }
        }
        return result
    }

    public static func analyze(
        source: String,
        knownOpcodes: Set<String>,
        extendedEnabled: Bool
    ) -> [MipsLiveDiagnostic] {
        var diagnostics: [MipsLiveDiagnostic] = []
        let lines = source.components(separatedBy: "\n")

        // Pass 1: Collect labels, macros, .eqv symbols, .globl symbols
        var labelFirstLine: [String: Int] = [:]
        var definedSymbols: Set<String> = []
        var inMacro = false
        var macroNames: Set<String> = []

        for (idx, rawLine) in lines.enumerated() {
            let lineNum = idx + 1
            let noComment = stripComment(rawLine)
            let trimmed = noComment.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }

            let lower = trimmed.lowercased()
            if lower.hasPrefix(".macro") {
                inMacro = true
                let parts = trimmed.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "(" })
                if parts.count >= 2 { macroNames.insert(String(parts[1]).lowercased()) }
                continue
            }
            if lower.hasPrefix(".end_macro") {
                inMacro = false
                continue
            }
            if lower.hasPrefix(".eqv") {
                let parts = trimmed.split(whereSeparator: { $0 == " " || $0 == "\t" })
                if parts.count >= 2 { definedSymbols.insert(String(parts[1])) }
                continue
            }
            if lower.hasPrefix(".globl") || lower.hasPrefix(".extern") {
                let parts = trimmed.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "," })
                for p in parts.dropFirst() { definedSymbols.insert(String(p)) }
                continue
            }
            if inMacro { continue }

            let noStrings = stripStrings(noComment)
            if let colon = noStrings.firstIndex(of: ":") {
                let before = String(noStrings[..<colon]).trimmingCharacters(in: .whitespaces)
                if !before.isEmpty && before.range(of: #"^[A-Za-z_][A-Za-z0-9_.$]*$"#, options: .regularExpression) != nil {
                    if let prevLine = labelFirstLine[before] {
                        let col = (rawLine.range(of: before)?.lowerBound).map { rawLine.distance(from: rawLine.startIndex, to: $0) + 1 } ?? 1
                        diagnostics.append(MipsLiveDiagnostic(
                            line: lineNum, column: col, length: before.count,
                            severity: .error, code: "MIPS002",
                            message: "Duplicate label '\(before)' (already defined on line \(prevLine)).",
                            suggestion: "Rename one of the labels so each label is unique.",
                            replacementToken: nil
                        ))
                    } else {
                        labelFirstLine[before] = lineNum
                        definedSymbols.insert(before)
                    }
                }
            }
        }

        // Pass 2: Line-by-line semantic & bug inspection
        var inDataSection = false
        var insideMacro = false
        var lastKnownV0: Int? = nil
        var hasSetA0Recently = false
        var hasExitSyscall = false
        var hasTextInstructions = false
        var hasJal = false
        var savedRaOnStack = false
        var spDeltaNet = 0
        var lastSpAdjustLine: Int? = nil

        for (idx, rawLine) in lines.enumerated() {
            let lineNum = idx + 1
            let noComment = stripComment(rawLine)
            let trimmed = noComment.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }

            // Strip leading label if any
            var stmt = trimmed
            var stmtOffsetInRaw = rawLine.distance(from: rawLine.startIndex, to: rawLine.firstIndex(where: { !$0.isWhitespace }) ?? rawLine.startIndex)
            let noStringsForLabel = stripStrings(stmt)
            if let colon = noStringsForLabel.firstIndex(of: ":") {
                let candidate = String(noStringsForLabel[..<colon]).trimmingCharacters(in: .whitespaces)
                if !candidate.isEmpty && candidate.range(of: #"^[A-Za-z_][A-Za-z0-9_.$]*$"#, options: .regularExpression) != nil {
                    // New top-level function label resets per-function jal/$ra hygiene
                    if !inDataSection && stmtOffsetInRaw == 0 {
                        hasJal = false
                        savedRaOnStack = false
                    }
                    let afterColon = stmt.index(after: colon)
                    let remainder = String(stmt[afterColon...])
                    let leadSpaces = remainder.prefix(while: { $0.isWhitespace }).count
                    stmtOffsetInRaw += stmt.distance(from: stmt.startIndex, to: afterColon) + leadSpaces
                    stmt = remainder.trimmingCharacters(in: .whitespaces)
                }
            }
            if stmt.isEmpty { continue }

            let lowerStmt = stmt.lowercased()
            if lowerStmt.hasPrefix(".macro") { insideMacro = true; continue }
            if lowerStmt.hasPrefix(".end_macro") { insideMacro = false; continue }
            if insideMacro { continue }

            // Check directives
            if stmt.hasPrefix(".") {
                let dirToken = String(stmt.prefix(while: { !$0.isWhitespace }))
                let dirLower = dirToken.lowercased()
                if dirLower == ".data" || dirLower == ".kdata" { inDataSection = true }
                else if dirLower == ".text" || dirLower == ".ktext" { inDataSection = false }
                else if !knownDirectives.contains(dirLower) {
                    let guess = nearestMatch(dirLower, in: knownDirectives)
                    diagnostics.append(MipsLiveDiagnostic(
                        line: lineNum, column: stmtOffsetInRaw + 1, length: dirToken.count,
                        severity: .error, code: "MIPS003",
                        message: "Unknown assembler directive '\(dirToken)'.",
                        suggestion: guess.map { "Did you mean '\($0)'?" },
                        replacementToken: guess
                    ))
                }
                // Check unclosed quotes in .ascii/.asciiz
                if (dirLower == ".ascii" || dirLower == ".asciiz") && hasUnclosedString(stmt) {
                    diagnostics.append(MipsLiveDiagnostic(
                        line: lineNum, column: stmtOffsetInRaw + 1, length: stmt.count,
                        severity: .error, code: "MIPS004",
                        message: "Unterminated string literal in \(dirToken).",
                        suggestion: "Add a closing '\"' quote at the end of the string.",
                        replacementToken: nil
                    ))
                }
                continue
            }

            if inDataSection { continue }
            hasTextInstructions = true

            // Parse opcode and operands
            let opcode = String(stmt.prefix(while: { !$0.isWhitespace && $0 != "," }))
            let opLower = opcode.lowercased()
            let opCol = stmtOffsetInRaw + 1
            let operandPortion = String(stmt.dropFirst(opcode.count)).trimmingCharacters(in: .whitespaces)
            let operands = splitOperands(operandPortion)

            // 1. Unknown opcode check (skip user macros)
            if !knownOpcodes.isEmpty && !knownOpcodes.contains(opLower) && !macroNames.contains(opLower) {
                let guess = nearestMatch(opLower, in: knownOpcodes)
                diagnostics.append(MipsLiveDiagnostic(
                    line: lineNum, column: opCol, length: opcode.count,
                    severity: .error, code: "MIPS001",
                    message: "Unknown MIPS instruction '\(opcode)'.",
                    suggestion: guess.map { "Did you mean '\($0)'?" } ?? (extendedEnabled ? nil : "Extended (pseudo) instructions are disabled in Settings."),
                    replacementToken: guess
                ))
                continue
            }

            // 2. Check invalid registers in operands
            for op in operands {
                checkRegisterToken(op, line: lineNum, rawLine: rawLine, into: &diagnostics)
            }

            // 3. Writing to $zero warning
            if writeDestFirstOps.contains(opLower), let first = operands.first?.lowercased(),
               (first == "$zero" || first == "$0") {
                diagnostics.append(MipsLiveDiagnostic(
                    line: lineNum, column: opCol, length: stmt.count,
                    severity: .warning, code: "MIPS010",
                    message: "Writing to \(first) has no effect — $zero is hardwired to 0.",
                    suggestion: "Use a temporary register like $t0 as the destination instead.",
                    replacementToken: nil
                ))
            }

            // 4. add/sub/and/or with immediate instead of addi/addiu/andi/ori
            if threeRegALUOps.contains(opLower), operands.count == 3, isNumericLiteral(operands[2]) {
                let immMap: [String: String] = [
                    "add": "addi", "addu": "addiu", "and": "andi", "or": "ori",
                    "xor": "xori", "slt": "slti", "sltu": "sltiu"
                ]
                let quickFixOp = immMap[opLower]
                let immVariant = quickFixOp ?? "addi (with negative immediate)"
                diagnostics.append(MipsLiveDiagnostic(
                    line: lineNum, column: opCol, length: opcode.count,
                    severity: extendedEnabled ? .hint : .error, code: "MIPS011",
                    message: "'\(opLower)' takes 3 registers, but '\(operands[2])' is an immediate constant.",
                    suggestion: "Consider using '\(immVariant)' for immediate arithmetic.",
                    replacementToken: quickFixOp
                ))
            }

            // 5. addi/addiu/ori/andi/slti/sltiu with register as 3rd operand!
            if immALUOps.contains(opLower), operands.count == 3, operands[2].hasPrefix("$") {
                let regMap: [String: String] = [
                    "addi": "add", "addiu": "addu", "andi": "and", "ori": "or",
                    "xori": "xor", "slti": "slt", "sltiu": "sltu"
                ]
                let regVariant = regMap[opLower] ?? String(opLower.dropLast())
                diagnostics.append(MipsLiveDiagnostic(
                    line: lineNum, column: opCol, length: opcode.count,
                    severity: .error, code: "MIPS012",
                    message: "'\(opLower)' expects an immediate integer as its 3rd operand, got register '\(operands[2])'.",
                    suggestion: "Did you mean '\(regVariant)'?",
                    replacementToken: regVariant
                ))
            }

            // 6. la with integer constant or li with label
            if opLower == "la", operands.count == 2, isNumericLiteral(operands[1]) {
                diagnostics.append(MipsLiveDiagnostic(
                    line: lineNum, column: opCol, length: opcode.count,
                    severity: .warning, code: "MIPS013",
                    message: "'la' loads an address, but '\(operands[1])' looks like a constant number.",
                    suggestion: "Did you mean 'li \(operands[0]), \(operands[1])'?",
                    replacementToken: "li"
                ))
            }
            if opLower == "li", operands.count == 2, definedSymbols.contains(operands[1]) {
                diagnostics.append(MipsLiveDiagnostic(
                    line: lineNum, column: opCol, length: opcode.count,
                    severity: .error, code: "MIPS014",
                    message: "'li' loads an integer constant, but '\(operands[1])' is a label.",
                    suggestion: "Did you mean 'la \(operands[0]), \(operands[1])' to load the label's address?",
                    replacementToken: "la"
                ))
            }

            // 7. Word memory alignment & syntax check
            if wordMemOps.contains(opLower), operands.count == 2 {
                let addrExpr = operands[1]
                if addrExpr.hasPrefix("$") {
                    diagnostics.append(MipsLiveDiagnostic(
                        line: lineNum, column: opCol, length: stmt.count,
                        severity: .error, code: "MIPS015",
                        message: "'\(opLower)' requires parenthesized base address like '0(\(addrExpr))'.",
                        suggestion: "Change '\(addrExpr)' to '0(\(addrExpr))'.",
                        replacementToken: nil
                    ))
                } else if let openParen = addrExpr.firstIndex(of: "(") {
                    let offsetStr = String(addrExpr[..<openParen]).trimmingCharacters(in: .whitespaces)
                    if let off = MarsFormat.parseIntLiteral(offsetStr), off % 4 != 0 {
                        diagnostics.append(MipsLiveDiagnostic(
                            line: lineNum, column: opCol, length: stmt.count,
                            severity: .warning, code: "MIPS016",
                            message: "Offset \(off) in '\(opLower)' is not 4-byte word aligned — may cause AddressErrorException.",
                            suggestion: "Use a multiple of 4 (e.g. \(off - (off % 4))) or use lb/sb for byte access.",
                            replacementToken: nil
                        ))
                    }
                }
            }

            // 8. Double precision FP odd register check
            if doubleFPOps.contains(opLower) {
                for op in operands where op.lowercased().hasPrefix("$f") {
                    if let regNum = Int(op.dropFirst(2)), regNum % 2 != 0 {
                        diagnostics.append(MipsLiveDiagnostic(
                            line: lineNum, column: opCol, length: stmt.count,
                            severity: .error, code: "MIPS017",
                            message: "Double-precision instruction '\(opLower)' requires an even FP register, got '\(op)'.",
                            suggestion: "Use an even-numbered register like $f\(max(0, regNum - 1)).",
                            replacementToken: nil
                        ))
                    }
                }
            }

            // 9. Undefined branch/jump target label check (underline exact label + 1-click Quick Fix!)
            if branchLabelLastOps.contains(opLower), let target = operands.last,
               !target.isEmpty, !target.hasPrefix("$"), !isNumericLiteral(target),
               !definedSymbols.contains(target) {
                let guess = nearestMatch(target, in: definedSymbols)
                let targetCol: Int = {
                    if let r = rawLine.range(of: target, options: .backwards, range: rawLine.startIndex..<(rawLine.firstIndex(of: "#") ?? rawLine.endIndex)) {
                        return rawLine.distance(from: rawLine.startIndex, to: r.lowerBound) + 1
                    }
                    return opCol
                }()
                diagnostics.append(MipsLiveDiagnostic(
                    line: lineNum, column: targetCol, length: target.count,
                    severity: .error, code: "MIPS018",
                    message: "Target label '\(target)' is not defined in this file.",
                    suggestion: guess.map { "Did you mean '\($0)'?" } ?? "Define '\(target):' or declare it '.globl' if in another file.",
                    replacementToken: guess
                ))
            }

            // 10. Track $sp & $ra stack hygiene
            if opLower == "jal" { hasJal = true }
            if opLower == "sw", operands.count >= 2, operands[0].lowercased() == "$ra", operands[1].lowercased().contains("$sp") {
                savedRaOnStack = true
            }
            if (opLower == "addi" || opLower == "addiu"), operands.count == 3,
               operands[0].lowercased() == "$sp", operands[1].lowercased() == "$sp",
               let delta = MarsFormat.parseIntLiteral(operands[2]) {
                spDeltaNet += delta
                lastSpAdjustLine = lineNum
            }

            // 11. Track syscall $v0 / $a0 hygiene
            if opLower == "li", operands.count == 2, operands[0].lowercased() == "$v0", let code = MarsFormat.parseIntLiteral(operands[1]) {
                lastKnownV0 = code
            } else if opLower == "addi" || opLower == "addiu", operands.count == 3,
                      operands[0].lowercased() == "$v0",
                      (operands[1].lowercased() == "$zero" || operands[1].lowercased() == "$0"),
                      let code = MarsFormat.parseIntLiteral(operands[2]) {
                lastKnownV0 = code
            }
            if operands.first?.lowercased() == "$a0" && writeDestFirstOps.contains(opLower) {
                hasSetA0Recently = true
            }

            if opLower == "syscall" {
                if let v0 = lastKnownV0 {
                    if v0 == 10 || v0 == 17 { hasExitSyscall = true }
                    if !validSyscallNumbers.contains(v0) {
                        diagnostics.append(MipsLiveDiagnostic(
                            line: lineNum, column: opCol, length: opcode.count,
                            severity: .warning, code: "MIPS020",
                            message: "Syscall invoked with $v0 = \(v0), which is not a standard MARS syscall number.",
                            suggestion: "Common syscalls: 1=print_int, 4=print_string, 5=read_int, 10=exit.",
                            replacementToken: nil
                        ))
                    } else if (v0 == 1 || v0 == 4 || v0 == 11) && !hasSetA0Recently {
                        diagnostics.append(MipsLiveDiagnostic(
                            line: lineNum, column: opCol, length: opcode.count,
                            severity: .warning, code: "MIPS021",
                            message: "Syscall \(v0) expects an argument in $a0, which wasn't loaded before this call.",
                            suggestion: v0 == 4 ? "Load the string address with 'la $a0, label' before syscall." : "Load a value into $a0 before syscall.",
                            replacementToken: nil
                        ))
                    }
                } else {
                    diagnostics.append(MipsLiveDiagnostic(
                        line: lineNum, column: opCol, length: opcode.count,
                        severity: .hint, code: "MIPS022",
                        message: "Syscall invoked without a preceding 'li $v0, <service>' in view.",
                        suggestion: "Ensure $v0 holds the desired MARS syscall service code (e.g. 1, 4, 5, 10).",
                        replacementToken: nil
                    ))
                }
            }

            if opLower == "jr", operands.first?.lowercased() == "$ra", hasJal && !savedRaOnStack {
                diagnostics.append(MipsLiveDiagnostic(
                    line: lineNum, column: opCol, length: stmt.count,
                    severity: .warning, code: "MIPS023",
                    message: "Returning via 'jr $ra' after 'jal' without saving $ra to stack — may cause an infinite loop.",
                    suggestion: "Save $ra with 'sw $ra, 0($sp)' before calling 'jal' and restore it before 'jr $ra'.",
                    replacementToken: nil
                ))
            }
        }

        if let spLine = lastSpAdjustLine, spDeltaNet != 0 {
            let raw = lines[max(0, min(lines.count - 1, spLine - 1))]
            let leadWs = raw.prefix(while: { $0.isWhitespace }).count
            let tokenLen = max(4, raw.dropFirst(leadWs).prefix(while: { !$0.isWhitespace }).count)
            diagnostics.append(MipsLiveDiagnostic(
                line: spLine, column: leadWs + 1, length: tokenLen,
                severity: .warning, code: "MIPS024",
                message: "Unbalanced stack pointer ($sp) adjustments across file (net change: \(spDeltaNet > 0 ? "+\(spDeltaNet)" : "\(spDeltaNet)") bytes).",
                suggestion: "Ensure every stack allocation ('addi $sp, $sp, -N') has a matching deallocation ('addi $sp, $sp, N').",
                replacementToken: nil
            ))
        }

        if hasTextInstructions && !hasExitSyscall && labelFirstLine["main"] != nil {
            let lastNonEmpty = max(1, lines.lastIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }).map { $0 + 1 } ?? 1)
            let raw = lines[max(0, min(lines.count - 1, lastNonEmpty - 1))]
            let leadWs = raw.prefix(while: { $0.isWhitespace }).count
            let tokenLen = max(4, raw.dropFirst(leadWs).prefix(while: { !$0.isWhitespace && $0 != "#" }).count)
            diagnostics.append(MipsLiveDiagnostic(
                line: lastNonEmpty, column: leadWs + 1, length: tokenLen,
                severity: .hint, code: "MIPS025",
                message: "No explicit exit syscall (li $v0, 10; syscall) detected.",
                suggestion: "Add 'li $v0, 10' and 'syscall' at the end of main for clean termination.",
                replacementToken: nil
            ))
        }

        return diagnostics
    }

    // MARK: - Context-Aware Completions (Original MARS vs Smart IDE)

    public static func completions(
        beforeCaretOnLine: String,
        mode: MipsSuggestionMode,
        prefixLength: Int,
        instructions: [InstructionDoc],
        directives: [DirectiveDoc],
        source: String
    ) -> [MipsCompletionItem] {
        // Don't suggest inside comments
        if beforeCaretOnLine.contains("#") { return [] }

        // Strip leading label if present
        let activePortion: String
        if let colon = beforeCaretOnLine.lastIndex(of: ":") {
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

        // 1. Directive completion (both Original MARS and Smart IDE!)
        if token.hasPrefix(".") && isFirstToken {
            let low = token.lowercased()
            return directives
                .filter { $0.name.lowercased().hasPrefix(low) }
                .prefix(8)
                .map {
                    MipsCompletionItem(
                        kind: .directive,
                        title: $0.name,
                        insertText: $0.name,
                        detail: $0.description,
                        badge: "dir"
                    )
                }
        }

        // 2. First token on line -> Instruction completion
        if isFirstToken {
            let low = token.lowercased()
            guard low.count >= max(1, prefixLength) else { return [] }
            let exact = instructions.filter { $0.name.lowercased().hasPrefix(low) }
            let pool: [InstructionDoc]
            if mode == .smart && exact.count < 5 {
                let fuzzy = instructions.filter { !$0.name.lowercased().hasPrefix(low) && $0.name.lowercased().contains(low) }
                pool = Array((exact + fuzzy).prefix(8))
            } else {
                pool = Array(exact.prefix(8))
            }
            return pool.map { inst in
                MipsCompletionItem(
                    kind: inst.isBasic ? .basicInstruction : .pseudoInstruction,
                    title: inst.example,
                    insertText: mode == .original ? inst.example : inst.name,
                    detail: inst.description,
                    badge: inst.isBasic ? "basic" : "pseudo"
                )
            }
        }

        // Original MARS mode only suggests opcodes & directives!
        guard mode == .smart else { return [] }

        // 3. Smart IDE: Register completion when typing '$'
        if token.hasPrefix("$") {
            let low = token.lowercased()
            return registerDocs
                .filter { $0.0.lowercased().hasPrefix(low) }
                .prefix(8)
                .map {
                    MipsCompletionItem(
                        kind: .register,
                        title: $0.0,
                        insertText: $0.0,
                        detail: $0.1,
                        badge: "reg"
                    )
                }
        }

        // 4. Smart IDE: Label completion for branch/jump/la operands
        let firstWord = String(trimmed.prefix(while: { !$0.isWhitespace })).lowercased()
        if branchLabelLastOps.contains(firstWord) || firstWord == "la" || firstWord == "lw" || firstWord == "sw" {
            let low = token.lowercased()
            let labels = extractLabels(from: source)
            return labels
                .filter { $0.name.lowercased().hasPrefix(low) && $0.name.lowercased() != low }
                .prefix(8)
                .map {
                    MipsCompletionItem(
                        kind: .label,
                        title: $0.name,
                        insertText: $0.name,
                        detail: "\($0.isData ? ".data" : ".text") label (line \($0.line))",
                        badge: $0.isData ? "data" : "label"
                    )
                }
        }

        return []
    }

    // MARK: - Helpers

    private static func checkRegisterToken(_ operand: String, line: Int, rawLine: String, into diagnostics: inout [MipsLiveDiagnostic]) {
        // Extract $... tokens including inside offset($reg)
        let ns = operand as NSString
        let regex = try! NSRegularExpression(pattern: #"\$[A-Za-z0-9_]+"#, options: [])
        for m in regex.matches(in: operand, range: NSRange(location: 0, length: ns.length)) {
            let tok = ns.substring(with: m.range)
            if !validRegisters.contains(tok.lowercased()) {
                let guess = nearestMatch(tok.lowercased(), in: validRegisters)
                let col = (rawLine.range(of: tok)?.lowerBound).map { rawLine.distance(from: rawLine.startIndex, to: $0) + 1 } ?? 1
                diagnostics.append(MipsLiveDiagnostic(
                    line: line, column: col, length: tok.count,
                    severity: .error, code: "MIPS005",
                    message: "Invalid MIPS register '\(tok)'.",
                    suggestion: guess.map { "Did you mean '\($0)'?" } ?? "Valid registers: $t0–$t9, $s0–$s7, $a0–$a3, $v0–$v1, $sp, $ra, $zero, $f0–$f31.",
                    replacementToken: guess
                ))
            }
        }
    }

    private static func stripComment(_ line: String) -> String {
        var inQuotes = false
        var escaped = false
        for idx in line.indices {
            let c = line[idx]
            if escaped { escaped = false; continue }
            if c == "\\" && inQuotes { escaped = true; continue }
            if c == "\"" { inQuotes.toggle(); continue }
            if c == "#" && !inQuotes { return String(line[..<idx]) }
        }
        return line
    }

    private static func stripStrings(_ line: String) -> String {
        var out = ""
        var inQuotes = false
        var escaped = false
        for c in line {
            if escaped { escaped = false; out.append(" "); continue }
            if c == "\\" && inQuotes { escaped = true; out.append(" "); continue }
            if c == "\"" { inQuotes.toggle(); out.append(" "); continue }
            out.append(inQuotes ? " " : c)
        }
        return out
    }

    private static func stripCommentAndStrings(_ line: String) -> String {
        stripStrings(stripComment(line))
    }

    private static func hasUnclosedString(_ line: String) -> Bool {
        var inQuotes = false
        var escaped = false
        for c in line {
            if escaped { escaped = false; continue }
            if c == "\\" && inQuotes { escaped = true; continue }
            if c == "\"" { inQuotes.toggle() }
        }
        return inQuotes
    }

    private static func splitOperands(_ s: String) -> [String] {
        guard !s.isEmpty else { return [] }
        return s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private static func isNumericLiteral(_ s: String) -> Bool {
        if s.hasPrefix("'") && s.hasSuffix("'") { return true }
        return MarsFormat.parseIntLiteral(s) != nil
    }

    private static func nearestMatch(_ target: String, in candidates: Set<String>) -> String? {
        var best: String? = nil
        var bestDist = 3 // max edit distance 2
        for c in candidates {
            let d = levenshtein(target, c)
            if d < bestDist {
                bestDist = d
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
