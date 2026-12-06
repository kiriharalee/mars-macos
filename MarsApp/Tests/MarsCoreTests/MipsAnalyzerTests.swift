import Foundation
import Testing
@testable import MarsCore

@Suite("MipsStaticAnalyzer Diagnostics & Completions")
struct MipsAnalyzerTests {

    private static let sampleOpcodes: Set<String> = [
        "add", "addi", "addiu", "addu", "sub", "subu", "subi", "mul", "div", "rem",
        "and", "andi", "or", "ori", "xor", "xori", "nor",
        "sll", "srl", "sra", "slt", "slti", "sltu", "sltiu",
        "li", "la", "lui", "move", "lw", "sw", "lb", "sb", "lh", "sh", "sd",
        "beq", "bne", "blt", "ble", "bgt", "bge", "beqz", "bnez", "bgtz", "blez", "bgez", "bltz",
        "b", "j", "jal", "jalr", "jr", "bgezal", "bltzal", "nop", "syscall",
        "add.d", "sub.d", "mul.d", "div.d", "l.d", "s.d", "ldc1", "sdc1",
        "cvt.s.d", "cvt.d.s", "cvt.w.d", "cvt.d.w",
        "floor.w.d", "ceil.w.d", "round.w.d", "trunc.w.d",
        "mtc1.d", "mfc1.d", "add.s", "abs.s"
    ]

    private static let sampleInstructions: [InstructionDoc] = [
        InstructionDoc(name: "abs.s", example: "abs.s $f0,$f2", description: "FP absolute value single", isBasic: true),
        InstructionDoc(name: "add.d", example: "add.d $f0,$f2,$f4", description: "FP add double", isBasic: true),
        InstructionDoc(name: "add.s", example: "add.s $f0,$f2,$f4", description: "FP add single", isBasic: true),
        InstructionDoc(name: "add", example: "add $t1,$t2,$t3", description: "Addition with overflow", isBasic: true),
        InstructionDoc(name: "add", example: "add $t1,$t2,100", description: "Addition immediate pseudo", isBasic: false),
        InstructionDoc(name: "addi", example: "addi $t1,$t2,-100", description: "Addition immediate with overflow", isBasic: true),
        InstructionDoc(name: "addiu", example: "addiu $t1,$t2,-100", description: "Addition immediate unsigned", isBasic: true),
        InstructionDoc(name: "addu", example: "addu $t1,$t2,$t3", description: "Addition unsigned", isBasic: true),
        InstructionDoc(name: "syscall", example: "syscall", description: "Issue a system call", isBasic: true),
        InstructionDoc(name: "nop", example: "nop", description: "No operation", isBasic: true),
        InstructionDoc(name: "li", example: "li $t1,100", description: "Load immediate", isBasic: false),
        InstructionDoc(name: "la", example: "la $t1,label", description: "Load address", isBasic: false)
    ]

    private static let sampleDirectives: [DirectiveDoc] = [
        DirectiveDoc(name: ".extern", description: "Declare external symbol"),
        DirectiveDoc(name: ".double", description: "Store double-precision values"),
        DirectiveDoc(name: ".data", description: "Begin data segment"),
        DirectiveDoc(name: ".text", description: "Begin text segment"),
        DirectiveDoc(name: ".word", description: "Store 32-bit words"),
        DirectiveDoc(name: ".asciiz", description: "Store null-terminated string")
    ]

    // MARK: - 1. CRLF Normalization

    @Test("CRLF and CR line endings analyze cleanly with accurate line numbers")
    func crlfFiles() {
        let code = ".data\r\nmsg: .asciiz \"hi\"\r\n.text\r\n.globl main\r\nmain:\r\n    li $v0, 4\r\n    la $a0, msg\r\n    syscall\r\n    li $v0, 10\r\n    syscall\r\n"
        let diags = MipsStaticAnalyzer.analyze(source: code, knownOpcodes: Self.sampleOpcodes, extendedEnabled: true)
        #expect(diags.isEmpty)

        let buggyCRLF = ".text\r\nmain:\r\n    addi $t0, $t1, $t2\r\n    li $v0, 10\r\n    syscall\r\n"
        let buggyDiags = MipsStaticAnalyzer.analyze(source: buggyCRLF, knownOpcodes: Self.sampleOpcodes, extendedEnabled: true)
        let m12 = buggyDiags.first(where: { $0.code == "MIPS012" })
        #expect(m12 != nil)
        #expect(m12?.line == 3)
    }

    // MARK: - 2. .eqv Constants & Alias Expansion

    @Test(".eqv constants with and without comma never trigger MIPS014 on li")
    func eqvConstantsWithLi() {
        let code = """
        .eqv FOO, 10
        .eqv PRINT_INT 1
        .text
        main:
            li $t0, FOO
            li $a0, FOO
            li $v0, PRINT_INT
            syscall
            li $v0, FOO
            syscall
        """
        let diags = MipsStaticAnalyzer.analyze(source: code, knownOpcodes: Self.sampleOpcodes, extendedEnabled: true)
        #expect(diags.filter { $0.code == "MIPS014" }.isEmpty)
        #expect(diags.filter { $0.code == "MIPS020" || $0.code == "MIPS022" }.isEmpty)
        #expect(diags.filter { $0.code == "MIPS028" }.isEmpty) // FOO expanded to 10 -> exit detected!
    }

    // MARK: - 3. Macro Calls with Parentheses

    @Test("Macro calls with attached parentheses like print_int($t0) never emit MIPS001")
    func macroCallWithParens() {
        let code = """
        .macro print_int(%x)
            li $v0, 1
            move $a0, %x
            syscall
        .end_macro

        .text
        main:
            li $t0, 42
            print_int($t0)
            li $v0, 10
            syscall
        """
        let diags = MipsStaticAnalyzer.analyze(source: code, knownOpcodes: Self.sampleOpcodes, extendedEnabled: true)
        #expect(diags.filter { $0.code == "MIPS001" }.isEmpty)
    }

    // MARK: - 4. .include Resolution & assembleAll

    @Test(".include resolves macros, labels, and .eqv relative to sourceDirectoryURL and handles cycles safely")
    func includeResolutionAndCycleSafety() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("mars_inc_test_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let helperURL = tmpDir.appendingPathComponent("helpers.asm")
        let cycleURL = tmpDir.appendingPathComponent("cycle.asm")

        try """
        .include "cycle.asm"
        .eqv MAGIC_EXIT, 10
        .macro done_now()
            li $v0, MAGIC_EXIT
            syscall
        .end_macro
        helper_fn:
            jr $ra
        """.write(to: helperURL, atomically: true, encoding: .utf8)

        try """
        .include "helpers.asm"
        """.write(to: cycleURL, atomically: true, encoding: .utf8)

        let mainCode = """
        .include "helpers.asm"
        .text
        main:
            jal helper_fn
            done_now()
            li $v0, MAGIC_EXIT
            syscall
        """
        let diags = MipsStaticAnalyzer.analyze(
            source: mainCode,
            knownOpcodes: Self.sampleOpcodes,
            extendedEnabled: true,
            sourceDirectoryURL: tmpDir,
            assembleAll: false
        )
        #expect(diags.filter { $0.code == "MIPS001" || $0.code == "MIPS018" }.isEmpty)
    }

    @Test("Unresolved .include and assembleAll suppress false MIPS001 and MIPS018")
    func unresolvedIncludeAndAssembleAllSuppression() {
        let withMissingInclude = """
        .include "missing_macros.asm"
        .text
        main:
            my_external_macro($t0)
            jal external_func
            li $v0, 10
            syscall
        """
        let diags1 = MipsStaticAnalyzer.analyze(source: withMissingInclude, knownOpcodes: Self.sampleOpcodes, extendedEnabled: true)
        #expect(diags1.filter { $0.code == "MIPS001" || $0.code == "MIPS018" }.isEmpty)

        let multiFileCode = """
        .text
        main:
            jal other_file_proc
            la $a0, other_file_str
            li $v0, 10
            syscall
        """
        let diags2 = MipsStaticAnalyzer.analyze(source: multiFileCode, knownOpcodes: Self.sampleOpcodes, extendedEnabled: true, assembleAll: true)
        #expect(diags2.filter { $0.code == "MIPS018" }.isEmpty)
    }

    // MARK: - 5. Double-Precision FP Even Register Rules (MIPS017)

    @Test("MIPS017 accurately validates dest-only, src-only, and all-even double-precision FP instructions")
    func doublePrecisionFPParity() {
        let validCode = """
        .text
        main:
            cvt.s.d $f1, $f2
            cvt.w.d $f3, $f4
            cvt.d.s $f2, $f1
            cvt.d.w $f4, $f3
            floor.w.d $f5, $f6
            l.d $f0, 0($sp)
            s.d $f2, 8($sp)
            add.d $f0, $f2, $f4
            li $v0, 10
            syscall
        """
        let validDiags = MipsStaticAnalyzer.analyze(source: validCode, knownOpcodes: Self.sampleOpcodes, extendedEnabled: true)
        #expect(validDiags.filter { $0.code == "MIPS017" }.isEmpty)

        let invalidCode = """
        .text
        main:
            cvt.s.d $f0, $f3
            cvt.d.s $f1, $f0
            s.d $f1, 0($sp)
            l.d $f3, 0($sp)
            add.d $f0, $f1, $f2
            li $v0, 10
            syscall
        """
        let invalidDiags = MipsStaticAnalyzer.analyze(source: invalidCode, knownOpcodes: Self.sampleOpcodes, extendedEnabled: true)
        let fpErrors = invalidDiags.filter { $0.code == "MIPS017" }
        #expect(fpErrors.count == 5)
    }

    // MARK: - 6. Character Literals & Space-Separated Operands

    @Test("Character literals '#', ',', '\"' and space-separated operands parse without false errors")
    func charLiteralsAndSpaceSeparatedOperands() {
        let code = """
        .text
        main:
            li $t0 '#'
            li $t1, ','
            li $t2, '"'
            addi $t3 $t0 5
            lw $t4 4($sp)
            beq $t3 $t4 done
        done:
            li $v0 10
            syscall
        """
        let diags = MipsStaticAnalyzer.analyze(source: code, knownOpcodes: Self.sampleOpcodes, extendedEnabled: true)
        #expect(diags.isEmpty)
    }

    // MARK: - 7. $sp Balance Tracking (MIPS024)

    @Test("Per-function $sp tracking supports sub, multi-return jr $ra, and dynamic restores")
    func stackPointerTracking() {
        let multiReturnAndDynamic = """
        .text
        main:
            jal fact
            jal dyn_fn
            jal sub_fn
            li $v0, 10
            syscall

        fact:
            addi $sp, $sp, -8
            beqz $a0, fact_base
            addi $sp, $sp, 8
            jr $ra
        fact_base:
            addi $sp, $sp, 8
            jr $ra

        dyn_fn:
            addi $sp, $sp, -16
            move $fp, $sp
            move $sp, $fp
            jr $ra

        sub_fn:
            sub $sp, $sp, 8
            addi $sp, $sp, 8
            jr $ra
        """
        let okDiags = MipsStaticAnalyzer.analyze(source: multiReturnAndDynamic, knownOpcodes: Self.sampleOpcodes, extendedEnabled: true)
        #expect(okDiags.filter { $0.code == "MIPS024" }.isEmpty)

        let unbalanced = """
        .text
        broken_fn:
            addi $sp, $sp, -12
            sw $ra, 0($sp)
            addi $sp, $sp, 4
            jr $ra
        """
        let badDiags = MipsStaticAnalyzer.analyze(source: unbalanced, knownOpcodes: Self.sampleOpcodes, extendedEnabled: true)
        let hasSpWarn = badDiags.contains { $0.code == "MIPS024" }
        #expect(hasSpWarn)
    }

    // MARK: - 8. $ra Tracking Across Loop Labels (MIPS023)

    @Test("Loop labels inside $ra-saved functions do not trigger false MIPS023; unsaved jal does")
    func raTrackingAcrossLoops() {
        let safeWithLoop = """
        .text
        main:
            jal worker
            jal worker_s0
            li $v0, 10
            syscall

        worker:
            addi $sp, $sp, -4
            sw $ra, 0($sp)
        loop:
            jal helper
            addi $t0, $t0, -1
            bgtz $t0, loop
            lw $ra, 0($sp)
            addi $sp, $sp, 4
            jr $ra

        worker_s0:
            move $s0, $ra
        loop2:
            jal helper
            bgtz $t0, loop2
            move $ra, $s0
            jr $ra

        helper:
            jr $ra
        """
        let safeDiags = MipsStaticAnalyzer.analyze(source: safeWithLoop, knownOpcodes: Self.sampleOpcodes, extendedEnabled: true)
        #expect(safeDiags.filter { $0.code == "MIPS023" }.isEmpty)

        let unsafeFunc = """
        .text
        bad_caller:
            jal leaf
            jr $ra
        leaf:
            jr $ra
        """
        let unsafeDiags = MipsStaticAnalyzer.analyze(source: unsafeFunc, knownOpcodes: Self.sampleOpcodes, extendedEnabled: true)
        #expect(unsafeDiags.filter { $0.code == "MIPS023" }.count == 1)
    }

    // MARK: - 9. Syscall Tracking, Helpers, Labels & Syscall 60

    @Test("$v0 resets at labels, helper functions suppress MIPS021, and syscall 60 is valid")
    func syscallTrackingAndSyscall60() {
        let code = """
        .text
        main:
            ori $v0, $zero, 60
            syscall
            li $v0, 99
        after_label:
            move $v0, $t0
            syscall
            jal print_arg
            li $v0, 10
            syscall

        print_arg:
            li $v0, 1
            syscall
            jr $ra
        """
        let diags = MipsStaticAnalyzer.analyze(source: code, knownOpcodes: Self.sampleOpcodes, extendedEnabled: true)
        #expect(diags.filter { $0.code == "MIPS020" }.isEmpty)
        #expect(diags.filter { $0.code == "MIPS021" }.isEmpty)
        #expect(diags.filter { $0.code == "MIPS022" }.isEmpty)
    }

    // MARK: - 10. Labels Containing '$', Uppercase Registers, and '$s8'

    @Test("Labels containing '$' never trigger MIPS005; uppercase $T0 and $s8 emit errors with Quick Fixes")
    func dollarLabelsUppercaseAndS8() {
        let code = """
        .text
        main:
            j loop$end
        loop$end:
            addi $T0, $SP, 4
            move $s8, $t0
            li $v0, 10
            syscall
        """
        let diags = MipsStaticAnalyzer.analyze(source: code, knownOpcodes: Self.sampleOpcodes, extendedEnabled: true)
        let regErrors = diags.filter { $0.code == "MIPS005" }
        #expect(regErrors.count == 3)
        let hasT0Fix = regErrors.contains { $0.expectedToken == "$T0" && $0.replacementToken == "$t0" && $0.severity == .error }
        let hasSPFix = regErrors.contains { $0.expectedToken == "$SP" && $0.replacementToken == "$sp" && $0.severity == .error }
        let hasS8Fix = regErrors.contains { $0.expectedToken == "$s8" && $0.replacementToken == "$fp" && $0.severity == .error }
        #expect(hasT0Fix)
        #expect(hasSPFix)
        #expect(hasS8Fix)
    }

    // MARK: - 11. High-Value Student Checks (MIPS025, MIPS026, MIPS027, la, sub, hex)

    @Test("Detects opcode inside .data, shift > 31, writing $at, undefined la label, and suppresses noisy extended patterns")
    func studentChecks() {
        let code = """
        .data
        msg: .asciiz "hello"
            addi $t0, $t1, 1
        .text
        main:
            sll $t0, $t1, 32
            addi $at, $t0, 1
            la $a0, msgg
            la $t2, 0x10010000
            sub $t3, $t2, 4
            li $v0, 10
            syscall
        """
        let diags = MipsStaticAnalyzer.analyze(source: code, knownOpcodes: Self.sampleOpcodes, extendedEnabled: true)
        let hasDataOpcodeErr = diags.contains { $0.code == "MIPS025" && $0.severity == .error && $0.line == 3 }
        let hasShiftErr = diags.contains { $0.code == "MIPS026" && $0.severity == .error && $0.line == 6 }
        let hasAtWarn = diags.contains { $0.code == "MIPS027" && $0.severity == .warning && $0.line == 7 }
        let hasLaUndef = diags.contains { $0.code == "MIPS018" && $0.expectedToken == "msgg" && $0.replacementToken == "msg" }
        #expect(hasDataOpcodeErr)
        #expect(hasShiftErr)
        #expect(hasAtWarn)
        #expect(hasLaUndef)
        #expect(diags.filter { $0.code == "MIPS013" }.isEmpty) // 0x10010000 hex address allowed
        #expect(diags.filter { $0.code == "MIPS011" }.isEmpty) // sub $t3, $t2, 4 allowed in extended mode
    }

    // MARK: - 12. UTF-16 Column/Length Accuracy on Emoji Lines

    @Test("UTF-16 column and length match NSString range when emojis precede a diagnostic on the line")
    func utf16ColumnsWithEmoji() {
        // Note: "🚀" is 1 Swift Character but 2 UTF-16 code units!
        let lineWithEmoji = "    li $T0, '🚀' # 🚀"
        let lineAfterEmojiLabel = ".data\n    .asciiz \"🚀\" # ok\n.text\nmain:\n\(lineWithEmoji)\n    li $v0, 10\n    syscall\n"
        let diags = MipsStaticAnalyzer.analyze(source: lineAfterEmojiLabel, knownOpcodes: Self.sampleOpcodes, extendedEnabled: true)
        let regDiag = diags.first(where: { $0.code == "MIPS005" })
        #expect(regDiag != nil)
        if let d = regDiag {
            let nsLine = lineWithEmoji as NSString
            let extracted = nsLine.substring(with: NSRange(location: d.column - 1, length: d.length))
            #expect(extracted == "$T0")
            #expect(d.expectedToken == "$T0")
        }

        // Now place emoji BEFORE the error token on the same line (inside a char literal operand before bad register!)
        let emojiBeforeBadToken = "    addi $t0, '🚀', $S8"
        let source2 = ".text\nmain:\n\(emojiBeforeBadToken)\n    li $v0, 10\n    syscall\n"
        let diags2 = MipsStaticAnalyzer.analyze(source: source2, knownOpcodes: Self.sampleOpcodes, extendedEnabled: true)
        let s8Diag = diags2.first(where: { $0.expectedToken == "$S8" })
        #expect(s8Diag != nil)
        if let d = s8Diag {
            let nsLine = emojiBeforeBadToken as NSString
            let extracted = nsLine.substring(with: NSRange(location: d.column - 1, length: d.length))
            #expect(extracted == "$S8")
            #expect(d.replacementToken == "$fp")
        }
    }

    // MARK: - 13. "Easiest First" Completions & Exact-Match Suppression

    @Test("Completions rank core everyday instructions first, set expectsOperandSpace, and suppress exact single matches")
    func easiestFirstCompletionsAndSuppression() {
        // Typing "ad": core ops add, addi, addu, addiu MUST rank before add.d / add.s / abs.s
        let adCompletions = MipsStaticAnalyzer.completions(
            beforeCaretOnLine: "    ad",
            mode: .smart,
            prefixLength: 2,
            instructions: Self.sampleInstructions,
            directives: Self.sampleDirectives,
            source: ""
        )
        let names = adCompletions.map(\.insertText)
        #expect(names.first == "add")
        #expect(names.prefix(4).contains("addi"))
        #expect(names.prefix(4).contains("addu"))
        #expect(names.prefix(4).contains("addiu"))
        if let addIdx = names.firstIndex(of: "add"), let addDIdx = names.firstIndex(of: "add.d") {
            #expect(addIdx < addDIdx)
        }
        #expect(adCompletions.first?.expectsOperandSpace == true)

        // Exact single match "syscall" suppresses popup
        let exactSyscall = MipsStaticAnalyzer.completions(
            beforeCaretOnLine: "    syscall",
            mode: .smart,
            prefixLength: 2,
            instructions: Self.sampleInstructions,
            directives: Self.sampleDirectives,
            source: ""
        )
        #expect(exactSyscall.isEmpty)

        // Prefix "sys" suggests syscall with expectsOperandSpace == false
        let prefixSys = MipsStaticAnalyzer.completions(
            beforeCaretOnLine: "    sys",
            mode: .smart,
            prefixLength: 2,
            instructions: Self.sampleInstructions,
            directives: Self.sampleDirectives,
            source: ""
        )
        #expect(prefixSys.first?.insertText == "syscall")
        #expect(prefixSys.first?.expectsOperandSpace == false)

        // Directives: ".data" exact match suppresses popup; ".d" ranks .data before .double
        let exactData = MipsStaticAnalyzer.completions(
            beforeCaretOnLine: ".data",
            mode: .smart,
            prefixLength: 2,
            instructions: Self.sampleInstructions,
            directives: Self.sampleDirectives,
            source: ""
        )
        #expect(exactData.isEmpty)

        let dirD = MipsStaticAnalyzer.completions(
            beforeCaretOnLine: ".d",
            mode: .smart,
            prefixLength: 2,
            instructions: Self.sampleInstructions,
            directives: Self.sampleDirectives,
            source: ""
        )
        #expect(dirD.first?.insertText == ".data")
        #expect(dirD.first?.expectsOperandSpace == false)
        #expect(dirD.last?.expectsOperandSpace == true)

        // Registers: everyday $a0..$a3 rank ahead of $at
        let regA = MipsStaticAnalyzer.completions(
            beforeCaretOnLine: "    li $a",
            mode: .smart,
            prefixLength: 2,
            instructions: Self.sampleInstructions,
            directives: Self.sampleDirectives,
            source: ""
        )
        let regNames = regA.map(\.insertText)
        if let a0Idx = regNames.firstIndex(of: "$a0"), let atIdx = regNames.firstIndex(of: "$at") {
            #expect(a0Idx < atIdx)
        }

        // Exact single register match "$t0" suppresses popup
        let exactReg = MipsStaticAnalyzer.completions(
            beforeCaretOnLine: "    li $t0",
            mode: .smart,
            prefixLength: 2,
            instructions: Self.sampleInstructions,
            directives: Self.sampleDirectives,
            source: ""
        )
        #expect(exactReg.isEmpty)
    }
}
