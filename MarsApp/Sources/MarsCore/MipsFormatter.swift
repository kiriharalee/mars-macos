import Foundation

// MARK: - Formatting Options & Result

public struct MipsFormatOptions: Equatable, Sendable {
    public var indentWidth: Int
    public var minOpcodeWidth: Int
    public var maxOpcodeWidth: Int
    public var maxDataLabelWidth: Int
    public var minCommentColumn: Int
    public var maxTextCommentColumn: Int
    public var maxDataCommentColumn: Int
    public var splitTextLabelLines: Bool
    public var blankLineAfterSyscall: Bool

    public init(
        indentWidth: Int = 4,
        minOpcodeWidth: Int = 4,
        maxOpcodeWidth: Int = 8,
        maxDataLabelWidth: Int = 22,
        minCommentColumn: Int = 28,
        maxTextCommentColumn: Int = 44,
        maxDataCommentColumn: Int = 52,
        splitTextLabelLines: Bool = true,
        blankLineAfterSyscall: Bool = true
    ) {
        self.indentWidth = max(1, min(16, indentWidth))
        self.minOpcodeWidth = max(1, minOpcodeWidth)
        self.maxOpcodeWidth = max(self.minOpcodeWidth, maxOpcodeWidth)
        self.maxDataLabelWidth = max(4, maxDataLabelWidth)
        self.minCommentColumn = max(12, minCommentColumn)
        self.maxTextCommentColumn = max(self.minCommentColumn, maxTextCommentColumn)
        self.maxDataCommentColumn = max(self.minCommentColumn, maxDataCommentColumn)
        self.splitTextLabelLines = splitTextLabelLines
        self.blankLineAfterSyscall = blankLineAfterSyscall
    }
}

public struct MipsFormatResult: Equatable, Sendable {
    /// Formatted MIPS source text.
    public let formatted: String
    /// Whether formatting altered the input text (exact byte comparison).
    public let didChange: Bool
    /// 1-based line mapping: `lineMap[originalLine - 1]` gives the primary 1-based line
    /// number in `formatted` (for split `label: instr` lines, points to the instruction line).
    public let lineMap: [Int]
    /// 1-based line mapping pointing to the first line emitted from each original line
    /// (for split `label: instr` lines, points to the label line).
    public let firstLineMap: [Int]

    public init(formatted: String, didChange: Bool, lineMap: [Int], firstLineMap: [Int]) {
        self.formatted = formatted
        self.didChange = didChange
        self.lineMap = lineMap
        self.firstLineMap = firstLineMap
    }

    /// Maps a 1-based original line to its formatted 1-based line number.
    public func mappedLine(for originalLine: Int, preferFirst: Bool = false) -> Int {
        let map = preferFirst ? firstLineMap : lineMap
        guard !map.isEmpty else { return 1 }
        let idx = max(0, min(originalLine - 1, map.count - 1))
        return map[idx]
    }
}

// MARK: - Semantics-Preserving MARS 4.5 MIPS Formatter

public enum MipsFormatter {

    // Official MARS 4.5 directives (mars/assembler/Directives.java)
    private static let sectionDirectives: Set<String> = [
        ".data", ".text", ".kdata", ".ktext"
    ]
    private static let dataSectionDirectives: Set<String> = [
        ".data", ".kdata"
    ]
    private static let storageDirectives: Set<String> = [
        ".word", ".half", ".byte", ".ascii", ".asciiz", ".float", ".double", ".space", ".align"
    ]
    private static let continuableStorageDirectives: Set<String> = [
        ".word", ".half", ".byte", ".ascii", ".asciiz", ".float", ".double"
    ]
    private static let allKnownDirectives: Set<String> = [
        ".data", ".text", ".kdata", ".ktext",
        ".word", ".half", ".byte", ".ascii", ".asciiz", ".float", ".double", ".space", ".align",
        ".extern", ".globl", ".set", ".eqv", ".macro", ".end_macro", ".include"
    ]
    private static let spaceSeparatedDirectives: Set<String> = [
        ".extern", ".set", ".include"
    ]
    private static let unconditionalTransferOps: Set<String> = [
        "j", "jr", "b", "eret"
    ]
    private static let syscallReturnRegisters: Set<String> = [
        "$v0", "$v1", "$2", "$3", "$f0", "$f1"
    ]
    private static let writeDestFirstOps: Set<String> = [
        "add", "addu", "addi", "addiu", "sub", "subu", "subi", "and", "andi", "or", "ori",
        "xor", "xori", "nor", "slt", "sltu", "slti", "sltiu", "sll", "srl", "sra",
        "sllv", "srlv", "srav", "mul", "mulo", "mulou", "rem", "remu", "abs", "neg",
        "negu", "not", "li", "la", "lui", "move", "lw", "lh", "lhu", "lb", "lbu",
        "mfhi", "mflo", "mfc0", "mfc1", "mfc1.d", "lwc1", "ldc1", "l.s", "l.d",
        "seq", "sge", "sgeu", "sgt", "sgtu", "sle", "sleu", "sne",
        "ror", "rol", "ulw", "ulh", "ulhu", "lwl", "lwr", "ll",
        "add.s", "add.d", "sub.s", "sub.d", "mul.s", "mul.d", "div.s", "div.d",
        "mov.s", "mov.d", "neg.s", "neg.d", "abs.s", "abs.d", "sqrt.s", "sqrt.d",
        "cvt.s.d", "cvt.d.s", "cvt.s.w", "cvt.w.s", "cvt.d.w", "cvt.w.d",
        "floor.w.s", "floor.w.d", "ceil.w.s", "ceil.w.d",
        "round.w.s", "round.w.d", "trunc.w.s", "trunc.w.d"
    ]
    private static let cp0NamedRegisters: Set<String> = [
        "$vaddr", "$status", "$cause", "$epc"
    ]
    private static let commentNoSpaceAfterChars: Set<Character> = [
        " ", "\t", "#", "=", "-", "*", "_", "~", "!", "/", "+", "|", ":", ">"
    ]

    // MARK: - Public API

    public static func format(_ source: String, options: MipsFormatOptions = MipsFormatOptions()) -> String {
        formatWithMetadata(source, options: options).formatted
    }

    public static func formatWithMetadata(
        _ source: String,
        options: MipsFormatOptions = MipsFormatOptions()
    ) -> MipsFormatResult {
        let normalized = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        let hadTrailingNewline = normalized.hasSuffix("\n")
        var rawLines = normalized.components(separatedBy: "\n")
        if hadTrailingNewline && rawLines.last == "" {
            rawLines.removeLast()
        }
        let originalLineCount = max(1, rawLines.count)

        if rawLines.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
            let formatted = ""
            let map = Array(repeating: 1, count: originalLineCount)
            return MipsFormatResult(
                formatted: formatted,
                didChange: !source.utf8.elementsEqual(formatted.utf8),
                lineMap: map,
                firstLineMap: map
            )
        }

        // Step 1: Parse every raw line into structured logical entries (splitting text `label: instr` when safe).
        let parsed = parseLines(rawLines, options: options)

        // Step 2: Assign logical indentation level to standalone comments & resolve vertical blank-line spacing.
        let spaced = organizeStructureAndSpacing(parsed, options: options)

        // Step 3: Render aligned columns (data tables, .eqv blocks, instruction opcodes, inline comments).
        let rendered = renderAligned(spaced, options: options)

        // Step 4: Join output and construct original -> formatted line maps.
        var output = rendered.map(\.text).joined(separator: "\n")
        if hadTrailingNewline && !output.isEmpty {
            output.append("\n")
        }

        let (lineMap, firstLineMap) = buildLineMaps(
            rendered: rendered,
            originalLineCount: originalLineCount
        )

        return MipsFormatResult(
            formatted: output,
            didChange: !source.utf8.elementsEqual(output.utf8),
            lineMap: lineMap,
            firstLineMap: firstLineMap
        )
    }

    // MARK: - Internal Lexer

    private enum TokenKind: Equatable {
        case word        // identifier, opcode, directive, register, number, %param
        case string      // "..."
        case charLiteral // '...'
        case colon       // :
        case leftParen   // (
        case rightParen  // )
        case plus        // binary +
        case minus       // binary -
        case comma       // ,
    }

    private struct Token {
        let kind: TokenKind
        let text: String
        let startIndex: String.Index
        let endIndex: String.Index
        let hadLeadingWhitespace: Bool
        let hadLeadingComma: Bool
    }

    private struct LexedLine {
        let tokens: [Token]
        let comment: String?
        let hasAnomaly: Bool
    }

    private static func isKnownRegister(_ text: String) -> Bool {
        MipsStaticAnalyzer.validRegisters.contains(text) || cp0NamedRegisters.contains(text)
    }

    private static func isValidLabelName(_ text: String) -> Bool {
        guard let first = text.first else { return false }
        let validFirst = (first >= "A" && first <= "Z")
            || (first >= "a" && first <= "z")
            || first == "_"
        guard validFirst else { return false }
        for ch in text.dropFirst() {
            let ok = (ch >= "A" && ch <= "Z")
                || (ch >= "a" && ch <= "z")
                || (ch >= "0" && ch <= "9")
                || ch == "_" || ch == "." || ch == "$"
            if !ok { return false }
        }
        return true
    }

    private static func isMacroParam(_ text: String) -> Bool {
        text.count > 1 && text.hasPrefix("%")
    }

    private static func isAsciiDigit(_ c: Character) -> Bool {
        c >= "0" && c <= "9"
    }

    private static func isIdentifierTokenForSign(_ token: Token) -> Bool {
        guard token.kind == .word else { return false }
        let t = token.text
        if t.hasPrefix("$") || t.hasPrefix(".") || t.hasPrefix("%") { return false }
        return isValidLabelName(t)
    }

    private static func lexLine(_ line: String) -> LexedLine {
        var tokens: [Token] = []
        var comment: String? = nil
        var hasAnomaly = false

        var idx = line.startIndex
        let end = line.endIndex
        var pendingWS = false
        var pendingComma = false

        func peek(_ offset: Int = 1) -> Character? {
            var cur = idx
            for _ in 0..<offset {
                guard cur < end else { return nil }
                cur = line.index(after: cur)
            }
            return cur < end ? line[cur] : nil
        }

        while idx < end {
            let c = line[idx]

            if c == " " || c == "\t" {
                pendingWS = true
                idx = line.index(after: idx)
                continue
            }

            if c == "," {
                let next = line.index(after: idx)
                tokens.append(Token(
                    kind: .comma,
                    text: ",",
                    startIndex: idx,
                    endIndex: next,
                    hadLeadingWhitespace: pendingWS,
                    hadLeadingComma: pendingComma
                ))
                pendingWS = false
                pendingComma = true
                idx = next
                continue
            }

            if c == "#" {
                comment = normalizeComment(String(line[idx..<end]))
                break
            }

            if c == "\"" {
                let start = idx
                idx = line.index(after: idx)
                var escaped = false
                var closed = false
                while idx < end {
                    let sc = line[idx]
                    idx = line.index(after: idx)
                    if escaped {
                        escaped = false
                        continue
                    }
                    if sc == "\\" {
                        escaped = true
                        continue
                    }
                    if sc == "\"" {
                        closed = true
                        break
                    }
                }
                if !closed {
                    hasAnomaly = true
                    break
                }
                tokens.append(Token(
                    kind: .string,
                    text: String(line[start..<idx]),
                    startIndex: start,
                    endIndex: idx,
                    hadLeadingWhitespace: pendingWS,
                    hadLeadingComma: pendingComma
                ))
                pendingWS = false
                pendingComma = false
                continue
            }

            if c == "'" {
                let start = idx
                idx = line.index(after: idx)
                var escaped = false
                var closed = false
                var bodyCount = 0
                while idx < end {
                    let sc = line[idx]
                    idx = line.index(after: idx)
                    if escaped {
                        escaped = false
                        bodyCount += 1
                        continue
                    }
                    if sc == "\\" {
                        escaped = true
                        continue
                    }
                    if sc == "'" && bodyCount >= 1 {
                        closed = true
                        break
                    }
                    if sc == "'" && bodyCount == 0 {
                        // Empty '' char literal (malformed in MARS)
                        hasAnomaly = true
                        break
                    }
                    bodyCount += 1
                    if bodyCount > 4 {
                        // Unclosed single quote
                        hasAnomaly = true
                        break
                    }
                }
                if !closed || hasAnomaly {
                    hasAnomaly = true
                    break
                }
                tokens.append(Token(
                    kind: .charLiteral,
                    text: String(line[start..<idx]),
                    startIndex: start,
                    endIndex: idx,
                    hadLeadingWhitespace: pendingWS,
                    hadLeadingComma: pendingComma
                ))
                pendingWS = false
                pendingComma = false
                continue
            }

            if c == ":" || c == "(" || c == ")" {
                let next = line.index(after: idx)
                let kind: TokenKind = (c == ":") ? .colon : (c == "(" ? .leftParen : .rightParen)
                tokens.append(Token(
                    kind: kind,
                    text: String(c),
                    startIndex: idx,
                    endIndex: next,
                    hadLeadingWhitespace: pendingWS,
                    hadLeadingComma: pendingComma
                ))
                pendingWS = false
                pendingComma = false
                idx = next
                continue
            }

            if c == "+" || c == "-" {
                let nextChar = peek(1)
                let lastNonComma = tokens.last(where: { $0.kind != .comma })
                let immediatelyBeforeDigit = nextChar.map(isAsciiDigit) ?? false
                // Match MARS Tokenizer unary sign rules, plus recognize `IDENT -4` (whitespace before `-`,
                // digit immediately after `-`) as unary `-4` when preceded by whitespace or comma.
                let isUnary: Bool
                if immediatelyBeforeDigit {
                    if pendingComma || lastNonComma == nil {
                        isUnary = true
                    } else if let prev = lastNonComma {
                        if prev.kind == .word && !isIdentifierTokenForSign(prev) {
                            isUnary = true
                        } else if prev.kind == .colon || prev.kind == .leftParen {
                            isUnary = true
                        } else if isIdentifierTokenForSign(prev) && pendingWS {
                            // `addi $t0 MY_REG -4` (space before `-`, no space before `4`) vs `arr-4` / `arr - 4`
                            isUnary = true
                        } else {
                            isUnary = false
                        }
                    } else {
                        isUnary = false
                    }
                } else {
                    isUnary = false
                }

                if !isUnary {
                    let next = line.index(after: idx)
                    tokens.append(Token(
                        kind: c == "+" ? .plus : .minus,
                        text: String(c),
                        startIndex: idx,
                        endIndex: next,
                        hadLeadingWhitespace: pendingWS,
                        hadLeadingComma: pendingComma
                    ))
                    pendingWS = false
                    pendingComma = false
                    idx = next
                    continue
                }
                // Unary sign falls through to scan the attached numeric token.
            }

            // General word / number / register / directive / macro parameter
            let start = idx
            if c == "+" || c == "-" {
                idx = line.index(after: idx)
            }
            while idx < end {
                let wc = line[idx]
                if wc == " " || wc == "\t" || wc == "," || wc == "#"
                    || wc == ":" || wc == "(" || wc == ")" || wc == "\"" || wc == "'" {
                    break
                }
                if wc == "+" || wc == "-" {
                    // Allow signed exponent in scientific-notation floats like `1.2e-5` or `3E+4`
                    if idx > start {
                        let prevChar = line[line.index(before: idx)]
                        let nextChar = peek(1)
                        if (prevChar == "e" || prevChar == "E"),
                           let nc = nextChar, isAsciiDigit(nc) {
                            idx = line.index(after: idx)
                            continue
                        }
                    }
                    break
                }
                idx = line.index(after: idx)
            }
            tokens.append(Token(
                kind: .word,
                text: String(line[start..<idx]),
                startIndex: start,
                endIndex: idx,
                hadLeadingWhitespace: pendingWS,
                hadLeadingComma: pendingComma
            ))
            pendingWS = false
            pendingComma = false
        }

        return LexedLine(tokens: tokens, comment: comment, hasAnomaly: hasAnomaly)
    }

    private static func normalizeComment(_ raw: String) -> String {
        let trimmedEnd = trimTrailingHorizontalWhitespace(raw)
        guard trimmedEnd.hasPrefix("#"), trimmedEnd.count > 1 else {
            return trimmedEnd
        }
        let secondIdx = trimmedEnd.index(after: trimmedEnd.startIndex)
        let secondChar = trimmedEnd[secondIdx]
        if commentNoSpaceAfterChars.contains(secondChar) {
            return trimmedEnd
        }
        return "# " + trimmedEnd[secondIdx...]
    }

    private static func trimTrailingHorizontalWhitespace(_ s: String) -> String {
        var end = s.endIndex
        while end > s.startIndex {
            let prev = s.index(before: end)
            let ch = s[prev]
            if ch == " " || ch == "\t" {
                end = prev
            } else {
                break
            }
        }
        return String(s[..<end])
    }

    // MARK: - Parsed Logical Line Model

    private enum Segment {
        case none
        case data
        case text
    }

    private enum ItemKind {
        case blank
        case raw(text: String)
        case comment(text: String)
        case sectionDirective(directive: String, address: String?)
        case macroStart(header: String)
        case macroEnd(directive: String)
        case eqvDirective(labelsPrefix: String?, directive: String, symbolWithOptionalComma: String, rawExpression: String)
        case metaDirective(labelsPrefix: String?, text: String) // .globl, .extern, .include, .set
        case label(name: String)
        case dataDirective(labelsPrefix: String?, directive: String, operands: String, isContinuable: Bool)
        case instruction(opcode: String, operands: String, isParenMacroCall: Bool, rawOperands: [String])
    }

    private struct ParsedItem {
        let sourceLine: Int? // 1-based original line (nil for inserted blank lines)
        let kind: ItemKind
        let comment: String?
        let segment: Segment
        let inMacro: Bool
        var commentIndented: Bool = false
        var dataContinuationKind: DataContinuationKind = .none
    }

    private enum DataContinuationKind {
        case none
        case underStandaloneLabel
        case underLabeledBlock
    }

    // MARK: - Step 1: Line Parsing

    private static func parseLines(_ rawLines: [String], options: MipsFormatOptions) -> [ParsedItem] {
        var items: [ParsedItem] = []
        items.reserveCapacity(rawLines.count + 16)

        var outerSegment: Segment = .none
        var currentSegment: Segment = .none
        var inMacro = false

        for (zeroIdx, rawLine) in rawLines.enumerated() {
            let lineNum = zeroIdx + 1
            let trimmedRight = trimTrailingHorizontalWhitespace(rawLine)
            let trimmed = trimmedRight.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                items.append(ParsedItem(
                    sourceLine: lineNum,
                    kind: .blank,
                    comment: nil,
                    segment: currentSegment,
                    inMacro: inMacro
                ))
                continue
            }

            let lexed = lexLine(trimmedRight)
            if lexed.hasAnomaly {
                items.append(ParsedItem(
                    sourceLine: lineNum,
                    kind: .raw(text: trimmedRight),
                    comment: nil,
                    segment: currentSegment,
                    inMacro: inMacro
                ))
                continue
            }

            // Comment-only line
            let nonCommaTokens = lexed.tokens.filter { $0.kind != .comma }
            if nonCommaTokens.isEmpty {
                if let comment = lexed.comment {
                    items.append(ParsedItem(
                        sourceLine: lineNum,
                        kind: .comment(text: comment),
                        comment: nil,
                        segment: currentSegment,
                        inMacro: inMacro
                    ))
                } else {
                    // Only stray commas (malformed) — keep raw so nothing disappears unexpectedly
                    items.append(ParsedItem(
                        sourceLine: lineNum,
                        kind: .raw(text: trimmedRight),
                        comment: nil,
                        segment: currentSegment,
                        inMacro: inMacro
                    ))
                }
                continue
            }

            // Extract leading label(s): `ident :`
            var tokenCursor = 0
            let allTokens = lexed.tokens
            var labels: [String] = []
            while tokenCursor < allTokens.count {
                // Find next non-comma
                if allTokens[tokenCursor].kind == .comma {
                    break
                }
                if tokenCursor + 1 < allTokens.count,
                   allTokens[tokenCursor].kind == .word,
                   allTokens[tokenCursor + 1].kind == .colon,
                   (isValidLabelName(allTokens[tokenCursor].text) || (inMacro && isMacroParam(allTokens[tokenCursor].text))) {
                    labels.append(allTokens[tokenCursor].text)
                    tokenCursor += 2
                    continue
                }
                break
            }

            // Skip any stray commas directly after a label colon (e.g. `lbl:, li $t0, 1`)
            while tokenCursor < allTokens.count && allTokens[tokenCursor].kind == .comma {
                tokenCursor += 1
            }

            let remainder = Array(allTokens[tokenCursor...])
            let remainderNonComma = remainder.filter { $0.kind != .comma }

            // Standalone label line (possibly chained: `a: b:`)
            if remainderNonComma.isEmpty {
                for (lIdx, lbl) in labels.enumerated() {
                    let isLast = (lIdx == labels.count - 1)
                    items.append(ParsedItem(
                        sourceLine: lineNum,
                        kind: .label(name: lbl),
                        comment: isLast ? lexed.comment : nil,
                        segment: currentSegment,
                        inMacro: inMacro
                    ))
                }
                continue
            }

            guard let head = remainder.first, head.kind == .word else {
                // Unusual leading token like `(` or `+` — preserve raw safely
                items.append(ParsedItem(
                    sourceLine: lineNum,
                    kind: .raw(text: trimmedRight),
                    comment: nil,
                    segment: currentSegment,
                    inMacro: inMacro
                ))
                continue
            }

            let headLower = head.text.lowercased()
            let afterHead = Array(remainder.dropFirst())
            let labelsPrefix: String? = labels.isEmpty ? nil : labels.map { "\($0):" }.joined(separator: " ")

            // 1. Section directive: .data, .text, .kdata, .ktext
            if sectionDirectives.contains(headLower) {
                for lbl in labels {
                    items.append(ParsedItem(
                        sourceLine: lineNum,
                        kind: .label(name: lbl),
                        comment: nil,
                        segment: currentSegment,
                        inMacro: inMacro
                    ))
                }
                let newSeg: Segment = dataSectionDirectives.contains(headLower) ? .data : .text
                currentSegment = newSeg
                if !inMacro {
                    outerSegment = newSeg
                }
                let args = afterHead.filter { $0.kind != .comma }.map(\.text)
                let address: String? = args.isEmpty ? nil : args.joined(separator: " ")
                items.append(ParsedItem(
                    sourceLine: lineNum,
                    kind: .sectionDirective(directive: head.text, address: address),
                    comment: lexed.comment,
                    segment: currentSegment,
                    inMacro: inMacro
                ))
                continue
            }

            // 2. .macro / .end_macro
            if headLower == ".macro" {
                for lbl in labels {
                    items.append(ParsedItem(
                        sourceLine: lineNum,
                        kind: .label(name: lbl),
                        comment: nil,
                        segment: currentSegment,
                        inMacro: inMacro
                    ))
                }
                let header = formatMacroHeader(directive: head.text, rest: afterHead)
                if !inMacro {
                    outerSegment = currentSegment
                }
                items.append(ParsedItem(
                    sourceLine: lineNum,
                    kind: .macroStart(header: header),
                    comment: lexed.comment,
                    segment: currentSegment,
                    inMacro: false
                ))
                inMacro = true
                currentSegment = .text
                continue
            }

            if headLower == ".end_macro" {
                for lbl in labels {
                    items.append(ParsedItem(
                        sourceLine: lineNum,
                        kind: .label(name: lbl),
                        comment: nil,
                        segment: currentSegment,
                        inMacro: inMacro
                    ))
                }
                inMacro = false
                currentSegment = outerSegment
                items.append(ParsedItem(
                    sourceLine: lineNum,
                    kind: .macroEnd(directive: head.text),
                    comment: lexed.comment,
                    segment: currentSegment,
                    inMacro: false
                ))
                continue
            }

            // 3. .eqv — preserve expression substring 100% verbatim per MARS Tokenizer.java:488-490
            if headLower == ".eqv" {
                let nonCommas = afterHead.filter { $0.kind != .comma }
                if nonCommas.count >= 2 {
                    let symToken = nonCommas[0]
                    let firstExprToken = nonCommas[1]
                    let lastExprToken = nonCommas[nonCommas.count - 1]
                    // Preserve optional comma immediately after symbol if author wrote one
                    let symIdxInAfter = afterHead.firstIndex(where: { $0.startIndex == symToken.startIndex })
                    let hasCommaAfterSym: Bool = {
                        guard let si = symIdxInAfter, si + 1 < afterHead.count else { return false }
                        return afterHead[si + 1].kind == .comma
                    }()
                    let symText = hasCommaAfterSym ? "\(symToken.text)," : symToken.text
                    let rawExpr = String(trimmedRight[firstExprToken.startIndex..<lastExprToken.endIndex])
                    items.append(ParsedItem(
                        sourceLine: lineNum,
                        kind: .eqvDirective(
                            labelsPrefix: labelsPrefix,
                            directive: head.text,
                            symbolWithOptionalComma: symText,
                            rawExpression: rawExpr
                        ),
                        comment: lexed.comment,
                        segment: currentSegment,
                        inMacro: inMacro
                    ))
                } else {
                    // Malformed / incomplete .eqv — keep code intact cleanly
                    items.append(ParsedItem(
                        sourceLine: lineNum,
                        kind: .raw(text: trimmedRight),
                        comment: nil,
                        segment: currentSegment,
                        inMacro: inMacro
                    ))
                }
                continue
            }

            // 4. Meta directives: .globl, .extern, .include, .set
            if headLower == ".globl" {
                let syms = formatOperandList(afterHead)
                let text = syms.isEmpty ? head.text : "\(head.text) \(syms.joined(separator: ", "))"
                items.append(ParsedItem(
                    sourceLine: lineNum,
                    kind: .metaDirective(labelsPrefix: labelsPrefix, text: text),
                    comment: lexed.comment,
                    segment: currentSegment,
                    inMacro: inMacro
                ))
                continue
            }

            if spaceSeparatedDirectives.contains(headLower) {
                let hadComma = afterHead.contains(where: { $0.kind == .comma })
                let args = formatOperandList(afterHead)
                let sep = (headLower == ".extern" && hadComma) ? ", " : " "
                let text = args.isEmpty ? head.text : "\(head.text) \(args.joined(separator: sep))"
                items.append(ParsedItem(
                    sourceLine: lineNum,
                    kind: .metaDirective(labelsPrefix: labelsPrefix, text: text),
                    comment: lexed.comment,
                    segment: currentSegment,
                    inMacro: inMacro
                ))
                continue
            }

            // 5. Data storage / alignment directives (.word, .asciiz, .byte, .space, .align, ...)
            // CRITICAL: NEVER split a leading label off a data directive, because MARS auto-aligns
            // before recording a same-line label (`x: .word 1`), unlike a separate-line label (`x:\n.word 1`).
            if storageDirectives.contains(headLower) {
                let ops = formatOperandList(afterHead)
                items.append(ParsedItem(
                    sourceLine: lineNum,
                    kind: .dataDirective(
                        labelsPrefix: labelsPrefix,
                        directive: head.text,
                        operands: ops.joined(separator: ", "),
                        isContinuable: continuableStorageDirectives.contains(headLower)
                    ),
                    comment: lexed.comment,
                    segment: currentSegment,
                    inMacro: inMacro
                ))
                continue
            }

            // 6. Unknown dot-directive (e.g. half-typed `.asciiz`) — keep attached safely
            if head.text.hasPrefix(".") && !allKnownDirectives.contains(headLower) {
                let ops = formatOperandList(afterHead)
                items.append(ParsedItem(
                    sourceLine: lineNum,
                    kind: .dataDirective(
                        labelsPrefix: labelsPrefix,
                        directive: head.text,
                        operands: ops.joined(separator: ", "),
                        isContinuable: false
                    ),
                    comment: lexed.comment,
                    segment: currentSegment,
                    inMacro: inMacro
                ))
                continue
            }

            // 7. Instruction or macro invocation
            if options.splitTextLabelLines && !labels.isEmpty {
                for lbl in labels {
                    items.append(ParsedItem(
                        sourceLine: lineNum,
                        kind: .label(name: lbl),
                        comment: nil,
                        segment: currentSegment,
                        inMacro: inMacro
                    ))
                }
            }

            // Strip any stray leading comma right after opcode (e.g. SPIM's `lw,$t0,label`)
            var opTokens = afterHead
            while opTokens.first?.kind == .comma {
                opTokens.removeFirst()
            }

            if isParenthesizedCall(opTokens) {
                let inner = Array(opTokens.dropFirst().dropLast())
                let args = formatOperandList(inner)
                let callText = "\(head.text)(\(args.joined(separator: ", ")))"
                items.append(ParsedItem(
                    sourceLine: lineNum,
                    kind: .instruction(
                        opcode: (!options.splitTextLabelLines && labelsPrefix != nil) ? "\(labelsPrefix!) \(callText)" : callText,
                        operands: "",
                        isParenMacroCall: true,
                        rawOperands: args
                    ),
                    comment: lexed.comment,
                    segment: currentSegment,
                    inMacro: inMacro
                ))
            } else {
                let ops = formatOperandList(opTokens)
                let opPrefix = (!options.splitTextLabelLines && labelsPrefix != nil) ? "\(labelsPrefix!) \(head.text)" : head.text
                items.append(ParsedItem(
                    sourceLine: lineNum,
                    kind: .instruction(
                        opcode: opPrefix,
                        operands: ops.joined(separator: ", "),
                        isParenMacroCall: false,
                        rawOperands: ops
                    ),
                    comment: lexed.comment,
                    segment: currentSegment,
                    inMacro: inMacro
                ))
            }
        }

        return items
    }

    /// Checks whether `tokens` consists of a single balanced `(...)` wrapping the entire argument list
    /// (e.g., `print_int($t0, $t1)` or `done()`).
    private static func isParenthesizedCall(_ tokens: [Token]) -> Bool {
        guard tokens.count >= 2,
              tokens.first?.kind == .leftParen,
              tokens.last?.kind == .rightParen else {
            return false
        }
        var depth = 0
        for (idx, tok) in tokens.enumerated() {
            if tok.kind == .leftParen {
                depth += 1
            } else if tok.kind == .rightParen {
                depth -= 1
                if depth == 0 && idx < tokens.count - 1 {
                    return false
                }
                if depth < 0 {
                    return false
                }
            }
        }
        return depth == 0
    }

    private static func formatMacroHeader(directive: String, rest: [Token]) -> String {
        var trimmedRest = rest
        while trimmedRest.first?.kind == .comma {
            trimmedRest.removeFirst()
        }
        guard let nameTok = trimmedRest.first else {
            return directive
        }
        var paramTokens = Array(trimmedRest.dropFirst())
        while paramTokens.first?.kind == .comma {
            paramTokens.removeFirst()
        }
        if paramTokens.isEmpty {
            return "\(directive) \(nameTok.text)"
        }
        let hadParens = paramTokens.first?.kind == .leftParen && paramTokens.last?.kind == .rightParen
        if hadParens {
            let inner = paramTokens.dropFirst().dropLast().filter { $0.kind != .comma }.map(\.text)
            return "\(directive) \(nameTok.text)(\(inner.joined(separator: ", ")))"
        }
        let params = paramTokens.filter { $0.kind != .comma }.map(\.text)
        return "\(directive) \(nameTok.text) \(params.joined(separator: ", "))"
    }

    /// Groups raw MARS tokens after an opcode or directive into formatted operand strings.
    /// Preserves memory operands (`0($sp)`, `arr+4($t0)`, `($t0)`), repeat literals (`0:15`),
    /// label arithmetic (`arr+4`, `arr-8`), strings, and character literals verbatim.
    private static func formatOperandList(_ tokens: [Token]) -> [String] {
        var operands: [String] = []
        var i = 0
        let count = tokens.count

        while i < count {
            let tok = tokens[i]
            if tok.kind == .comma {
                i += 1
                continue
            }

            // Handle parenthesized memory operand without offset: `($t0)`
            if tok.kind == .leftParen {
                let (group, nextIdx) = consumeParenGroup(tokens, from: i)
                operands.append(group)
                i = nextIdx
                continue
            }

            // Start an operand expression
            var expr = tok.text
            var lastToken = tok
            i += 1

            while i < count {
                let next = tokens[i]
                if next.kind == .comma {
                    break
                }

                // Repeat colon operator `value:count` (e.g. `0:15`)
                if next.kind == .colon {
                    expr.append(":")
                    i += 1
                    if i < count && tokens[i].kind != .comma {
                        expr.append(tokens[i].text)
                        lastToken = tokens[i]
                        i += 1
                    }
                    continue
                }

                // Binary `+` or `-` (e.g. `arr+4`, `arr - 4` -> `arr-4`)
                if next.kind == .plus || next.kind == .minus {
                    expr.append(next.text)
                    i += 1
                    if i < count && tokens[i].kind != .comma {
                        if tokens[i].kind == .leftParen {
                            let (group, nextIdx) = consumeParenGroup(tokens, from: i)
                            expr.append(group)
                            lastToken = tokens[nextIdx - 1]
                            i = nextIdx
                        } else {
                            expr.append(tokens[i].text)
                            lastToken = tokens[i]
                            i += 1
                        }
                    }
                    continue
                }

                // Attached `($base)` in memory operands like `0($sp)`, `arr($t0)`, `arr+4($t0)`
                if next.kind == .leftParen {
                    let canAttach: Bool
                    if lastToken.kind == .word {
                        let lt = lastToken.text
                        if isKnownRegister(lt) {
                            // Registers are never memory offsets (`lw $t0 ($sp)` -> `$t0, ($sp)`)
                            canAttach = false
                        } else if lt.hasPrefix("$") || lt.hasPrefix("%") {
                            // SPIM/MARS macro param: attach only if written directly adjacent (`%off(%base)`)
                            canAttach = !next.hadLeadingWhitespace
                        } else {
                            canAttach = true
                        }
                    } else {
                        canAttach = false
                    }

                    if canAttach {
                        let (group, nextIdx) = consumeParenGroup(tokens, from: i)
                        expr.append(group)
                        lastToken = tokens[nextIdx - 1]
                        i = nextIdx
                        continue
                    }
                }

                break
            }

            operands.append(expr)
        }

        return operands
    }

    private static func consumeParenGroup(_ tokens: [Token], from start: Int) -> (String, Int) {
        var out = "("
        var i = start + 1
        var depth = 1
        while i < tokens.count && depth > 0 {
            let t = tokens[i]
            if t.kind == .leftParen {
                depth += 1
                out.append("(")
            } else if t.kind == .rightParen {
                depth -= 1
                out.append(")")
            } else if t.kind == .comma {
                if !out.hasSuffix(", ") && !out.hasSuffix("(") {
                    out.append(", ")
                }
            } else {
                if out.count > 1,
                   let last = out.last,
                   last != "(", last != "+", last != "-", last != ":", last != " " {
                    if t.kind == .plus || t.kind == .minus || t.kind == .colon {
                        out.append(t.text)
                    } else {
                        out.append(" ")
                        out.append(t.text)
                    }
                } else {
                    out.append(t.text)
                }
            }
            i += 1
        }
        return (out, i)
    }

    // MARK: - Step 2: Structure, Comment Attachment & Logical Vertical Spacing

    private static func organizeStructureAndSpacing(
        _ rawItems: [ParsedItem],
        options: MipsFormatOptions
    ) -> [ParsedItem] {
        // Trim leading and trailing blank lines and collapse consecutive blanks to max 1.
        var compact: [ParsedItem] = []
        compact.reserveCapacity(rawItems.count)
        for item in rawItems {
            if case .blank = item.kind {
                if compact.isEmpty { continue }
                if case .blank = compact.last!.kind { continue }
            }
            compact.append(item)
        }
        while let last = compact.last, case .blank = last.kind {
            compact.removeLast()
        }
        guard !compact.isEmpty else { return [] }

        // Remove redundant blank lines directly after section headers, .globl, or standalone labels
        // unless the next non-blank item starts a new major section/macro block.
        var tightened: [ParsedItem] = []
        tightened.reserveCapacity(compact.count)
        for idx in compact.indices {
            let item = compact[idx]
            if case .blank = item.kind,
               let prev = tightened.last,
               idx + 1 < compact.count {
                let nextNonBlank = compact[idx + 1]
                let prevIsHeader: Bool
                switch prev.kind {
                case .sectionDirective, .label:
                    prevIsHeader = true
                case .metaDirective(_, let text):
                    prevIsHeader = text.lowercased().hasPrefix(".globl")
                case .macroStart:
                    prevIsHeader = true
                default:
                    prevIsHeader = false
                }
                let nextIsMajorOrMacroEnd: Bool
                switch nextNonBlank.kind {
                case .sectionDirective, .macroStart, .macroEnd:
                    nextIsMajorOrMacroEnd = true
                case .comment:
                    // Keep blank line if this comment directly introduces a section or macro
                    if let target = nextNonCommentItem(in: compact, from: idx + 1, stopAtBlank: true) {
                        switch target.kind {
                        case .sectionDirective, .macroStart, .macroEnd:
                            nextIsMajorOrMacroEnd = true
                        default:
                            nextIsMajorOrMacroEnd = false
                        }
                    } else {
                        nextIsMajorOrMacroEnd = false
                    }
                default:
                    nextIsMajorOrMacroEnd = false
                }
                if prevIsHeader && !nextIsMajorOrMacroEnd {
                    continue
                }
            }
            tightened.append(item)
        }

        // Remove blank line directly before .end_macro
        var cleaned: [ParsedItem] = []
        cleaned.reserveCapacity(tightened.count)
        for idx in tightened.indices {
            if case .blank = tightened[idx].kind,
               idx + 1 < tightened.count,
               case .macroEnd = tightened[idx + 1].kind {
                continue
            }
            cleaned.append(tightened[idx])
        }

        // Compute data continuation roles for unlabeled data directives
        var prevDataState: DataContinuationKind = .none
        for idx in cleaned.indices {
            switch cleaned[idx].kind {
            case .blank, .sectionDirective, .macroStart, .macroEnd, .instruction, .metaDirective, .eqvDirective:
                prevDataState = .none
            case .label:
                prevDataState = .underStandaloneLabel
            case .dataDirective(let labelsPrefix, let directive, _, let isContinuable):
                if labelsPrefix != nil {
                    prevDataState = isContinuable ? .underLabeledBlock : .none
                } else if directive.lowercased() == ".align" {
                    cleaned[idx].dataContinuationKind = .none
                    prevDataState = .none
                } else if prevDataState == .underStandaloneLabel {
                    cleaned[idx].dataContinuationKind = .underStandaloneLabel
                } else if prevDataState == .underLabeledBlock && isContinuable {
                    cleaned[idx].dataContinuationKind = .underLabeledBlock
                } else {
                    cleaned[idx].dataContinuationKind = .none
                    prevDataState = .none
                }
            case .comment, .raw:
                break
            }
        }

        // Determine logical indentation for each standalone comment line.
        // Comments stay at column 0 when they introduce a section/macro/label, are file headers,
        // or sit inside top-level .data; they indent when attached to instructions or indented data.
        var seenCodeBefore = false
        var idx = 0
        while idx < cleaned.count {
            if case .comment = cleaned[idx].kind {
                let groupStart = idx
                while idx < cleaned.count, case .comment = cleaned[idx].kind {
                    idx += 1
                }
                let groupEnd = idx // exclusive

                let hadBlankBefore = (groupStart == 0) || isBlank(cleaned[groupStart - 1])
                let prevItem: ParsedItem? = (groupStart > 0 && !isBlank(cleaned[groupStart - 1])) ? cleaned[groupStart - 1] : nil
                let nextAttached: ParsedItem? = (groupEnd < cleaned.count && !isBlank(cleaned[groupEnd])) ? cleaned[groupEnd] : nil
                let nextAny = nextNonBlankItem(in: cleaned, from: groupEnd)

                let indentGroup: Bool
                if cleaned[groupStart].inMacro {
                    if let next = nextAttached, case .label = next.kind {
                        indentGroup = false
                    } else {
                        indentGroup = true
                    }
                } else if !seenCodeBefore {
                    // File-top header comment
                    indentGroup = false
                } else if let next = nextAttached {
                    switch next.kind {
                    case .sectionDirective, .macroStart, .macroEnd, .label, .eqvDirective, .metaDirective:
                        indentGroup = false
                    case .instruction:
                        indentGroup = true
                    case .dataDirective(let labelsPrefix, _, _, _):
                        indentGroup = (labelsPrefix == nil && next.dataContinuationKind != .none)
                    case .raw:
                        indentGroup = (cleaned[groupStart].segment == .text)
                    case .blank, .comment:
                        indentGroup = false
                    }
                } else if !hadBlankBefore, let prev = prevItem {
                    // Comment trailing immediately after code (before blank line or EOF)
                    switch prev.kind {
                    case .instruction:
                        indentGroup = true
                    case .label:
                        indentGroup = (prev.segment != .data)
                    case .dataDirective(let labelsPrefix, _, _, _):
                        indentGroup = (labelsPrefix == nil && prev.dataContinuationKind != .none)
                    default:
                        indentGroup = false
                    }
                } else if let next = nextAny {
                    // Isolated comment surrounded by blank lines
                    switch next.kind {
                    case .instruction:
                        indentGroup = true
                    default:
                        indentGroup = false
                    }
                } else {
                    indentGroup = false
                }

                for k in groupStart..<groupEnd {
                    cleaned[k].commentIndented = indentGroup
                }
                continue
            }

            if !isBlank(cleaned[idx]) {
                seenCodeBefore = true
            }
            idx += 1
        }

        // Insert logical blank lines (always BEFORE any doc-comment block attached to the target!).
        var out: [ParsedItem] = []
        out.reserveCapacity(cleaned.count + 24)

        func appendBlankIfNeeded(segment: Segment, inMacro: Bool) {
            guard let last = out.last, !isBlank(last) else { return }
            out.append(ParsedItem(
                sourceLine: nil,
                kind: .blank,
                comment: nil,
                segment: segment,
                inMacro: inMacro
            ))
        }

        var hasEmittedNonComment = false
        var pos = 0
        while pos < cleaned.count {
            let item = cleaned[pos]

            // Collapse if we already emitted a blank line
            if isBlank(item) {
                appendBlankIfNeeded(segment: item.segment, inMacro: item.inMacro)
                pos += 1
                continue
            }

            // If this is the start of a contiguous comment block attached directly to a target below,
            // decide whether to insert a blank line BEFORE the comment block.
            if case .comment = item.kind {
                var groupEnd = pos
                while groupEnd < cleaned.count, case .comment = cleaned[groupEnd].kind {
                    groupEnd += 1
                }
                let attachedTarget: ParsedItem? = (groupEnd < cleaned.count && !isBlank(cleaned[groupEnd]))
                    ? cleaned[groupEnd]
                    : nil

                if hasEmittedNonComment, let target = attachedTarget, let prev = out.last, !isBlank(prev) {
                    if shouldInsertBlankBefore(
                        target: target,
                        previous: prev,
                        options: options
                    ) {
                        appendBlankIfNeeded(segment: item.segment, inMacro: item.inMacro)
                    }
                }

                for k in pos..<groupEnd {
                    out.append(cleaned[k])
                }
                pos = groupEnd
                continue
            }

            // Non-comment, non-blank item directly following previous emitted item
            if let prev = out.last, !isBlank(prev) {
                if case .comment = prev.kind {
                    // Comment right above this item already decided blank-line placement before the comment.
                } else if hasEmittedNonComment && shouldInsertBlankBefore(
                    target: item,
                    previous: prev,
                    options: options
                ) {
                    appendBlankIfNeeded(segment: item.segment, inMacro: item.inMacro)
                }
            }

            out.append(item)
            hasEmittedNonComment = true
            pos += 1
        }

        return out
    }

    private static func isBlank(_ item: ParsedItem) -> Bool {
        if case .blank = item.kind { return true }
        return false
    }

    private static func nextNonBlankItem(in items: [ParsedItem], from start: Int) -> ParsedItem? {
        var i = start
        while i < items.count {
            if !isBlank(items[i]) { return items[i] }
            i += 1
        }
        return nil
    }

    private static func nextNonCommentItem(
        in items: [ParsedItem],
        from start: Int,
        stopAtBlank: Bool
    ) -> ParsedItem? {
        var i = start
        while i < items.count {
            switch items[i].kind {
            case .comment:
                i += 1
            case .blank:
                if stopAtBlank { return nil }
                i += 1
            default:
                return items[i]
            }
        }
        return nil
    }

    private static func shouldInsertBlankBefore(
        target: ParsedItem,
        previous: ParsedItem,
        options: MipsFormatOptions
    ) -> Bool {
        // Always separate top-level items after .end_macro
        if case .macroEnd = previous.kind {
            return true
        }

        // Top-level .data / .text / .kdata / .ktext gets a blank line before it (unless inside .macro)
        if case .sectionDirective = target.kind, !target.inMacro {
            return true
        }

        // Top-level .macro gets a blank line before it
        if case .macroStart = target.kind {
            return true
        }

        // Blank line before a .text label when preceded by an instruction
        if case .label = target.kind, target.segment != .data {
            if case .instruction = previous.kind {
                return true
            }
            if case .dataDirective = previous.kind {
                return true
            }
        }

        // Optional logical paragraph break after `syscall` (unless the next instruction consumes
        // the syscall return register or is an unconditional transfer like `j`/`jr`).
        if options.blankLineAfterSyscall,
           case .instruction(let prevOp, let prevOps, false, _) = previous.kind,
           prevOp.lowercased() == "syscall",
           prevOps.isEmpty,
           case .instruction(let nextOp, _, _, let nextRawOps) = target.kind {
            let nextLower = nextOp.lowercased()
            if !unconditionalTransferOps.contains(nextLower)
                && !instructionReadsSyscallReturn(opcodeLower: nextLower, operands: nextRawOps) {
                return true
            }
        }

        return false
    }

    private static func instructionReadsSyscallReturn(opcodeLower: String, operands: [String]) -> Bool {
        guard !operands.isEmpty else { return false }
        let operandsToCheck: ArraySlice<String>
        if writeDestFirstOps.contains(opcodeLower) {
            operandsToCheck = operands.dropFirst()
        } else {
            // Stores (`sw $v0, 0($s0)`), branches (`beq $v0, $zero, done`), `mtc1 $v0, $f0`,
            // `div $v0, $t0`, macro calls, etc. may read their first operand.
            operandsToCheck = operands[...]
        }
        for op in operandsToCheck {
            if operandContainsSyscallReturnReg(op) {
                return true
            }
        }
        return false
    }

    private static func operandContainsSyscallReturnReg(_ operand: String) -> Bool {
        if syscallReturnRegisters.contains(operand) { return true }
        // Also check base register inside `0($v0)`
        if let lp = operand.firstIndex(of: "("),
           let rp = operand.lastIndex(of: ")"),
           lp < rp {
            let inner = String(operand[operand.index(after: lp)..<rp]).trimmingCharacters(in: .whitespaces)
            if syscallReturnRegisters.contains(inner) { return true }
        }
        return false
    }

    // MARK: - Step 3: Column Alignment & Rendering

    private struct RenderedLine {
        let sourceLine: Int?
        let text: String
    }

    private enum CommentAlignRole {
        case none
        case textInstruction
        case dataDeclaration
        case eqvDeclaration
        case inlineTwoSpaces
    }

    private struct StagedLine {
        let sourceLine: Int?
        let code: String
        let comment: String?
        let alignRole: CommentAlignRole
        let commentGroupId: Int
    }

    private static func renderAligned(
        _ items: [ParsedItem],
        options: MipsFormatOptions
    ) -> [RenderedLine] {
        let indent = String(repeating: " ", count: options.indentWidth)

        // Precompute alignment widths for:
        // 1. Contiguous labeled data directive blocks (label width + directive width)
        // 2. Contiguous .eqv blocks (symbol width)
        // 3. Instruction blocks per label / section / macro (opcode width)
        var dataBlockLabelWidth: [Int: Int] = [:]
        var dataBlockDirWidth: [Int: Int] = [:]
        var dataBlockIsSingle: [Int: Bool] = [:]
        var eqvBlockSymWidth: [Int: Int] = [:]
        var instrBlockOpWidth: [Int: Int] = [:]

        // Scan data blocks (contiguous dataDirective items, allowing inline continuation lines)
        var i = 0
        while i < items.count {
            if case .dataDirective(let lbl, _, _, _) = items[i].kind, lbl != nil {
                var j = i
                var labeledCount = 0
                var maxLbl = 0
                var maxDir = 0
                while j < items.count {
                    switch items[j].kind {
                    case .dataDirective(let jl, let jd, let jops, _):
                        if let jl {
                            labeledCount += 1
                            if jl.count <= options.maxDataLabelWidth {
                                maxLbl = max(maxLbl, jl.count)
                                if !jops.isEmpty {
                                    maxDir = max(maxDir, jd.count)
                                }
                            }
                        } else if items[j].dataContinuationKind == .underLabeledBlock {
                            if !jops.isEmpty {
                                maxDir = max(maxDir, jd.count)
                            }
                        } else {
                            break
                        }
                        j += 1
                        continue
                    default:
                        break
                    }
                    break
                }
                let isSingle = (labeledCount <= 1)
                for k in i..<j {
                    dataBlockLabelWidth[k] = maxLbl
                    dataBlockDirWidth[k] = maxDir
                    dataBlockIsSingle[k] = isSingle
                }
                i = j
                continue
            }
            i += 1
        }

        // Scan contiguous .eqv blocks
        i = 0
        while i < items.count {
            if case .eqvDirective = items[i].kind {
                var j = i
                var maxSym = 0
                while j < items.count, case .eqvDirective(let lbl, _, let sym, _) = items[j].kind {
                    if lbl == nil && sym.count <= options.maxDataLabelWidth {
                        maxSym = max(maxSym, sym.count)
                    }
                    j += 1
                }
                let countInBlock = j - i
                for k in i..<j {
                    eqvBlockSymWidth[k] = (countInBlock > 1) ? maxSym : 0
                }
                i = j
                continue
            }
            i += 1
        }

        // Scan instruction opcode widths per label/section/macro scope
        i = 0
        while i < items.count {
            if isInstructionScopeBoundary(items[i].kind) {
                i += 1
                continue
            }
            var j = i
            var maxOp = options.minOpcodeWidth
            while j < items.count && !isInstructionScopeBoundary(items[j].kind) {
                if case .instruction(let op, let ops, false, _) = items[j].kind,
                   !ops.isEmpty,
                   op.count <= options.maxOpcodeWidth {
                    maxOp = max(maxOp, op.count)
                }
                j += 1
            }
            for k in i..<j {
                instrBlockOpWidth[k] = maxOp
            }
            i = j
        }

        // Stage code text before inline comment column alignment
        var staged: [StagedLine] = []
        staged.reserveCapacity(items.count)
        var commentGroupId = 0

        for (idx, item) in items.enumerated() {
            let macroPrefix = item.inMacro ? indent : ""

            switch item.kind {
            case .blank:
                commentGroupId += 1
                staged.append(StagedLine(
                    sourceLine: item.sourceLine,
                    code: "",
                    comment: nil,
                    alignRole: .none,
                    commentGroupId: commentGroupId
                ))

            case .raw(let text):
                commentGroupId += 1
                staged.append(StagedLine(
                    sourceLine: item.sourceLine,
                    code: text,
                    comment: nil,
                    alignRole: .none,
                    commentGroupId: commentGroupId
                ))

            case .comment(let text):
                let prefix = item.commentIndented ? indent : ""
                staged.append(StagedLine(
                    sourceLine: item.sourceLine,
                    code: prefix + text,
                    comment: nil,
                    alignRole: .none,
                    commentGroupId: commentGroupId
                ))

            case .sectionDirective(let directive, let address):
                commentGroupId += 1
                let body = address.map { "\(directive) \($0)" } ?? directive
                staged.append(StagedLine(
                    sourceLine: item.sourceLine,
                    code: macroPrefix + body,
                    comment: item.comment,
                    alignRole: item.comment != nil ? .inlineTwoSpaces : .none,
                    commentGroupId: commentGroupId
                ))
                commentGroupId += 1

            case .macroStart(let header):
                commentGroupId += 1
                staged.append(StagedLine(
                    sourceLine: item.sourceLine,
                    code: header,
                    comment: item.comment,
                    alignRole: item.comment != nil ? .inlineTwoSpaces : .none,
                    commentGroupId: commentGroupId
                ))
                commentGroupId += 1

            case .macroEnd(let directive):
                commentGroupId += 1
                staged.append(StagedLine(
                    sourceLine: item.sourceLine,
                    code: directive,
                    comment: item.comment,
                    alignRole: item.comment != nil ? .inlineTwoSpaces : .none,
                    commentGroupId: commentGroupId
                ))
                commentGroupId += 1

            case .label(let name):
                commentGroupId += 1
                staged.append(StagedLine(
                    sourceLine: item.sourceLine,
                    code: "\(name):",
                    comment: item.comment,
                    alignRole: item.comment != nil ? .inlineTwoSpaces : .none,
                    commentGroupId: commentGroupId
                ))
                commentGroupId += 1

            case .eqvDirective(let labelsPrefix, let directive, let sym, let rawExpr):
                let symW = eqvBlockSymWidth[idx] ?? 0
                let code: String
                if let lbl = labelsPrefix {
                    code = "\(macroPrefix)\(lbl) \(directive) \(sym) \(rawExpr)"
                } else if symW > 0 && sym.count <= options.maxDataLabelWidth {
                    let pad = String(repeating: " ", count: max(1, symW - sym.count + 1))
                    code = "\(macroPrefix)\(directive) \(sym)\(pad)\(rawExpr)"
                } else {
                    code = "\(macroPrefix)\(directive) \(sym) \(rawExpr)"
                }
                staged.append(StagedLine(
                    sourceLine: item.sourceLine,
                    code: code,
                    comment: item.comment,
                    alignRole: item.comment != nil ? .eqvDeclaration : .none,
                    commentGroupId: commentGroupId
                ))

            case .metaDirective(let labelsPrefix, let text):
                let body = labelsPrefix.map { "\($0) \(text)" } ?? text
                staged.append(StagedLine(
                    sourceLine: item.sourceLine,
                    code: macroPrefix + body,
                    comment: item.comment,
                    alignRole: item.comment != nil ? .inlineTwoSpaces : .none,
                    commentGroupId: commentGroupId
                ))

            case .dataDirective(let labelsPrefix, let directive, let operands, _):
                let code: String
                if let lbl = labelsPrefix {
                    let isSingle = dataBlockIsSingle[idx] ?? true
                    let maxLbl = dataBlockLabelWidth[idx] ?? 0
                    let maxDir = dataBlockDirWidth[idx] ?? 0

                    if !isSingle && maxLbl > 0 && lbl.count <= options.maxDataLabelWidth {
                        let lblPad = String(repeating: " ", count: max(1, maxLbl - lbl.count + 1))
                        if operands.isEmpty {
                            code = "\(macroPrefix)\(lbl)\(lblPad)\(directive)"
                        } else {
                            let dirPad = String(repeating: " ", count: max(1, maxDir - directive.count + 1))
                            code = "\(macroPrefix)\(lbl)\(lblPad)\(directive)\(dirPad)\(operands)"
                        }
                    } else {
                        if operands.isEmpty {
                            code = "\(macroPrefix)\(lbl) \(directive)"
                        } else {
                            code = "\(macroPrefix)\(lbl) \(directive) \(operands)"
                        }
                    }
                } else {
                    switch item.dataContinuationKind {
                    case .underLabeledBlock:
                        let maxLbl = dataBlockLabelWidth[idx] ?? 0
                        let maxDir = dataBlockDirWidth[idx] ?? 0
                        let isSingle = dataBlockIsSingle[idx] ?? true
                        let leadSpaces = (maxLbl > 0) ? String(repeating: " ", count: maxLbl + 1) : indent
                        if operands.isEmpty {
                            code = "\(macroPrefix)\(leadSpaces)\(directive)"
                        } else if !isSingle && maxDir > 0 {
                            let dirPad = String(repeating: " ", count: max(1, maxDir - directive.count + 1))
                            code = "\(macroPrefix)\(leadSpaces)\(directive)\(dirPad)\(operands)"
                        } else {
                            code = "\(macroPrefix)\(leadSpaces)\(directive) \(operands)"
                        }
                    case .underStandaloneLabel:
                        let baseIndent = item.inMacro ? indent : indent
                        code = operands.isEmpty
                            ? "\(baseIndent)\(directive)"
                            : "\(baseIndent)\(directive) \(operands)"
                    case .none:
                        let baseIndent = (item.segment == .text || item.inMacro) ? indent : ""
                        code = operands.isEmpty
                            ? "\(baseIndent)\(directive)"
                            : "\(baseIndent)\(directive) \(operands)"
                    }
                }
                staged.append(StagedLine(
                    sourceLine: item.sourceLine,
                    code: code,
                    comment: item.comment,
                    alignRole: item.comment != nil ? .dataDeclaration : .none,
                    commentGroupId: commentGroupId
                ))

            case .instruction(let opcode, let operands, let isParenMacroCall, _):
                let code: String
                if isParenMacroCall || operands.isEmpty {
                    code = "\(indent)\(opcode)"
                } else {
                    let colW = instrBlockOpWidth[idx] ?? options.minOpcodeWidth
                    let padCount: Int
                    if opcode.count <= options.maxOpcodeWidth {
                        padCount = max(1, colW - opcode.count + 1)
                    } else {
                        padCount = 1
                    }
                    let pad = String(repeating: " ", count: padCount)
                    code = "\(indent)\(opcode)\(pad)\(operands)"
                }
                staged.append(StagedLine(
                    sourceLine: item.sourceLine,
                    code: code,
                    comment: item.comment,
                    alignRole: item.comment != nil ? .textInstruction : .none,
                    commentGroupId: commentGroupId
                ))
            }
        }

        // Compute target inline comment column per (commentGroupId, alignRole) in a single pass
        struct CommentGroupKey: Hashable {
            let groupId: Int
            let role: CommentAlignRole
        }

        var groupMaxCode: [CommentGroupKey: Int] = [:]
        for line in staged where line.comment != nil {
            let role = line.alignRole
            guard role == .textInstruction || role == .dataDeclaration || role == .eqvDeclaration else {
                continue
            }
            let maxAllowedCode: Int = (role == .textInstruction)
                ? (options.maxTextCommentColumn - 2)
                : (options.maxDataCommentColumn - 2)
            let w = line.code.count
            if w <= maxAllowedCode {
                let key = CommentGroupKey(groupId: line.commentGroupId, role: role)
                groupMaxCode[key] = max(groupMaxCode[key] ?? 0, w)
            }
        }

        var groupCommentCol: [CommentGroupKey: Int] = [:]
        for (key, maxCode) in groupMaxCode {
            let maxCol: Int = (key.role == .textInstruction)
                ? options.maxTextCommentColumn
                : options.maxDataCommentColumn
            let needed = maxCode + 2
            let snapped = ((needed + 3) / 4) * 4
            groupCommentCol[key] = min(maxCol, max(options.minCommentColumn, snapped))
        }

        // Final line assembly (zero trailing whitespace)
        return staged.map { line in
            guard let comment = line.comment else {
                return RenderedLine(sourceLine: line.sourceLine, text: line.code)
            }
            let gap: Int
            switch line.alignRole {
            case .textInstruction, .dataDeclaration, .eqvDeclaration:
                let key = CommentGroupKey(groupId: line.commentGroupId, role: line.alignRole)
                let col = groupCommentCol[key] ?? options.minCommentColumn
                let needed = col - line.code.count
                gap = max(2, needed)
            case .inlineTwoSpaces:
                gap = 2
            case .none:
                gap = 1
            }
            let full = line.code + String(repeating: " ", count: gap) + comment
            return RenderedLine(sourceLine: line.sourceLine, text: full)
        }
    }

    private static func isInstructionScopeBoundary(_ kind: ItemKind) -> Bool {
        switch kind {
        case .sectionDirective, .macroStart, .macroEnd, .label:
            return true
        default:
            return false
        }
    }

    // MARK: - Step 4: Original -> Formatted Line Maps

    private static func buildLineMaps(
        rendered: [RenderedLine],
        originalLineCount: Int
    ) -> (lastMap: [Int], firstMap: [Int]) {
        guard !rendered.isEmpty else {
            let ones = Array(repeating: 1, count: originalLineCount)
            return (ones, ones)
        }

        var lastForOrig = Array(repeating: 0, count: originalLineCount)
        var firstForOrig = Array(repeating: 0, count: originalLineCount)

        for (zeroOutIdx, line) in rendered.enumerated() {
            guard let orig = line.sourceLine, orig >= 1, orig <= originalLineCount else { continue }
            let outLine = zeroOutIdx + 1
            if firstForOrig[orig - 1] == 0 {
                firstForOrig[orig - 1] = outLine
            }
            lastForOrig[orig - 1] = outLine
        }

        // Fill in dropped blank lines with nearest following (or preceding) formatted line
        func fillMissing(_ arr: inout [Int]) {
            var nextKnown = rendered.count
            for i in stride(from: arr.count - 1, through: 0, by: -1) {
                if arr[i] != 0 {
                    nextKnown = arr[i]
                } else {
                    arr[i] = nextKnown
                }
            }
            var prevKnown = 1
            for i in 0..<arr.count {
                if arr[i] != 0 {
                    prevKnown = arr[i]
                } else {
                    arr[i] = prevKnown
                }
            }
        }

        fillMissing(&lastForOrig)
        fillMissing(&firstForOrig)
        return (lastForOrig, firstForOrig)
    }
}
