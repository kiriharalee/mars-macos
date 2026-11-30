import SwiftUI

public struct ConsoleDrawerView: View {
    @Bindable var workspace: MarsWorkspace
    @ViewState private var inlineInputText: String = ""
    @FocusState private var inlineInputFocused: Bool

    private var theme: MarsTheme { workspace.activeTheme }
    private var s: CGFloat { workspace.uiScale }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Picker("Console", selection: $workspace.activeConsoleTab) {
                    ForEach(ConsoleTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()

                if !workspace.errors.isEmpty {
                    let errCount = workspace.errors.filter { !$0.isWarning }.count
                    let warnCount = workspace.errors.filter { $0.isWarning }.count
                    HStack(spacing: 6) {
                        if errCount > 0 {
                            Label("\(errCount)", systemImage: "xmark.octagon.fill")
                                .font(workspace.uiFont(11, weight: .semibold))
                                .foregroundStyle(.red)
                        }
                        if warnCount > 0 {
                            Label("\(warnCount)", systemImage: "exclamationmark.triangle.fill")
                                .font(workspace.uiFont(11, weight: .semibold))
                                .foregroundStyle(.orange)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.08), in: Capsule())
                }

                Spacer()

                if workspace.inlineInputRequest != nil {
                    Label("Awaiting stdin…", systemImage: "keyboard")
                        .font(workspace.uiFont(11, weight: .semibold))
                        .foregroundStyle(theme.accentColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(theme.accentColor.opacity(0.16), in: Capsule())
                }

                Button {
                    if workspace.activeConsoleTab == .messages {
                        workspace.marsMessages = ""
                        workspace.errors = []
                    } else {
                        workspace.runIOOutput = ""
                    }
                } label: {
                    Label("Clear", systemImage: "trash")
                        .font(workspace.uiFont(11.5))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Clear current console tab")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(theme.surfaceColor)

            Divider()

            if workspace.activeConsoleTab == .messages {
                marsMessagesView
            } else {
                runIOView
            }
        }
        .background(theme.canvasColor)
    }

    private var marsMessagesView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if !workspace.errors.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(workspace.errors) { err in
                                Button {
                                    workspace.jumpToError(err)
                                } label: {
                                    HStack(alignment: .top, spacing: 8) {
                                        Image(systemName: err.isWarning ? "exclamationmark.triangle.fill" : "xmark.circle.fill")
                                            .foregroundStyle(err.isWarning ? .orange : .red)
                                            .font(workspace.uiFont(12))
                                            .padding(.top, 2)
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 6) {
                                                if err.line > 0 {
                                                    Text("Line \(err.line)\(err.position > 0 ? ":\(err.position)" : "")")
                                                        .font(workspace.monoFont(11, weight: .semibold))
                                                        .foregroundStyle(err.isWarning ? .orange : .red)
                                                }
                                                if !err.filename.isEmpty {
                                                    Text(URL(fileURLWithPath: err.filename).lastPathComponent)
                                                        .font(workspace.uiFont(10.5))
                                                        .foregroundStyle(.secondary)
                                                }
                                            }
                                            Text(err.message)
                                                .font(workspace.monoFont(12))
                                                .foregroundStyle(.primary)
                                                .multilineTextAlignment(.leading)
                                        }
                                        Spacer()
                                        if err.line > 0 {
                                            Image(systemName: "arrow.up.right.circle")
                                                .font(workspace.uiFont(12))
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill((err.isWarning ? Color.orange : Color.red).opacity(0.11))
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Text(workspace.marsMessages.isEmpty ? "Assembler and simulator messages appear here." : workspace.marsMessages)
                        .font(workspace.monoFont(12))
                        .foregroundStyle(workspace.marsMessages.isEmpty ? .tertiary : .primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .id("messages-bottom")
                }
                .padding(10)
            }
            .onChange(of: workspace.marsMessages.count) { _, _ in
                proxy.scrollTo("messages-bottom", anchor: .bottom)
            }
        }
    }

    private var runIOView: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    Text(workspace.runIOOutput.isEmpty ? "MIPS program output (syscalls 1–4, 11, 34–36, stdout) appears here." : workspace.runIOOutput)
                        .font(workspace.monoFont(12.5))
                        .foregroundStyle(workspace.runIOOutput.isEmpty ? .tertiary : .primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .id("runio-bottom")
                }
                .onChange(of: workspace.runIOOutput.count) { _, _ in
                    proxy.scrollTo("runio-bottom", anchor: .bottom)
                }
            }

            if let req = workspace.inlineInputRequest {
                Divider()
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right")
                        .font(workspace.monoFont(12, weight: .bold))
                        .foregroundStyle(theme.accentColor)
                    TextField(req.prompt, text: $inlineInputText)
                        .textFieldStyle(.plain)
                        .font(workspace.monoFont(12.5))
                        .focused($inlineInputFocused)
                        .onSubmit {
                            let val = inlineInputText
                            inlineInputText = ""
                            workspace.submitInput(requestId: req.requestId, value: val, cancelled: false)
                        }
                        .onChange(of: inlineInputText) { _, newValue in
                            if req.kind == "char" && newValue.count >= 1 {
                                let firstChar = String(newValue.prefix(1))
                                inlineInputText = ""
                                workspace.submitInput(requestId: req.requestId, value: firstChar, cancelled: false)
                            }
                        }
                    Button("Send") {
                        let val = inlineInputText
                        inlineInputText = ""
                        workspace.submitInput(requestId: req.requestId, value: val, cancelled: false)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(theme.accentColor.opacity(0.12))
                .onAppear {
                    inlineInputText = ""
                    inlineInputFocused = true
                }
            }
        }
    }
}
