import Foundation
import AppKit
import SwiftUI
import Testing
@testable import MarsCore

@Suite("MarsModels, MarsTheme & Engine Helpers")
struct MarsModelsAndThemeTests {

    // MARK: - MarsFormat Strict Parsers & Word-to-ASCII

    @Test("MarsFormat.parseInt32Strict handles decimal, hex, binary, chars, and rejects overflow")
    func parseInt32StrictTests() {
        #expect((try? MarsFormat.parseInt32Strict("42").get()) == 42)
        #expect((try? MarsFormat.parseInt32Strict("-2147483648").get()) == Int32.min)
        #expect((try? MarsFormat.parseInt32Strict("4294967295").get()) == -1) // UInt32.max bit-pattern
        #expect((try? MarsFormat.parseInt32Strict("0xdead_beef").get()) == Int32(bitPattern: 0xDEADBEEF))
        #expect((try? MarsFormat.parseInt32Strict("-0x10").get()) == -16)
        #expect((try? MarsFormat.parseInt32Strict("-0x80000000").get()) == Int32.min)
        #expect((try? MarsFormat.parseInt32Strict("0b1010_0101").get()) == 0xA5)
        #expect((try? MarsFormat.parseInt32Strict("'A'").get()) == 65)
        #expect((try? MarsFormat.parseInt32Strict("'\\n'").get()) == 10)

        // Overflow & invalid format rejections
        if case .failure(.outOfRange) = MarsFormat.parseInt32Strict("4294967296") {
            // expected
        } else {
            Issue.record("Expected outOfRange for 4294967296")
        }
        if case .failure(.outOfRange) = MarsFormat.parseInt32Strict("-2147483649") {
            // expected
        } else {
            Issue.record("Expected outOfRange for -2147483649")
        }
        if case .failure(.invalidFormat) = MarsFormat.parseInt32Strict("12abc") {
            // expected
        } else {
            Issue.record("Expected invalidFormat for 12abc")
        }
        if case .failure(.empty) = MarsFormat.parseInt32Strict("   ") {
            // expected
        } else {
            Issue.record("Expected empty error for whitespace")
        }
    }

    @Test("MarsFormat.parseHex32Strict unconditionally parses radix 16 including '40490000'")
    func parseHex32StrictTests() {
        // Key regression test: IEEE 754 float Pi approximation "40490000" must parse as hex 0x40490000, NOT decimal!
        #expect((try? MarsFormat.parseHex32Strict("40490000").get()) == 0x4049_0000)
        #expect((try? MarsFormat.parseHex32Strict("0x4049_0000").get()) == 0x4049_0000)
        #expect((try? MarsFormat.parseHex32Strict("40 49 00 00").get()) == 0x4049_0000)
        #expect((try? MarsFormat.parseHex32Strict("FFFFFFFF").get()) == 0xFFFF_FFFF)

        if case .failure(.outOfRange) = MarsFormat.parseHex32Strict("100000000") {
            // expected
        } else {
            Issue.record("Expected outOfRange for 9-digit hex")
        }
        if case .failure(.invalidFormat) = MarsFormat.parseHex32Strict("0xGHIJ") {
            // expected
        } else {
            Issue.record("Expected invalidFormat for non-hex")
        }
    }

    @Test("MarsFormat.parseHex64Strict parses 64-bit IEEE 754 double hex cleanly")
    func parseHex64StrictTests() {
        #expect((try? MarsFormat.parseHex64Strict("400921fb54442d18").get()) == 0x4009_21FB_5444_2D18)
        #expect((try? MarsFormat.parseHex64Strict("0x4009_21fb_5444_2d18").get()) == 0x4009_21FB_5444_2D18)
        if case .failure(.outOfRange) = MarsFormat.parseHex64Strict("10000000000000000") {
            // expected
        } else {
            Issue.record("Expected outOfRange for 17-digit hex")
        }
    }

    @Test("MarsFormat.parseFloatStrict and parseDoubleStrict handle NaN, Inf, -0.0, and scientific notation")
    func parseFloatAndDoubleStrictTests() throws {
        let nanF = try MarsFormat.parseFloatStrict("NaN").get()
        #expect(nanF.isNaN)

        let infF = try MarsFormat.parseFloatStrict("inf").get()
        #expect(infF == .infinity)

        let negInfF = try MarsFormat.parseFloatStrict("-Infinity").get()
        #expect(negInfF == -.infinity)

        let negZeroF = try MarsFormat.parseFloatStrict("-0.0").get()
        #expect(negZeroF.bitPattern == 0x8000_0000)

        let sciF = try MarsFormat.parseFloatStrict("1.5e-3").get()
        #expect(abs(sciF - 0.0015) < 1e-6)

        let nanD = try MarsFormat.parseDoubleStrict("nan").get()
        #expect(nanD.isNaN)

        let negZeroD = try MarsFormat.parseDoubleStrict("-0.0").get()
        #expect(negZeroD.bitPattern == 0x8000_0000_0000_0000)

        if case .failure(.outOfRange) = MarsFormat.parseFloatStrict("1e400") {
            // expected
        } else {
            Issue.record("Expected Float overflow to fail with outOfRange")
        }
    }

    @Test("MarsFormat.wordToAscii distinguishes space (0x20) as '␣' from NUL")
    func wordToAsciiTests() {
        // Little-endian bytes: 'A' (0x41), ' ' (0x20), '\n' (0x0A), '\0' (0x00)
        let word = Int(Int32(bitPattern: 0x00_0A_20_41))
        #expect(MarsFormat.wordToAscii(word) == "A ␣ \\n \\0")
    }

    @Test("MarsFormat.binary32Grouped formats 32-bit nibbles for zero, positive, and negative words")
    func binary32GroupedTests() {
        #expect(MarsFormat.binary32Grouped(0) == "0000 0000 0000 0000 0000 0000 0000 0000")
        #expect(MarsFormat.binary32Grouped(42) == "0000 0000 0000 0000 0000 0000 0010 1010")
        #expect(MarsFormat.binary32Grouped(-1) == "1111 1111 1111 1111 1111 1111 1111 1111")
        #expect(MarsFormat.binary32Grouped(Int(Int32(bitPattern: 0xA500_00F1))) == "1010 0101 0000 0000 0000 0000 1111 0001")
    }

    @Test("Liquid Glass & Cursor FX enums round-trip Codable with sensible defaults")
    func glassAndCursorFXEnumsTests() throws {
        let defaults = MarsSettingsModel()
        #expect(defaults.glassStyle == .balanced)
        #expect(defaults.cursorStyle == .bar)
        #expect(defaults.cursorBlinkMode == .smoothPulse)
        #expect(defaults.cursorTrailStyle == .comet)
        #expect(defaults.keystrokeFXStyle == .ember)
        #expect(defaults.cursorGlowIntensity == .balanced)
        #expect(defaults.cursorJumpPingEnabled == true)
        #expect(defaults.syntaxAdaptiveCaretEnabled == false)

        // Monotonic opacity ordering: crystal < balanced < frosted
        #expect(MarsGlassStyle.crystal.floatingTintOpacity < MarsGlassStyle.balanced.floatingTintOpacity)
        #expect(MarsGlassStyle.balanced.floatingTintOpacity < MarsGlassStyle.frosted.floatingTintOpacity)
        #expect(MarsGlassStyle.crystal.barTintOpacity < MarsGlassStyle.balanced.barTintOpacity)
        #expect(MarsGlassStyle.balanced.barTintOpacity < MarsGlassStyle.frosted.barTintOpacity)
        #expect(MarsGlassStyle.crystal.ambientAuraOpacity > MarsGlassStyle.frosted.ambientAuraOpacity)

        // Monotonic glow intensity ordering
        #expect(MarsCursorGlowIntensity.off.shadowRadius == 0)
        #expect(MarsCursorGlowIntensity.subtle.shadowRadius < MarsCursorGlowIntensity.balanced.shadowRadius)
        #expect(MarsCursorGlowIntensity.balanced.shadowRadius < MarsCursorGlowIntensity.vivid.shadowRadius)

        // Codable round-trip for all new style cases
        #expect(MarsCursorStyle.allCases.contains(.hollowBlock))
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        for style in MarsCursorStyle.allCases {
            let decoded = try decoder.decode(MarsCursorStyle.self, from: encoder.encode(style))
            #expect(decoded == style)
        }
        for trail in MarsCursorTrailStyle.allCases {
            let decoded = try decoder.decode(MarsCursorTrailStyle.self, from: encoder.encode(trail))
            #expect(decoded == trail)
        }
        for fx in MarsKeystrokeFXStyle.allCases {
            let decoded = try decoder.decode(MarsKeystrokeFXStyle.self, from: encoder.encode(fx))
            #expect(decoded == fx)
        }
        for glass in MarsGlassStyle.allCases {
            let decoded = try decoder.decode(MarsGlassStyle.self, from: encoder.encode(glass))
            #expect(decoded == glass)
        }
    }

    @Test("MipsTokenHighlight.tokenizeBasicInstruction classifies opcodes, registers, numbers, and punctuation")
    func tokenizeBasicInstructionTests() {
        let tokens = MipsTokenHighlight.tokenizeBasicInstruction("lw $8, -16($29)")
        #expect(tokens.map(\.text).joined() == "lw $8, -16($29)")
        #expect(tokens.first == MipsDisassemblyToken(text: "lw", kind: .opcode))
        #expect(tokens.contains(MipsDisassemblyToken(text: "$8", kind: .register)))
        #expect(tokens.contains(MipsDisassemblyToken(text: "-16", kind: .number)))
        #expect(tokens.contains(MipsDisassemblyToken(text: "$29", kind: .register)))
        #expect(tokens.contains(MipsDisassemblyToken(text: "(", kind: .punctuation)))

        let hexTokens = MipsTokenHighlight.tokenizeBasicInstruction("ori $4,$0,0x00001001")
        #expect(hexTokens.contains(MipsDisassemblyToken(text: "ori", kind: .opcode)))
        #expect(hexTokens.contains(MipsDisassemblyToken(text: "0x00001001", kind: .number)))
        #expect(MipsTokenHighlight.tokenizeBasicInstruction("").isEmpty)
    }

    @Test("MipsTokenHighlight.findSymbolOccurrences matches whole words and skips comments, strings, and numbers")
    func findSymbolOccurrencesTests() {
        let source = """
        .data
        msg: .asciiz "ignore $t0 here"
        .text
        main:
            addi $t0, $zero, 42   # also ignore $t0
            addi $t00, $t0, 42
            sw   $t0, 0($sp)
        """ as NSString

        let firstT0 = source.range(of: "addi $t0").location + 6
        let res = MipsTokenHighlight.findSymbolOccurrences(in: source, caretLocation: firstT0)
        #expect(res.token == "$t0")
        #expect(res.ranges.count == 3) // excludes string literal, comment, and $t00

        // Caret inside comment returns empty
        let commentT0 = source.range(of: "also ignore $t0").location + 13
        #expect(MipsTokenHighlight.findSymbolOccurrences(in: source, caretLocation: commentT0).ranges.isEmpty)

        // Caret inside string returns empty
        let stringT0 = source.range(of: "ignore $t0").location + 8
        #expect(MipsTokenHighlight.findSymbolOccurrences(in: source, caretLocation: stringT0).ranges.isEmpty)

        // Pure numeric literal returns empty
        let numLoc = source.range(of: "42").location
        #expect(MipsTokenHighlight.findSymbolOccurrences(in: source, caretLocation: numLoc).ranges.isEmpty)

        // Single-occurrence symbol returns empty (needs >= 2 matches)
        let uniqueLoc = source.range(of: "$t00").location + 1
        #expect(MipsTokenHighlight.findSymbolOccurrences(in: source, caretLocation: uniqueLoc).ranges.isEmpty)
    }

    // MARK: - WCAG Contrast & Custom Themes

    @Test("All 7 built-in themes meet WCAG AA contrast (>= 4.8:1 comments on canvas & active line, >= 4.5:1 button fg & muted text)")
    func builtInThemeContrastTests() {
        #expect(MarsTheme.builtIn.count == 7)
        for theme in MarsTheme.builtIn {
            let commentOnCanvas = MarsTheme.contrastRatio(theme.commentHex, theme.canvasHex)
            #expect(commentOnCanvas >= 4.8, "Theme \(theme.id) comment on canvas contrast \(commentOnCanvas) < 4.8")

            let activeLineBg = MarsTheme.blendHex(theme.canvasHex, with: theme.accentHex, alpha: 0.12)
            let commentOnActiveLine = MarsTheme.contrastRatio(theme.commentHex, activeLineBg)
            #expect(commentOnActiveLine >= 4.8, "Theme \(theme.id) comment on active line contrast \(commentOnActiveLine) < 4.8")

            let mutedOnCanvas = MarsTheme.contrastRatio(theme.mutedTextHex, theme.canvasHex)
            #expect(mutedOnCanvas >= 4.5, "Theme \(theme.id) mutedText on canvas contrast \(mutedOnCanvas) < 4.5")

            let buttonContrast = MarsTheme.contrastRatio(theme.accentHex, theme.accentButtonForegroundHex)
            #expect(buttonContrast >= 4.5, "Theme \(theme.id) accent button fg contrast \(buttonContrast) < 4.5")
        }

        // Verify automatic button foreground switching for very dark vs very bright custom accents
        let darkAccentTheme = MarsTheme.builtIn[0].withHex(0x16245C, for: .accent)
        #expect(darkAccentTheme.accentButtonForegroundHex == 0xFFFFFF)

        let brightAccentTheme = MarsTheme.builtIn[0].withHex(0xFFE066, for: .accent)
        #expect(brightAccentTheme.accentButtonForegroundHex == 0x0B0E14)
    }

    @Test("MarsTheme Codable round-trip, role editing, hex parsing, and MarsThemeStore persistence")
    func themeCodableAndStoreTests() throws {
        let base = MarsTheme.resolved(id: "tokyo_night")
        let custom = base
            .duplicatedAsCustom(name: "Midnight Tokyo Custom", id: "custom_tokyo")
            .withHex(0x12AB34, for: .opcode)
            .withHex(0xFF00AA, for: .selection)

        #expect(custom.isCustom == true)
        #expect(custom.hex(for: .opcode) == 0x12AB34)
        #expect(custom.hex(for: .selection) == 0xFF00AA)

        // Single-theme JSON round-trip
        let themeJSON = try MarsThemeStore.encodeThemeJSON(custom)
        let decodedTheme = try MarsThemeStore.decodeThemeJSON(themeJSON)
        #expect(decodedTheme == custom)

        // Partial legacy JSON (without selectionHex/searchMatchHex/mutedTextHex/isCustom) decodes safely
        let partialJSON = #"{"id":"legacy","name":"Legacy","accentHex":16734774,"canvasHex":1117715}"#
        let legacyDecoded = try MarsThemeStore.decodeThemeJSON(partialJSON)
        #expect(legacyDecoded.id == "legacy")
        #expect(legacyDecoded.accentHex == 0xFF5A36)

        // Store overrides + custom themes + JSON round-trip
        var store = MarsThemeStore()
        store.upsert(custom)
        store.upsert(base.withHex(0xABCDEF, for: .comment))
        #expect(store.isBuiltInOverridden("tokyo_night"))
        #expect(store.resolved(id: "tokyo_night").commentHex == 0xABCDEF)
        #expect(store.resolved(id: "custom_tokyo").opcodeHex == 0x12AB34)
        #expect(store.allThemes.count == MarsTheme.builtIn.count + 1)

        let storeJSON = try store.encodeJSON()
        let restoredStore = MarsThemeStore.decodeJSON(storeJSON)
        #expect(restoredStore == store)

        // Hex helpers & NSColor conversion
        #expect(MarsTheme.hexString(0xFF5A36) == "#FF5A36")
        #expect(MarsTheme.parseHexColor("#ff5a36") == 0xFF5A36)
        #expect(MarsTheme.parseHexColor("0x0A1210") == 0x0A1210)
        #expect(MarsTheme.parseHexColor("#F80") == 0xFF8800)
        #expect(MarsTheme.parseHexColor("invalid") == nil)
        #expect(NSColor(hex: 0x3898FF).toHexUInt32() == 0x3898FF)
    }

    // MARK: - MarsRunSpeed Clamping

    @Test("MarsRunSpeed has 37 clean ticks and clamps legacy persisted indices cleanly")
    func runSpeedClampingTests() {
        #expect(MarsRunSpeed.table.count == 37)
        #expect(MarsRunSpeed.maxIndex == 36)
        #expect(MarsRunSpeed.interactionLimit == 35)
        #expect(MarsRunSpeed.speed(for: 35) == 30.0)
        #expect(MarsRunSpeed.label(for: 35) == "30 inst/s")
        #expect(MarsRunSpeed.speed(for: 36) == 40.0)
        #expect(MarsRunSpeed.label(for: 36) == "Max Speed")
        // Legacy persisted index 40 clamps cleanly to 36 ("Max Speed")
        #expect(MarsRunSpeed.speed(for: 40) == 40.0)
        #expect(MarsRunSpeed.label(for: 40) == "Max Speed")
        #expect(MarsRunSpeed.speed(for: -5) == 0.05)
    }

    // MARK: - MipsRegisterInfo ABI Roles & CP0 Exception Decoding

    @Test("MipsRegisterInfo provides ABI roles for GPR/special/CP0 and decodes CP0 ExcCode")
    func registerInfoAndCP0ExceptionTests() {
        #expect(MipsRegisterInfo.abiRole(for: "$v0")?.short == "Ret / Sys")
        #expect(MipsRegisterInfo.abiRole(for: "$sp")?.short == "Stack Ptr")
        #expect(MipsRegisterInfo.abiRole(for: "$ra")?.short == "Return Addr")
        #expect(MipsRegisterInfo.abiRole(for: "pc")?.short == "Program Ctr")
        #expect(MipsRegisterInfo.abiRole(for: "hi")?.short == "Mul/Div Hi")
        #expect(MipsRegisterInfo.abiRole(for: "lo")?.short == "Mul/Div Lo")
        #expect(MipsRegisterInfo.abiRole(for: "$cause")?.short == "Cause")

        // Cause bits [6:2] carry ExcCode
        let adel = MipsRegisterInfo.decodeCP0Exception(cause: Int32(4 << 2))
        #expect(adel?.code == 4 && adel?.mnemonic == "AdEL")

        let ades = MipsRegisterInfo.decodeCP0Exception(cause: Int32(5 << 2))
        #expect(ades?.code == 5 && ades?.mnemonic == "AdES")

        let ov = MipsRegisterInfo.decodeCP0Exception(cause: Int32(12 << 2))
        #expect(ov?.code == 12 && ov?.mnemonic == "Ov")

        let sys = MipsRegisterInfo.decodeCP0Exception(cause: Int32(8 << 2))
        #expect(sys?.code == 8 && sys?.mnemonic == "Sys")

        let fpe = MipsRegisterInfo.decodeCP0Exception(cause: Int32(15 << 2))
        #expect(fpe?.code == 15 && fpe?.mnemonic == "FPE")
    }

    // MARK: - Engine Client Framer & Telemetry

    @Test("NewlineByteFramer handles split chunks, CRLF, and trailing EOF flush in O(N)")
    func newlineByteFramerTests() {
        var framer = NewlineByteFramer()
        let lines1 = framer.append(Data("{\"event\":\"rea".utf8))
        #expect(lines1.isEmpty)

        let lines2 = framer.append(Data("dy\"}\r\n{\"event\":\"run_io\"}\ntrailing".utf8))
        #expect(lines2.count == 2)
        #expect(String(decoding: lines2[0], as: UTF8.self) == "{\"event\":\"ready\"}")
        #expect(String(decoding: lines2[1], as: UTF8.self) == "{\"event\":\"run_io\"}")

        let tail = framer.flushRemaining()
        #expect(tail.map { String(decoding: $0, as: UTF8.self) } == "trailing")
        #expect(framer.flushRemaining() == nil)
    }

    @Test("MarsEngineClient.parseTelemetry parses mmioRxCtrl and mmioTxCtrl")
    func parseTelemetryMMIOFields() {
        let tel = MarsEngineClient.parseTelemetry([
            "totalInstructions": 120,
            "mmioRxCtrl": 1,
            "mmioTxCtrl": 0,
            "mmioDisplayText": "OK"
        ])
        #expect(tel.totalInstructions == 120)
        #expect(tel.mmioRxCtrl == 1)
        #expect(tel.mmioTxCtrl == 0)
        #expect(tel.mmioDisplayText == "OK")
    }

    // MARK: - Auto-Save External Modification Detection & Fresh Modification Dates

    @Test("MarsDocument.fileModificationDate bypasses cached URL resource values after atomic write")
    func fileModificationDateClearsCache() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MarsDocCacheTest_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let url = dir.appendingPathComponent("sample.asm")
        try "li $v0, 10\n".write(to: url, atomically: true, encoding: .utf8)

        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        try FileManager.default.setAttributes([.modificationDate: t0], ofItemAtPath: url.path)

        // Populate URL's internal resource value cache explicitly on this exact URL value
        let cached = try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        #expect(cached == t0)

        // Overwrite atomically (replaces inode) and bump mtime forward
        try "li $v0, 10\nsyscall\n".write(to: url, atomically: true, encoding: .utf8)
        let t1 = Date(timeIntervalSince1970: 1_700_000_010)
        try FileManager.default.setAttributes([.modificationDate: t1], ofItemAtPath: url.path)

        // Querying via MarsDocument.fileModificationDate on the same URL must reflect t1, not cached t0
        let fresh = MarsDocument.fileModificationDate(url)
        #expect(fresh != nil)
        if let fresh {
            #expect(abs(fresh.timeIntervalSince(t1)) < 0.001)
        }
    }

    @MainActor
    @Test("MarsDocument.evaluateExternalChange ignores timestamp-only touches and detects real content diffs")
    func externalChangeContentDiffTests() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MarsDocDiffTest_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let url = dir.appendingPathComponent("prog.asm")
        let initial = "main:\n    li $v0, 10\n    syscall\n"
        try initial.write(to: url, atomically: true, encoding: .utf8)
        let t0 = Date(timeIntervalSince1970: 1_700_000_100)
        try FileManager.default.setAttributes([.modificationDate: t0], ofItemAtPath: url.path)

        let doc = MarsDocument(
            title: "prog.asm",
            fileURL: url,
            content: initial,
            isDirty: false,
            lastKnownModificationDate: t0,
            lastKnownDiskContent: initial
        )
        #expect(doc.evaluateExternalChange() == .unchanged)

        // 1. Clean document touched (mtime bumped, identical content) -> no reload/conflict
        let t1 = t0.addingTimeInterval(2)
        try FileManager.default.setAttributes([.modificationDate: t1], ofItemAtPath: url.path)
        if case .touchedWithoutContentChange(let d) = doc.evaluateExternalChange() {
            #expect(abs(d.timeIntervalSince(t1)) < 0.001)
            doc.lastKnownModificationDate = d
        } else {
            Issue.record("Expected touchedWithoutContentChange for clean touched file")
        }

        // 2. Dirty document touched (disk still matches lastKnownDiskContent) -> no false conflict
        let localEdit = "main:\n    li $v0, 5\n    syscall\n"
        doc.content = localEdit
        doc.isDirty = true
        let t2 = t1.addingTimeInterval(2)
        try FileManager.default.setAttributes([.modificationDate: t2], ofItemAtPath: url.path)
        if case .touchedWithoutContentChange(let d) = doc.evaluateExternalChange() {
            #expect(abs(d.timeIntervalSince(t2)) < 0.001)
            doc.lastKnownModificationDate = d
        } else {
            Issue.record("Expected touchedWithoutContentChange for dirty file when disk matches lastKnownDiskContent")
        }

        // 3. Real external edit -> modified
        let externalEdit = "main:\n    li $v0, 1\n    syscall\n"
        try externalEdit.write(to: url, atomically: true, encoding: .utf8)
        let t3 = t2.addingTimeInterval(2)
        try FileManager.default.setAttributes([.modificationDate: t3], ofItemAtPath: url.path)
        if case .modified(let d, let diskText) = doc.evaluateExternalChange() {
            #expect(abs(d.timeIntervalSince(t3)) < 0.001)
            #expect(diskText == externalEdit)
            doc.externalModificationDetected = true
        } else {
            Issue.record("Expected modified for genuine external disk edit")
        }

        // 4. Acknowledge ("Keep Mine") records current disk baseline so subsequent touch does not re-trigger
        doc.acknowledgeExternalDiskState()
        #expect(doc.externalModificationDetected == false)
        #expect(doc.lastKnownDiskContent == externalEdit)
        let t4 = t3.addingTimeInterval(2)
        try FileManager.default.setAttributes([.modificationDate: t4], ofItemAtPath: url.path)
        if case .touchedWithoutContentChange(let d) = doc.evaluateExternalChange() {
            doc.lastKnownModificationDate = d
        } else {
            Issue.record("Expected touchedWithoutContentChange after Keep Mine when disk only bumped mtime")
        }

        // 5. External write matching local dirty buffer -> matchesLocalContent
        try localEdit.write(to: url, atomically: true, encoding: .utf8)
        let t5 = t4.addingTimeInterval(2)
        try FileManager.default.setAttributes([.modificationDate: t5], ofItemAtPath: url.path)
        if case .matchesLocalContent(let d, let diskText) = doc.evaluateExternalChange() {
            #expect(abs(d.timeIntervalSince(t5)) < 0.001)
            #expect(diskText == localEdit)
        } else {
            Issue.record("Expected matchesLocalContent when external file matches dirty buffer")
        }

        // 6. Exact UTF-8 code-unit comparison distinguishes CRLF vs LF and NFD vs NFC
        #expect(!MarsDocument.contentsMatch("a\r\nb", "a\nb"))
        #expect(!MarsDocument.contentsMatch("e\u{0301}", "\u{00E9}"))
        #expect(MarsDocument.contentsMatch("café\n", "café\n"))
    }

    // MARK: - Active-Line Highlight 2D Coverage Helper

    @Test("MarsRectCoverage detects stale lines, missing bottom/left slivers, and coalesces steady-state edits")
    func rectCoverageTests() {
        let line16 = CGRect(x: 0, y: 155, width: 800, height: 20)
        let line17 = CGRect(x: 0, y: 175, width: 800, height: 20)

        // 1. Stale previous line (double-line bug) is reported outside active line
        var drawn: [CGRect] = [line16, line17]
        let stale = MarsRectCoverage.subtract([line17], from: drawn)
        #expect(stale == [line16])

        // 2. Partial bottom sliver (only 2.5pt overlap drawn on line 16) reports top 17.5pt missing
        let bottomSliver = CGRect(x: 0, y: 172.5, width: 800, height: 2.5)
        let missingTop = MarsRectCoverage.subtract([bottomSliver], from: [line16])
        #expect(missingTop == [CGRect(x: 0, y: 155, width: 800, height: 17.5)])

        // 3. Typing inside textContainer (x = 5..800) leaves left 5pt inset missing until healed
        let bodyOnly = CGRect(x: 5, y: 155, width: 795, height: 20)
        let missingLeft = MarsRectCoverage.subtract([bottomSliver, bodyOnly], from: [line16])
        #expect(missingLeft == [CGRect(x: 0, y: 155, width: 5, height: 17.5)])

        // 4. Steady-state edit on an already-painted line clears x=5..800 and repaints it -> coalesces back to 1 rect
        drawn = [line16]
        drawn = MarsRectCoverage.subtract([bodyOnly], from: drawn)
        #expect(drawn == [CGRect(x: 0, y: 155, width: 5, height: 20)])
        MarsRectCoverage.insertCoalesced(bodyOnly, into: &drawn)
        #expect(drawn == [line16])
        #expect(MarsRectCoverage.subtract(drawn, from: [line16]).isEmpty)
        #expect(MarsRectCoverage.subtract([line16], from: drawn).isEmpty)

        // 5. Vertical adjacent strips coalesce back into a single band
        var vertical: [CGRect] = [bottomSliver]
        MarsRectCoverage.insertCoalesced(CGRect(x: 0, y: 155, width: 800, height: 17.5), into: &vertical)
        #expect(vertical == [line16])
    }

    // MARK: - Beginner CS40A Contextual Tips Tracker

    @Test("MarsBeginnerTipsTracker caps shows at 3 per tip, disables cleanly, and resets on re-enable/restart")
    func beginnerTipsTrackerTests() {
        var tracker = MarsBeginnerTipsTracker()
        #expect(tracker.isEnabled == true)
        #expect(tracker.maxShowsPerTip == 3)

        // Shows up to 3 times per tip independently
        #expect(tracker.recordTrigger(for: .afterProgramRun) == 1)
        #expect(tracker.recordTrigger(for: .afterProgramRun) == 2)
        #expect(tracker.recordTrigger(for: .afterProgramRun) == 3)
        #expect(tracker.recordTrigger(for: .afterProgramRun) == nil)
        #expect(tracker.remainingShows(for: .afterProgramRun) == 0)

        #expect(tracker.recordTrigger(for: .editorBasics) == 1)
        #expect(tracker.remainingShows(for: .editorBasics) == 2)

        // Disabling suppresses all tips
        tracker.disableAll()
        #expect(tracker.isEnabled == false)
        #expect(tracker.recordTrigger(for: .editorBasics) == nil)
        #expect(tracker.recordTrigger(for: .readyToRun) == nil)

        // Re-enabling via Help toggle resets exhausted tips while keeping partially-seen tips intact
        tracker.setEnabled(true, resetIfExhausted: true)
        #expect(tracker.isEnabled == true)
        #expect(tracker.shownCount(for: .afterProgramRun) == 0)
        #expect(tracker.shownCount(for: .editorBasics) == 1)
        #expect(tracker.recordTrigger(for: .afterProgramRun) == 1)

        // Restart Tutorial & Bring Back Tips resets every tip count to 0 and enables tips
        tracker.disableAll()
        tracker.resetAllAndEnable()
        #expect(tracker.isEnabled == true)
        for tip in MarsBeginnerTip.allCases {
            #expect(tracker.shownCount(for: tip) == 0)
            #expect(tracker.remainingShows(for: tip) == 3)
        }
    }

    // MARK: - CoalescingEventRelay & Infinite-Loop Stop Resilience

    @Test("CoalescingEventRelay merges runIO bursts, caps UTF-8 tail safely, drops pre-clear output, and preserves runFinished order")
    func coalescingEventRelayTests() async {
        let relay = CoalescingEventRelay(maxCoalescedRunIOBytes: 1024, maxCoalescedMMIOChars: 256)

        // 1. Consecutive runIO events coalesce into a single event, and clearRunIO drops preceding runIO
        relay.enqueue(.runIO("stale-1"))
        relay.enqueue(.runIO("stale-2"))
        relay.enqueue(.clearRunIO)
        relay.enqueue(.runIO("hello "))
        relay.enqueue(.runIO("world"))

        // 2. Oversized multi-byte runIO burst caps cleanly at UTF-8 character boundary
        let emojiChunk = String(repeating: "🚀", count: 400) // 1600 UTF-8 bytes > 1024 cap
        relay.enqueue(.runIO(emojiChunk))

        // 3. Consecutive runProgress and mmioDisplay coalesce in-place
        relay.enqueue(.runProgress(totalInstructions: 100, runId: 1))
        relay.enqueue(.runProgress(totalInstructions: 999, runId: 1))
        relay.enqueue(.mmioDisplay(text: "A", clear: false))
        relay.enqueue(.mmioDisplay(text: "BC", clear: false))

        // 4. Lifecycle event arrives strictly after coalesced output
        relay.enqueue(.runFinished(
            done: false,
            reason: "STOPPED",
            errorMessage: nil,
            state: ExecutionStateSnapshot(),
            textSegment: nil,
            exitCode: 0,
            runId: 1
        ))
        relay.finish(discardQueued: false)

        var received: [MarsBackendEvent] = []
        for await ev in relay.makeStream() {
            received.append(ev)
        }

        #expect(received.count == 5)
        if case .clearRunIO = received[0] {} else { Issue.record("Expected .clearRunIO first") }
        if case .runIO(let text) = received[1] {
            #expect(text.utf8.count <= 1024)
            #expect(text.hasSuffix("🚀"))
        } else {
            Issue.record("Expected coalesced .runIO second")
        }
        if case .runProgress(let total, let rid) = received[2] {
            #expect(total == 999)
            #expect(rid == 1)
        } else {
            Issue.record("Expected coalesced .runProgress third")
        }
        if case .mmioDisplay(let text, let clear) = received[3] {
            #expect(text == "ABC" && clear == false)
        } else {
            Issue.record("Expected coalesced .mmioDisplay fourth")
        }
        if case .runFinished(_, let reason, _, _, _, _, let rid) = received[4] {
            #expect(reason == "STOPPED" && rid == 1)
        } else {
            Issue.record("Expected .runFinished fifth")
        }
    }

    @Test("MarsEngineClient stops an infinite print loop promptly without head-of-line blocking")
    func engineClientStopsInfinitePrintLoopTests() async throws {
        guard let _ = try? MarsEngineClient.locateBackendJar(),
              let _ = try? MarsEngineClient.locateJavaBinary() else {
            return
        }

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MarsStopLoopTest_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let asmURL = dir.appendingPathComponent("infinite_print.asm")
        let asmCode = """
        .data
        msg1: .asciiz "Number: "
        .text
        main:
            addi $t0, $zero, 10
        fact1:
            li $v0, 4
            la $a0, msg1
            syscall
            li $v0, 1
            move $a0, $t0
            syscall
            li $t1, 1
            sub $t0, $t0, $t1
            j fact1
        """
        try asmCode.write(to: asmURL, atomically: true, encoding: .utf8)

        let client = MarsEngineClient()
        let stream = try await client.start()
        defer { Task { await client.stopProcess() } }

        var iterator = stream.makeAsyncIterator()
        // Wait for ready event
        var sawReady = false
        while let ev = await iterator.next() {
            if case .ready = ev {
                sawReady = true
                break
            }
        }
        #expect(sawReady)

        let asmRes = try await client.call("assemble", params: SendableJSON(["filePath": asmURL.path]))
        #expect((asmRes["success"] as? Bool) == true)

        let runRes = try await client.call("run", params: SendableJSON(["speed": 40.0]))
        #expect((runRes["started"] as? Bool) == true)

        // Let the infinite print loop flood for 0.45s WITHOUT draining the event stream
        try await Task.sleep(nanoseconds: 450_000_000)

        let t0 = Date()
        let stopRes = try await client.call("stop")
        #expect((stopRes["stopped"] as? Bool) == true)
        #expect((stopRes["wasRunning"] as? Bool) == true)

        var sawStopped = false
        var finalInst = 0
        while let ev = await iterator.next() {
            if case .runFinished(let done, let reason, let errMsg, let state, _, _, _) = ev {
                #expect(done == false)
                #expect(reason == "STOPPED")
                #expect(errMsg == nil)
                #expect(state.running == false)
                finalInst = state.telemetry.totalInstructions
                sawStopped = true
                break
            }
        }
        let elapsed = Date().timeIntervalSince(t0)
        #expect(sawStopped)
        #expect(finalInst > 100)
        #expect(elapsed < 2.0, "Stop took too long: \(elapsed)s")

        await client.stopProcess()
    }
}
