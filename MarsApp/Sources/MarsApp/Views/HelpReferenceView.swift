import SwiftUI
import AppKit
import WebKit

public enum HelpTopic: String, CaseIterable, Identifiable, Hashable {
    case basicInstructions = "Basic Instructions"
    case extendedInstructions = "Extended (Pseudo) Ops"
    case directives = "Assembler Directives"
    case syscalls = "Syscalls"
    case macros = "Macros"
    case exceptions = "Exceptions & Interrupts"
    case marsIntro = "MARS Introduction"
    case marsIDE = "Using the IDE"
    case marsDebugging = "Debugging Guide"
    case marsSettings = "Settings Guide"
    case marsTools = "MARS Tools"
    case marsCommand = "Command-Line Mode"
    case marsLimits = "MIPS Limitations"
    case marsHistory = "Release History"
    case marsBugs = "Bugs & Comments"
    case marsAcknowledgements = "Acknowledgements"
    case instructionSong = "Instruction Set Song"
    case license = "MARS License"

    public var id: String { rawValue }

    public var symbolName: String {
        switch self {
        case .basicInstructions: return "cpu"
        case .extendedInstructions: return "wand.and.stars"
        case .directives: return "number"
        case .syscalls: return "terminal"
        case .macros: return "curlybraces"
        case .exceptions: return "bolt.trianglebadge.exclamationmark"
        case .marsIntro: return "book"
        case .marsIDE: return "macwindow"
        case .marsDebugging: return "ant"
        case .marsSettings: return "gearshape"
        case .marsTools: return "wrench.and.screwdriver"
        case .marsCommand: return "apple.terminal"
        case .marsLimits: return "info.circle"
        case .marsHistory: return "clock.arrow.circlepath"
        case .marsBugs: return "ladybug"
        case .marsAcknowledgements: return "heart"
        case .instructionSong: return "music.note"
        case .license: return "doc.plaintext"
        }
    }

    public var htmlFilename: String? {
        switch self {
        case .syscalls: return "SyscallHelp.html"
        case .macros: return "MacrosHelp.html"
        case .exceptions: return "ExceptionsHelp.html"
        case .marsIntro: return "MarsHelpIntro.html"
        case .marsIDE: return "MarsHelpIDE.html"
        case .marsDebugging: return "MarsHelpDebugging.html"
        case .marsSettings: return "MarsHelpSettings.html"
        case .marsTools: return "MarsHelpTools.html"
        case .marsCommand: return "MarsHelpCommand.html"
        case .marsLimits: return "MarsHelpLimits.html"
        case .marsHistory: return "MarsHelpHistory.html"
        case .marsBugs: return "BugReportingHelp.html"
        case .marsAcknowledgements: return "Acknowledgements.html"
        case .instructionSong: return "MIPSInstructionSetSong.html"
        case .license: return "MARSlicense.txt"
        default: return nil
        }
    }
}

public struct HelpReferenceView: View {
    @Bindable var workspace: MarsWorkspace
    @ViewState private var selectedTopic: HelpTopic = .basicInstructions
    @ViewState private var searchText: String = ""
    @ViewState private var htmlFindQuery: String = ""
    @ViewState private var htmlFindToken: Int = 0
    @ViewState private var htmlFindBackwards: Bool = false
    @ViewState private var htmlFindNotFound: Bool = false
    @ViewState private var loadedHTML: String = ""
    @ViewState private var showOperandKey: Bool = true
    @ViewState private var copiedItemId: String? = nil
    @FocusState private var searchFieldFocused: Bool

    private var theme: MarsTheme { workspace.activeTheme }

    private var isHTMLTopic: Bool { selectedTopic.htmlFilename != nil }

    private var filteredBasicInstructions: [InstructionDoc] {
        rankInstructions(workspace.basicInstructions, query: searchText)
    }

    private var filteredExtendedInstructions: [InstructionDoc] {
        rankInstructions(workspace.extendedInstructions, query: searchText)
    }

    private var filteredDirectives: [DirectiveDoc] {
        rankDirectives(workspace.directives, query: searchText)
    }

    private var tableMatchCountSummary: String? {
        switch selectedTopic {
        case .basicInstructions:
            let total = workspace.basicInstructions.count
            let matched = filteredBasicInstructions.count
            return searchText.trimmingCharacters(in: .whitespaces).isEmpty ? "\(total) ops" : "\(matched) of \(total)"
        case .extendedInstructions:
            let total = workspace.extendedInstructions.count
            let matched = filteredExtendedInstructions.count
            return searchText.trimmingCharacters(in: .whitespaces).isEmpty ? "\(total) ops" : "\(matched) of \(total)"
        case .directives:
            let total = workspace.directives.count
            let matched = filteredDirectives.count
            return searchText.trimmingCharacters(in: .whitespaces).isEmpty ? "\(total) directives" : "\(matched) of \(total)"
        default:
            return nil
        }
    }

    public var body: some View {
        NavigationSplitView {
            List(selection: $selectedTopic) {
                Section("MIPS Reference") {
                    ForEach([HelpTopic.basicInstructions, .extendedInstructions, .directives, .syscalls, .macros, .exceptions]) { topic in
                        Label(topic.rawValue, systemImage: topic.symbolName).tag(topic)
                    }
                }
                Section("MARS Documentation") {
                    ForEach([
                        HelpTopic.marsIntro, .marsIDE, .marsDebugging, .marsSettings,
                        .marsTools, .marsCommand, .marsLimits, .marsHistory,
                        .marsBugs, .marsAcknowledgements, .instructionSong, .license
                    ]) { topic in
                        Label(topic.rawValue, systemImage: topic.symbolName).tag(topic)
                    }
                }
            }
            .listStyle(.sidebar)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            .navigationSplitViewColumnWidth(min: 205, ideal: 230, max: 290)
        } detail: {
            VStack(spacing: 0) {
                // Unified Header & Search Bar (works for both table topics and HTML topics)
                HStack(spacing: 10) {
                    Text(selectedTopic.rawValue)
                        .font(workspace.uiFont(17, weight: .semibold))

                    if let countLabel = tableMatchCountSummary {
                        Text(countLabel)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.07), in: Capsule())
                    }

                    Spacer()

                    if !isHTMLTopic && selectedTopic != .directives {
                        Toggle("Operand Key", isOn: $showOperandKey)
                            .toggleStyle(.checkbox)
                            .controlSize(.small)
                    }

                    if isHTMLTopic {
                        htmlSearchControls
                    } else {
                        tableSearchControls
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .marsGlassBar(theme: theme, style: workspace.settings.glassStyle, topSpecular: false)
                Divider()

                if !isHTMLTopic && showOperandKey && selectedTopic != .directives {
                    operandKeyBanner
                    Divider()
                }

                switch selectedTopic {
                case .basicInstructions:
                    instructionsTable(filteredBasicInstructions)
                case .extendedInstructions:
                    instructionsTable(filteredExtendedInstructions)
                case .directives:
                    directivesTable(filteredDirectives)
                default:
                    HelpHTMLWebView(
                        html: loadedHTML,
                        isPlainText: selectedTopic == .license,
                        theme: theme,
                        themeRevision: workspace.activeThemeRevision,
                        uiScale: workspace.uiScale,
                        fontFamily: workspace.settings.editorFontFamily,
                        findQuery: htmlFindQuery,
                        findToken: htmlFindToken,
                        findBackwards: htmlFindBackwards,
                        onFindResult: { found in
                            htmlFindNotFound = !found && !htmlFindQuery.trimmingCharacters(in: .whitespaces).isEmpty
                        }
                    )
                }
            }
            .background {
                MarsAmbientAuraBackground(theme: theme, glassStyle: workspace.settings.glassStyle)
                    .backgroundExtensionEffect()
            }
            .background {
                Button("") {
                    searchFieldFocused = true
                }
                .keyboardShortcut("f", modifiers: .command)
                .opacity(0)
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
            }
        }
        .frame(minWidth: 840, minHeight: 580)
        .preferredColorScheme(.dark)
        .tint(theme.accentColor)
        .onChange(of: workspace.helpFindFocusToken) { _, _ in
            searchFieldFocused = true
        }
        .task(id: selectedTopic) {
            htmlFindNotFound = false
            if let fn = selectedTopic.htmlFilename {
                let html = await workspace.loadHelpHTML(filename: fn)
                guard !Task.isCancelled else { return }
                loadedHTML = html
            }
        }
    }

    private var tableSearchControls: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Search opcode, syntax, description…", text: $searchText)
                .textFieldStyle(.plain)
                .font(workspace.uiFont(12.5))
                .focused($searchFieldFocused)
                .frame(width: 240)
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear Search")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(theme.elevatedColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var htmlSearchControls: some View {
        HStack(spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Find in page… (⌘F)", text: $htmlFindQuery)
                    .textFieldStyle(.plain)
                    .font(workspace.uiFont(12.5))
                    .focused($searchFieldFocused)
                    .frame(width: 190)
                    .onSubmit {
                        triggerHTMLFind(backwards: false)
                    }
                    .onChange(of: htmlFindQuery) { _, newValue in
                        htmlFindNotFound = false
                        if !newValue.trimmingCharacters(in: .whitespaces).isEmpty {
                            triggerHTMLFind(backwards: false)
                        }
                    }
                if htmlFindNotFound {
                    Text("No match")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.orange)
                }
                if !htmlFindQuery.isEmpty {
                    Button {
                        htmlFindQuery = ""
                        htmlFindNotFound = false
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(theme.elevatedColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            Button {
                triggerHTMLFind(backwards: true)
            } label: {
                Image(systemName: "chevron.up")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(htmlFindQuery.trimmingCharacters(in: .whitespaces).isEmpty)
            .help("Find Previous")

            Button {
                triggerHTMLFind(backwards: false)
            } label: {
                Image(systemName: "chevron.down")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(htmlFindQuery.trimmingCharacters(in: .whitespaces).isEmpty)
            .help("Find Next")
        }
    }

    private func triggerHTMLFind(backwards: Bool) {
        guard !htmlFindQuery.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        htmlFindBackwards = backwards
        htmlFindToken &+= 1
    }

    private var operandKeyBanner: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Operand Key").font(workspace.uiFont(11, weight: .semibold)).foregroundStyle(theme.accentColor)
                Text("$t1,$t2: int reg  •  $f2,$f4: even FP  •  $f0,$f1: any FP  •  -100: signed 16-bit  •  100: unsigned 16-bit  •  -100($t2): base+offset")
                    .font(workspace.monoFont(10.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(theme.elevatedColor.opacity(0.6))
    }

    @ViewBuilder
    private func instructionsTable(_ items: [InstructionDoc]) -> some View {
        let q = searchText.trimmingCharacters(in: .whitespaces)
        if items.isEmpty && !q.isEmpty {
            ContentUnavailableView.search(text: q)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { idx, inst in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(highlightedText(inst.example, query: q, baseColor: theme.accentColor))
                                .font(workspace.monoFont(12, weight: .semibold))
                                .frame(width: 235 * workspace.uiScale, alignment: .leading)
                                .textSelection(.enabled)

                            Text(highlightedText(inst.description, query: q, baseColor: theme.textColor))
                                .font(workspace.uiFont(12.5))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)

                            copySyntaxButton(id: inst.id, textToCopy: inst.example)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 7)
                        .background(idx % 2 == 1 ? Color.white.opacity(0.03) : Color.clear)
                    }
                }
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
        }
    }

    @ViewBuilder
    private func directivesTable(_ items: [DirectiveDoc]) -> some View {
        let q = searchText.trimmingCharacters(in: .whitespaces)
        if items.isEmpty && !q.isEmpty {
            ContentUnavailableView.search(text: q)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { idx, d in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(highlightedText(d.name, query: q, baseColor: Color(hex: theme.directiveHex)))
                                .font(workspace.monoFont(12, weight: .semibold))
                                .frame(width: 150 * workspace.uiScale, alignment: .leading)
                                .textSelection(.enabled)

                            Text(highlightedText(d.description, query: q, baseColor: theme.textColor))
                                .font(workspace.uiFont(12.5))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)

                            copySyntaxButton(id: d.id, textToCopy: d.name)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(idx % 2 == 1 ? Color.white.opacity(0.03) : Color.clear)
                    }
                }
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
        }
    }

    private func copySyntaxButton(id: String, textToCopy: String) -> some View {
        let isCopied = (copiedItemId == id)
        return Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(textToCopy, forType: .string)
            copiedItemId = id
            Task {
                try? await Task.sleep(nanoseconds: 1_300_000_000)
                if copiedItemId == id {
                    copiedItemId = nil
                }
            }
        } label: {
            Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(isCopied ? Color.green : Color.secondary)
                .frame(width: 24, height: 22)
                .background(Color.white.opacity(isCopied ? 0.12 : 0.05), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(.plain)
        .help("Copy \"\(textToCopy)\"")
    }

    // MARK: - Ranked Search & Substring Highlighting

    private func rankInstructions(_ source: [InstructionDoc], query: String) -> [InstructionDoc] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return source }

        var scored: [(rank: Int, idx: Int, item: InstructionDoc)] = []
        scored.reserveCapacity(source.count)
        for (idx, inst) in source.enumerated() {
            let name = inst.name.lowercased()
            let ex = inst.example.lowercased()
            let desc = inst.description.lowercased()
            let rank: Int
            if name == q {
                rank = 0
            } else if name.hasPrefix(q) {
                rank = 1
            } else if ex.hasPrefix(q) {
                rank = 2
            } else if name.contains(q) {
                rank = 3
            } else if ex.contains(q) {
                rank = 4
            } else if desc.contains(q) {
                rank = 5
            } else {
                continue
            }
            scored.append((rank, idx, inst))
        }
        scored.sort { a, b in
            if a.rank != b.rank { return a.rank < b.rank }
            if a.item.name.count != b.item.name.count { return a.item.name.count < b.item.name.count }
            return a.idx < b.idx
        }
        return scored.map(\.item)
    }

    private func rankDirectives(_ source: [DirectiveDoc], query: String) -> [DirectiveDoc] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return source }
        let qNoDot = q.hasPrefix(".") ? String(q.dropFirst()) : q

        var scored: [(rank: Int, idx: Int, item: DirectiveDoc)] = []
        scored.reserveCapacity(source.count)
        for (idx, dir) in source.enumerated() {
            let name = dir.name.lowercased()
            let nameNoDot = name.hasPrefix(".") ? String(name.dropFirst()) : name
            let desc = dir.description.lowercased()
            let rank: Int
            if name == q || nameNoDot == qNoDot {
                rank = 0
            } else if name.hasPrefix(q) || nameNoDot.hasPrefix(qNoDot) {
                rank = 1
            } else if name.contains(q) || nameNoDot.contains(qNoDot) {
                rank = 2
            } else if desc.contains(q) {
                rank = 3
            } else {
                continue
            }
            scored.append((rank, idx, dir))
        }
        scored.sort { a, b in
            if a.rank != b.rank { return a.rank < b.rank }
            return a.idx < b.idx
        }
        return scored.map(\.item)
    }

    private func highlightedText(_ source: String, query: String, baseColor: Color) -> AttributedString {
        var attributed = AttributedString(source)
        attributed.foregroundColor = baseColor
        guard !query.isEmpty else { return attributed }

        let lowerSource = source.lowercased()
        let lowerQuery = query.lowercased()
        var searchStart = lowerSource.startIndex

        while searchStart < lowerSource.endIndex,
              let range = lowerSource.range(of: lowerQuery, range: searchStart..<lowerSource.endIndex) {
            if let attrRange = Range(range, in: attributed) {
                attributed[attrRange].backgroundColor = theme.searchMatchColor.opacity(0.32)
                attributed[attrRange].foregroundColor = .white
            }
            searchStart = range.upperBound
        }
        return attributed
    }
}

// MARK: - Clean WKWebView Wrapper (Injected Styles, External Links, Scroll Preservation, In-Page Find)

struct HelpHTMLWebView: NSViewRepresentable {
    let html: String
    let isPlainText: Bool
    let theme: MarsTheme
    let themeRevision: Int
    let uiScale: CGFloat
    let fontFamily: String
    let findQuery: String
    let findToken: Int
    let findBackwards: Bool
    let onFindResult: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.setValue(false, forKey: "drawsBackground")
        wv.navigationDelegate = context.coordinator
        return wv
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        let coord = context.coordinator
        let contentChanged = (coord.lastHTML != html || coord.lastIsPlainText != isPlainText)
        let styleChanged = (coord.lastThemeRevision != themeRevision
                            || coord.lastThemeId != theme.id
                            || abs(coord.lastUIScale - uiScale) > 0.001
                            || coord.lastFontFamily != fontFamily)

        let css = buildCSS()

        if contentChanged {
            coord.lastHTML = html
            coord.lastIsPlainText = isPlainText
            coord.lastThemeId = theme.id
            coord.lastThemeRevision = themeRevision
            coord.lastUIScale = uiScale
            coord.lastFontFamily = fontFamily
            let doc = buildStyledHTMLDocument(rawHTML: html, isPlainText: isPlainText, css: css)
            webView.loadHTMLString(doc, baseURL: nil)
        } else if styleChanged {
            coord.lastThemeId = theme.id
            coord.lastThemeRevision = themeRevision
            coord.lastUIScale = uiScale
            coord.lastFontFamily = fontFamily
            // Update <style id="mars-theme-style"> in-place so scroll position is preserved cleanly!
            if let jsonData = try? JSONSerialization.data(withJSONObject: [css]),
               let jsonArrayStr = String(data: jsonData, encoding: .utf8) {
                let js = """
                (function() {
                  var css = (\(jsonArrayStr))[0];
                  var el = document.getElementById('mars-theme-style');
                  if (!el) {
                    el = document.createElement('style');
                    el.id = 'mars-theme-style';
                    document.head.appendChild(el);
                  }
                  el.textContent = css;
                })();
                """
                webView.evaluateJavaScript(js, completionHandler: nil)
            }
        }

        if coord.lastFindToken != findToken {
            coord.lastFindToken = findToken
            let q = findQuery.trimmingCharacters(in: .whitespaces)
            if !q.isEmpty {
                let cfg = WKFindConfiguration()
                cfg.backwards = findBackwards
                cfg.caseSensitive = false
                cfg.wraps = true
                webView.find(q, configuration: cfg) { result in
                    DispatchQueue.main.async {
                        onFindResult(result.matchFound)
                    }
                }
            }
        }
    }

    private func buildCSS() -> String {
        let accent = MarsTheme.hexString(theme.accentHex)
        let textHex = MarsTheme.hexString(theme.textHex)
        let codeHex = MarsTheme.hexString(theme.registerHex)
        let bodyPx = String(format: "%.1f", 13.5 * uiScale)
        let codePx = String(format: "%.1f", 12.0 * uiScale)
        let safeMonoFamily: String = {
            if fontFamily == MarsFonts.systemMonoSentinel || fontFamily.isEmpty {
                return "\"SF Mono\", ui-monospace, Menlo, monospace"
            }
            let escaped = fontFamily.replacingOccurrences(of: "\"", with: "")
            return "\"\(escaped)\", \"SF Mono\", ui-monospace, Menlo, monospace"
        }()

        return """
        :root { color-scheme: dark; }
        html, body {
          font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif !important;
          font-size: \(bodyPx)px !important;
          line-height: 1.58;
          padding: 18px 24px;
          margin: 0;
          color: \(textHex) !important;
          background: transparent !important;
        }
        h1, h2, h3, h4 { font-weight: 600; margin-top: 1.1em; color: #ffffff !important; }
        font { font-family: inherit !important; color: inherit !important; }
        code, pre, tt {
          font-family: \(safeMonoFamily) !important;
          font-size: \(codePx)px !important;
          color: \(codeHex);
        }
        pre {
          white-space: pre-wrap;
          padding: 12px;
          border-radius: 10px;
          background: rgba(255,255,255,0.06);
        }
        table { border-collapse: collapse; width: 100%; margin: 12px 0; }
        th, td { border: 1px solid rgba(255,255,255,0.16); padding: 6px 8px; text-align: left; }
        table[border="0"] td, table[border="0"] th { border: none; }
        th { background: rgba(255,255,255,0.08); }
        tr:nth-child(even) { background: rgba(255,255,255,0.03); }
        a { color: \(accent) !important; }
        hr { border: none; border-top: 1px solid rgba(255,255,255,0.14); }
        """
    }

    private func buildStyledHTMLDocument(rawHTML: String, isPlainText: Bool, css: String) -> String {
        let styleTag = "<style id=\"mars-theme-style\">\n\(css)\n</style>"
        if isPlainText {
            return """
            <!doctype html>
            <html>
            <head>
            <meta charset="utf-8">
            \(styleTag)
            </head>
            <body><pre>\(escapeHTML(rawHTML))</pre></body>
            </html>
            """
        }

        // Extract inner body if full HTML document was supplied, avoiding nested <html> documents
        let cleanedBody = extractBodyContent(from: rawHTML)
        return """
        <!doctype html>
        <html>
        <head>
        <meta charset="utf-8">
        \(styleTag)
        </head>
        <body>\(cleanedBody)</body>
        </html>
        """
    }

    private func extractBodyContent(from raw: String) -> String {
        if let bodyOpenRange = raw.range(of: #"<body\b[^>]*>"#, options: [.regularExpression, .caseInsensitive]) {
            let afterOpen = raw[bodyOpenRange.upperBound...]
            if let bodyCloseRange = afterOpen.range(of: #"</body>"#, options: [.caseInsensitive, .backwards]) {
                return String(afterOpen[..<bodyCloseRange.lowerBound])
            }
            return String(afterOpen)
        }
        // Otherwise strip outer <html>, <head>...</head>, <!doctype ...> if present
        var s = raw
        s = s.replacingOccurrences(of: #"<!doctype[^>]*>"#, with: "", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: #"<head\b[^>]*>[\s\S]*?</head>"#, with: "", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: #"</?html\b[^>]*>"#, with: "", options: [.regularExpression, .caseInsensitive])
        return s
    }

    private func escapeHTML(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
         .replacingOccurrences(of: "<", with: "&lt;")
         .replacingOccurrences(of: ">", with: "&gt;")
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var lastHTML: String? = nil
        var lastIsPlainText: Bool = false
        var lastThemeId: String = ""
        var lastThemeRevision: Int = -1
        var lastUIScale: CGFloat = -1
        var lastFontFamily: String = ""
        var lastFindToken: Int = 0

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
        ) {
            if let url = navigationAction.request.url,
               let scheme = url.scheme?.lowercased(),
               (scheme == "http" || scheme == "https" || scheme == "mailto") {
                NSWorkspace.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }
}
