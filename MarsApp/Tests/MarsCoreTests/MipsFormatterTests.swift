import Foundation
import Testing
@testable import MarsCore

@Suite("MipsFormatter Readability, Idempotency & MARS Equivalence")
struct MipsFormatterTests {

    private func assertIdempotent(_ source: String, options: MipsFormatOptions = MipsFormatOptions()) -> String {
        let first = MipsFormatter.format(source, options: options)
        let second = MipsFormatter.formatWithMetadata(first, options: options)
        #expect(second.formatted == first)
        #expect(second.didChange == false)
        // Verify zero trailing horizontal whitespace on every line
        for line in first.components(separatedBy: "\n") {
            #expect(!line.hasSuffix(" ") && !line.hasSuffix("\t"), "Trailing whitespace on line: '\(line)'")
        }
        return first
    }

    // MARK: - 1. Cluttered Full Program

    @Test("Formats cluttered wall-of-text MIPS code into aligned, readable sections")
    func clutteredFullProgram() {
        let messy = """
        .data
        a:.word 1,2,3,4
        long_msg:.asciiz "hello, #world: (1+2)\\n"
        buf:.space 32
        .text
        .globl main
        main:li $v0,4#print
        la $a0,long_msg
        syscall
        lw $t0,a($zero)
        lw $t1,a + 4 ( $zero )
        add $t2 $t0 $t1#sum
        addi $t2,$t2,-10
        loop:beq $t2,$zero,done
        addi $t2,$t2,-1
        j loop
        done:li $v0,10#exit
        syscall
        """

        let expected = """
        .data
        a:        .word   1, 2, 3, 4
        long_msg: .asciiz "hello, #world: (1+2)\\n"
        buf:      .space  32

        .text
        .globl main
        main:
            li   $v0, 4             # print
            la   $a0, long_msg
            syscall

            lw   $t0, a($zero)
            lw   $t1, a+4($zero)
            add  $t2, $t0, $t1      # sum
            addi $t2, $t2, -10

        loop:
            beq  $t2, $zero, done
            addi $t2, $t2, -1
            j    loop

        done:
            li   $v0, 10            # exit
            syscall
        """

        let formatted = assertIdempotent(messy)
        #expect(formatted == expected)
    }

    // MARK: - 2. Starter Templates

    @Test("All built-in starter templates format cleanly and idempotently")
    func starterTemplates() {
        for template in MipsTemplate.all {
            let formatted = assertIdempotent(template.code)
            #expect(!formatted.isEmpty)
        }
        // Hello World is already in canonical format
        let hello = MipsTemplate.all[0].code
        let helloRes = MipsFormatter.formatWithMetadata(hello)
        #expect(helloRes.formatted == hello)
        #expect(helloRes.didChange == false)
    }

    // MARK: - 3. Data Alignment & Continuation Preservation

    @Test("Never splits labels off .data directives or merges standalone .data labels")
    func dataAlignmentAndMatrixContinuation() {
        let input = """
        .data
        flag: .byte 1
        aligned_w: .word 42
        unaligned_lbl:
        .word 99
        .align 2
        matrix: .word 1,2,3
        .word 4,5,6
        .word 7,8,9
        """

        let expected = """
        .data
        flag:      .byte 1
        aligned_w: .word 42
        unaligned_lbl:
            .word 99
        .align 2
        matrix: .word 1, 2, 3
                .word 4, 5, 6
                .word 7, 8, 9
        """

        #expect(assertIdempotent(input) == expected)
    }

    @Test("Long outlier .data label does not push sibling labels far to the right")
    func longDataLabelOutlier() {
        let input = """
        .data
        x: .word 1
        yy: .word 2
        extremely_long_diagnostic_prompt_message_label: .asciiz "oops"
        """

        let expected = """
        .data
        x:  .word 1
        yy: .word 2
        extremely_long_diagnostic_prompt_message_label: .asciiz "oops"
        """

        #expect(assertIdempotent(input) == expected)
    }

    // MARK: - 4. .eqv Verbatim Expression Preservation

    @Test("Aligns contiguous .eqv directives while preserving expressions verbatim")
    func eqvVerbatimAlignment() {
        let input = """
        .eqv   SYS_PRINT   4   #print string
        .eqv SYS_EXIT, 10
        .eqv   GREET   "hello,   #notcomment"
        .eqv EXIT_PROG li $v0,   10
        .text
        main:
        EXIT_PROG
        syscall
        """

        let expected = """
        .eqv SYS_PRINT 4            # print string
        .eqv SYS_EXIT, 10
        .eqv GREET     "hello,   #notcomment"
        .eqv EXIT_PROG li $v0,   10

        .text
        main:
            EXIT_PROG
            syscall
        """

        #expect(assertIdempotent(input) == expected)
    }

    // MARK: - 5. Macros (.macro / .end_macro)

    @Test("Formats .macro definitions with embedded .data/.text and parenthesized calls")
    func macroDefinitionsAndCalls() {
        let input = """
        .macro print_str ( %s )
        .data
        str:.asciiz %s
        .text
        li $v0,4
        la $a0,str
        syscall
        .end_macro
        .macro done ( )
        li $v0,10
        syscall
        .end_macro
        .macro add_spim $dst $src $imm
        addi $dst,$src,$imm
        .end_macro
        .text
        main:
        print_str ( "hi, there!" )
        add_spim $t0 $zero 5
        done ( )
        """

        let expected = """
        .macro print_str(%s)
            .data
            str: .asciiz %s
            .text
            li   $v0, 4
            la   $a0, str
            syscall
        .end_macro

        .macro done()
            li   $v0, 10
            syscall
        .end_macro

        .macro add_spim $dst, $src, $imm
            addi $dst, $src, $imm
        .end_macro

        .text
        main:
            print_str("hi, there!")
            add_spim $t0, $zero, 5
            done()
        """

        #expect(assertIdempotent(input) == expected)
    }

    // MARK: - 6. Strings, Character Literals & UTF-8

    @Test("Preserves quoted strings, escapes, character literals, and UTF-8 verbatim")
    func stringsAndCharacterLiterals() {
        let input = """
        .data
        empty:.asciiz ""
        tricky:.asciiz "a,b:   c # not a comment \\"quoted\\" \\\\ end"#real comment
        emoji:.asciiz "café 🚀"
        .text
        main:
        li $t0,'#'#hash
        li $t1,','
        li $t2,':'
        li $t3,'\\''
        li $t4,'\\\\'
        li $t5,' '
        li $t6,'\\377'
        """

        let formatted = assertIdempotent(input)
        #expect(formatted.contains(#"empty:  .asciiz """#))
        #expect(formatted.contains(#"tricky: .asciiz "a,b:   c # not a comment \"quoted\" \\ end"  # real comment"#))
        #expect(formatted.contains(#"emoji:  .asciiz "café 🚀""#))
        #expect(formatted.contains("    li   $t0, '#'           # hash"))
        #expect(formatted.contains("    li   $t1, ','"))
        #expect(formatted.contains("    li   $t2, ':'"))
        #expect(formatted.contains("    li   $t3, '\\''"))
        #expect(formatted.contains("    li   $t4, '\\\\'"))
        #expect(formatted.contains("    li   $t5, ' '"))
        #expect(formatted.contains("    li   $t6, '\\377'"))
    }

    // MARK: - 7. Memory Operands, Signs, Scientific Notation & Repeat Counts

    @Test("Handles register indirect without comma, label arithmetic, unary signs, floats, and repeat syntax")
    func operandsAndMemoryExpressions() {
        let input = """
        .data
        pi:.double 3.14159,-1.2e-5,2.5E+3
        zeros:.word 0 : 15,-1 : 4
        .text
        main:
        lw $t0 ($sp)
        lw $t1, ( $fp )
        lw $t2,arr - 4 ( $t0 )
        addi $t3 $t2 -4
        addi $t4 MY_REG -8
        li $t5,-0x10
        l.d $f0,pi
        cvt.w.d $f2,$f0
        """

        let expected = """
        .data
        pi:    .double 3.14159, -1.2e-5, 2.5E+3
        zeros: .word   0:15, -1:4

        .text
        main:
            lw      $t0, ($sp)
            lw      $t1, ($fp)
            lw      $t2, arr-4($t0)
            addi    $t3, $t2, -4
            addi    $t4, MY_REG, -8
            li      $t5, -0x10
            l.d     $f0, pi
            cvt.w.d $f2, $f0
        """

        #expect(assertIdempotent(input) == expected)
    }

    @Test("Macro parameter register indirect with whitespace stays separated while attached offset binds")
    func macroMemoryOperandSpacing() {
        let input = """
        .macro load_pair(%dst, %off, %base)
        lw %dst (%base)
        lw %dst, %off(%base)
        .end_macro
        """

        let expected = """
        .macro load_pair(%dst, %off, %base)
            lw   %dst, (%base)
            lw   %dst, %off(%base)
        .end_macro
        """

        #expect(assertIdempotent(input) == expected)
    }

    // MARK: - 8. SPIM Space-Free & Redundant Commas

    @Test("Normalizes quirky space-free SPIM syntax and redundant commas")
    func spimSpaceFreeSyntax() {
        let input = """
        .data
        stuff:.asciiz"# ,\\n\\"","aaaaa"
        .text
        a: b:lw,$t4,stuff , , , #comment
        """

        let expected = """
        .data
        stuff: .asciiz "# ,\\n\\"", "aaaaa"

        .text
        a:
        b:
            lw   $t4, stuff         # comment
        """

        #expect(assertIdempotent(input) == expected)
    }

    // MARK: - 9. Comment Indentation, Doc-Comment Attachment & Banners

    @Test("Keeps doc comments attached to labels and preserves decorative banners and indented comment text")
    func commentAttachmentAndBanners() {
        let input = """
        # Top header
        #============
        .text
        main:
        #inside body
        #   indented note
        #
        addi $t0,$zero,1
        # commented out instruction

        #--------------------------------
        # helper: increments $a0
        #--------------------------------
        helper:
        addi $v0,$a0,1
        #exit helper
        jr $ra
        """

        let expected = """
        # Top header
        #============
        .text
        main:
            # inside body
            #   indented note
            #
            addi $t0, $zero, 1
            # commented out instruction

        #--------------------------------
        # helper: increments $a0
        #--------------------------------
        helper:
            addi $v0, $a0, 1
            # exit helper
            jr   $ra
        """

        #expect(assertIdempotent(input) == expected)
    }

    @Test("Places blank line above doc comment when cluttered code has no blank lines before label")
    func blankLineBeforeDocComment() {
        let input = """
        .text
        main:
        addi $t0,$t0,1
        # Exit cleanly
        done:
        li $v0,10
        syscall
        """

        let expected = """
        .text
        main:
            addi $t0, $t0, 1

        # Exit cleanly
        done:
            li   $v0, 10
            syscall
        """

        #expect(assertIdempotent(input) == expected)
    }

    // MARK: - 10. Syscall Paragraphing

    @Test("Keeps syscall return-value consumers attached and separates independent syscall blocks")
    func syscallParagraphing() {
        let input = """
        .text
        main:
        li $v0,5
        syscall
        move $s0,$v0
        li $v0,5
        syscall
        sw $v0,0($sp)
        li $v0,6
        syscall
        mov.s $f2,$f0
        li $v0,1
        move $a0,$s0
        syscall
        li $v0,10
        syscall
        """

        let expected = """
        .text
        main:
            li    $v0, 5
            syscall
            move  $s0, $v0
            li    $v0, 5
            syscall
            sw    $v0, 0($sp)
            li    $v0, 6
            syscall
            mov.s $f2, $f0
            li    $v0, 1
            move  $a0, $s0
            syscall

            li    $v0, 10
            syscall
        """

        #expect(assertIdempotent(input) == expected)
    }

    // MARK: - 11. Malformed / Incomplete Lines, CRLF, Trailing Newline & Custom Tab Size

    @Test("Preserves unclosed strings, malformed chars, and incomplete .eqv safely without losing characters")
    func malformedLinesPreservedSafely() {
        let input = """
        .eqv ONLY_NAME
        .data
        unclosed: .asciiz "hello # keep me
        badchar: .byte '
        emptychar: .byte ''
        good: .word 1,2
        """

        let formatted = assertIdempotent(input)
        #expect(formatted.contains(".eqv ONLY_NAME"))
        #expect(formatted.contains(#"unclosed: .asciiz "hello # keep me"#))
        #expect(formatted.contains("badchar: .byte '"))
        #expect(formatted.contains("emptychar: .byte ''"))
        #expect(formatted.contains("good: .word 1, 2"))
    }

    @Test("Preserves trailing newline presence, normalizes CRLF, collapses blanks, and handles empty files")
    func lineEndingsAndEmptyInput() {
        #expect(MipsFormatter.format("") == "")
        #expect(MipsFormatter.format("   \n\t\r\n  ") == "")

        let crlfWithEnd = "\r\n\r\n.text\r\nmain:\r\n\r\n\r\nli $v0,10\r\nsyscall\r\n\r\n"
        let outWithEnd = assertIdempotent(crlfWithEnd)
        #expect(outWithEnd == ".text\nmain:\n    li   $v0, 10\n    syscall\n")

        let noEnd = ".text\nmain:\nli $v0,10\nsyscall"
        let outNoEnd = assertIdempotent(noEnd)
        #expect(outNoEnd == ".text\nmain:\n    li   $v0, 10\n    syscall")
    }

    @Test("Respects custom indentWidth option")
    func customIndentWidth() {
        let input = ".text\nmain:\nli $v0,10\nsyscall"
        let opts = MipsFormatOptions(indentWidth: 2)
        let out = assertIdempotent(input, options: opts)
        #expect(out == ".text\nmain:\n  li   $v0, 10\n  syscall")
    }

    // MARK: - 12. Line Mapping for Cursor & Breakpoints

    @Test("Maps original lines accurately across split labels and inserted/collapsed blank lines")
    func lineMappingAccuracy() {
        let input = """


        .data
        x: .word 1
        .text
        main: li $v0, 4
        syscall
        li $v0, 10
        syscall
        """
        // Original lines:
        // 1: ""
        // 2: ""
        // 3: ".data"
        // 4: "x: .word 1"
        // 5: ".text"
        // 6: "main: li $v0, 4"
        // 7: "syscall"
        // 8: "li $v0, 10"
        // 9: "syscall"
        //
        // Formatted lines:
        // 1: ".data"
        // 2: "x: .word 1"
        // 3: ""
        // 4: ".text"
        // 5: "main:"
        // 6: "    li   $v0, 4"
        // 7: "    syscall"
        // 8: ""
        // 9: "    li   $v0, 10"
        // 10: "    syscall"

        let res = MipsFormatter.formatWithMetadata(input)
        #expect(res.didChange == true)
        #expect(res.mappedLine(for: 3) == 1)
        #expect(res.mappedLine(for: 4) == 2)
        #expect(res.mappedLine(for: 5) == 4)
        #expect(res.mappedLine(for: 6, preferFirst: true) == 5)
        #expect(res.mappedLine(for: 6, preferFirst: false) == 6)
        #expect(res.mappedLine(for: 7) == 7)
        #expect(res.mappedLine(for: 8) == 9)
        #expect(res.mappedLine(for: 9) == 10)
    }

    // MARK: - 13. Real MARS 4.5 Assembler Byte-for-Byte Equivalence

    @Test("Formatted complex MIPS programs assemble to identical machine code, labels, and data in MARS 4.5")
    func marsEngineAssemblyEquivalence() async throws {
        guard let _ = try? MarsEngineClient.locateBackendJar(),
              let _ = try? MarsEngineClient.locateJavaBinary() else {
            return
        }

        let programs: [(name: String, source: String)] = [
            ("cluttered_algo", """
            .eqv LIMIT 8
            .eqv   EXIT_OP   li $v0, 10
            .macro inc_reg ( %r )
            addi %r,%r,1
            .end_macro
            .macro print_tag(%s)
            .data
            tag:.asciiz %s
            .text
            li $v0,4
            la $a0,tag
            syscall
            .end_macro
            .data
            flag:.byte 1
            aligned_arr:.word 10,20,30,40
            zeros:.word 0:4
            unaligned_lbl:
            .word 0x12345678
            msg:.asciiz "sum, #ok: (1+2) \\"yes\\"\\n"
            floats:.double 3.14159,-1.2e-5,2.5E+3
            .text
            .globl main
            main:print_tag("go:")
            la $s0,aligned_arr
            lw $t0,aligned_arr + 4 ( $zero )
            lw $t1,($s0)
            lw $t2 ($s0)
            li $t3,'#'#hash char
            li $t4,','
            li $t5,'\\''
            add $t6 $t0 $t1
            addi $t6,$t6,-5
            li $t7,0
            loop:beq $t7,LIMIT,done
            inc_reg ( $t7 )
            j loop
            done:EXIT_OP
            syscall
            """),
            ("spim_quirks_and_fp", """
            .data
            stuff:.asciiz"# ,\\n\\"","aaaaa"
            .align 2
            mat:.word 1,2,3
            .word 4,5,6
            val:.float 1.5,-2.5
            .text
            .globl main
            main:lw,$t0,mat , , , #load first
            l.s $f0,val
            add.s $f2,$f0,$f0
            li $v0,10
            syscall
            """),
            ("kernel_and_syscalls", """
            .data
            p1:.asciiz "x="
            .text
            .globl main
            main:li $v0,4
            la $a0,p1
            syscall
            li $v0,1
            li $a0,-42
            syscall
            li $v0,10
            syscall
            .kdata 0x90000000
            save:.word 0,0
            .ktext 0x80000180
            mfc0 $k0,$13#cause
            eret
            """)
        ]

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MarsFormatterEquiv_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let client = MarsEngineClient()
        let stream = try await client.start()
        defer { Task { await client.stopProcess() } }

        var iterator = stream.makeAsyncIterator()
        var sawReady = false
        while let ev = await iterator.next() {
            if case .ready = ev {
                sawReady = true
                break
            }
        }
        #expect(sawReady)

        func snapshotAssembly(fileURL: URL) async throws -> (text: [(Int, Int)], labels: [(String, Int, Bool)], data: [Int]) {
            let res = try await client.call("assemble", params: SendableJSON(["filePath": fileURL.path]))
            let msgs = res["messages"] as? String ?? ""
            #expect((res["success"] as? Bool) == true, "Failed to assemble \(fileURL.lastPathComponent): \(msgs)")
            let textRows = MarsEngineClient.parseTextSegment((res["textSegment"] as? [[String: Any]]) ?? []).map {
                ($0.address, $0.code)
            }
            let labels = ((res["labels"] as? [[String: Any]]) ?? []).map {
                ($0["name"] as? String ?? "", $0["address"] as? Int ?? 0, $0["isData"] as? Bool ?? false)
            }.sorted { ($0.0, $0.1) < ($1.0, $1.1) }

            let dataRes = try await client.call("get_memory", params: SendableJSON(["startAddress": 0x10010000, "wordCount": 64]))
            let words = ((dataRes["words"] as? [[String: Any]]) ?? []).map { $0["value"] as? Int ?? 0 }
            #expect(words.count == 64)
            return (textRows, labels, words)
        }

        for prog in programs {
            let formatted = assertIdempotent(prog.source)
            #expect(formatted != prog.source)

            let origURL = dir.appendingPathComponent("\(prog.name)_orig.asm")
            let fmtURL = dir.appendingPathComponent("\(prog.name)_fmt.asm")
            try prog.source.write(to: origURL, atomically: true, encoding: .utf8)
            try formatted.write(to: fmtURL, atomically: true, encoding: .utf8)

            let origSnap = try await snapshotAssembly(fileURL: origURL)
            let fmtSnap = try await snapshotAssembly(fileURL: fmtURL)

            #expect(!origSnap.text.isEmpty)
            #expect(origSnap.text.count == fmtSnap.text.count, "Instruction count mismatch for \(prog.name)")
            for (a, b) in zip(origSnap.text, fmtSnap.text) {
                #expect(a.0 == b.0 && a.1 == b.1, "Machine code mismatch for \(prog.name): \(a) vs \(b)")
            }
            #expect(origSnap.labels.count == fmtSnap.labels.count, "Label count mismatch for \(prog.name)")
            for (a, b) in zip(origSnap.labels, fmtSnap.labels) {
                #expect(a.0 == b.0 && a.1 == b.1 && a.2 == b.2, "Label mismatch for \(prog.name): \(a) vs \(b)")
            }
            #expect(origSnap.data == fmtSnap.data, "Data segment bytes mismatch for \(prog.name)")
        }
    }
}
