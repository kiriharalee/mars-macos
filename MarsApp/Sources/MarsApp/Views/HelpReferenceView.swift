import SwiftUI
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
    @ViewState private var loadedHTML: String = ""
    @ViewState private var showOperandKey: Bool = true

    private var theme: MarsTheme { workspace.activeTheme }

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
            .navigationSplitViewColumnWidth(min: 205, ideal: 230, max: 290)
        } detail: {
            VStack(spacing: 0) {
                if selectedTopic.htmlFilename == nil {
                    HStack {
                        Text(selectedTopic.rawValue)
                            .font(workspace.uiFont(17, weight: .semibold))
                        Spacer()
                        if selectedTopic != .directives {
                            Toggle("Operand Key", isOn: $showOperandKey)
                                .toggleStyle(.checkbox)
                                .controlSize(.small)
                        }
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .foregroundStyle(.secondary)
                            TextField("Search opcode, syntax, description…", text: $searchText)
                                .textFieldStyle(.plain)
                                .font(workspace.uiFont(12.5))
                                .frame(width: 240)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(theme.elevatedColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(theme.surfaceColor)
                    Divider()

                    if showOperandKey && selectedTopic != .directives {
                        operandKeyBanner
                        Divider()
                    }
                }

                switch selectedTopic {
                case .basicInstructions:
                    instructionsTable(workspace.basicInstructions)
                case .extendedInstructions:
                    instructionsTable(workspace.extendedInstructions)
                case .directives:
                    directivesTable
                default:
                    HelpHTMLWebView(html: loadedHTML, isPlainText: selectedTopic == .license, theme: theme)
                        .id("\(selectedTopic.id):\(theme.id)")
                }
            }
            .background(theme.canvasColor)
        }
        .frame(minWidth: 840, minHeight: 580)
        .preferredColorScheme(.dark)
        .tint(theme.accentColor)
        .task(id: selectedTopic) {
            if let fn = selectedTopic.htmlFilename {
                loadedHTML = await workspace.loadHelpHTML(filename: fn)
            }
        }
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

    private func instructionsTable(_ source: [InstructionDoc]) -> some View {
        let q = searchText.trimmingCharacters(in: .whitespaces)
        let items = q.isEmpty ? source : source.filter {
            $0.name.localizedCaseInsensitiveContains(q) ||
            $0.example.localizedCaseInsensitiveContains(q) ||
            $0.description.localizedCaseInsensitiveContains(q)
        }

        return ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, inst in
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        Text(inst.example)
                            .font(workspace.monoFont(12, weight: .semibold))
                            .foregroundStyle(theme.accentColor)
                            .frame(width: 235 * workspace.uiScale, alignment: .leading)
                            .textSelection(.enabled)
                        Text(inst.description)
                            .font(workspace.uiFont(12.5))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 7)
                    .background(idx % 2 == 1 ? Color.white.opacity(0.03) : Color.clear)
                }
            }
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
    }

    private var directivesTable: some View {
        let q = searchText.trimmingCharacters(in: .whitespaces)
        let items = q.isEmpty ? workspace.directives : workspace.directives.filter {
            $0.name.localizedCaseInsensitiveContains(q) || $0.description.localizedCaseInsensitiveContains(q)
        }

        return ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, d in
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        Text(d.name)
                            .font(workspace.monoFont(12, weight: .semibold))
                            .foregroundStyle(Color(hex: theme.directiveHex))
                            .frame(width: 150 * workspace.uiScale, alignment: .leading)
                            .textSelection(.enabled)
                        Text(d.description)
                            .font(workspace.uiFont(12.5))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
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

struct HelpHTMLWebView: NSViewRepresentable {
    let html: String
    let isPlainText: Bool
    let theme: MarsTheme

    func makeNSView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.setValue(false, forKey: "drawsBackground")
        return wv
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        let bodyContent = isPlainText ? "<pre>\(escapeHTML(html))</pre>" : html
        let accent = String(format: "#%06x", theme.accentHex)
        let styled = """
        <!doctype html>
        <html>
        <head>
        <meta charset="utf-8">
        <style>
          :root { color-scheme: dark; }
          body {
            font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif;
            font-size: 13.5px;
            line-height: 1.55;
            padding: 18px 24px;
            color: #eef0f4;
            background: transparent;
          }
          h1, h2, h3, h4 { font-weight: 600; margin-top: 1.1em; color: #ffffff; }
          code, pre, tt { font-family: "SF Mono", ui-monospace, Menlo, monospace; font-size: 12px; color: #ffd0a6; }
          pre { white-space: pre-wrap; padding: 12px; border-radius: 10px; background: rgba(255,255,255,0.06); }
          table { border-collapse: collapse; width: 100%; margin: 12px 0; }
          th, td { border: 1px solid rgba(255,255,255,0.16); padding: 6px 8px; text-align: left; }
          th { background: rgba(255,255,255,0.08); }
          tr:nth-child(even) { background: rgba(255,255,255,0.03); }
          a { color: \(accent); }
        </style>
        </head>
        <body>\(bodyContent)</body>
        </html>
        """
        webView.loadHTMLString(styled, baseURL: nil)
    }

    private func escapeHTML(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
         .replacingOccurrences(of: "<", with: "&lt;")
         .replacingOccurrences(of: ">", with: "&gt;")
    }
}
