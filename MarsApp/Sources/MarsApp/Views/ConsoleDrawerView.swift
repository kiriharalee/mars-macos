import SwiftUI
import AppKit

public struct ConsoleDrawerView: View {
    @Bindable var workspace: MarsWorkspace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ViewState private var inlineInputText: String = ""
    @ViewState private var inlineValidationError: String? = nil
    @FocusState private var inlineInputFocused: Bool

    @ViewState private var messagesPinnedToBottom: Bool = true
    @ViewState private var runIOPinnedToBottom: Bool = true
    @ViewState private var showCopiedFeedback: Bool = false
    @ViewState private var copiedFeedbackTask: Task<Void, Never>? = nil

    private var theme: MarsTheme { workspace.activeTheme }
    private var s: CGFloat { workspace.uiScale }

    private var activeTabFullText: String {
        workspace.activeConsoleTab == .messages ? workspace.marsMessages : workspace.runIOOutput
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Header bar
            HStack(spacing: 8) {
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
                    copyActiveConsoleText()
                } label: {
                    Label(
                        showCopiedFeedback ? "Copied" : "Copy",
                        systemImage: showCopiedFeedback ? "checkmark" : "doc.on.doc"
                    )
                    .font(workspace.uiFont(11.5))
                    .foregroundStyle(showCopiedFeedback ? .green : .primary)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(activeTabFullText.isEmpty)
                .help("Copy all output from the active console tab")
                .accessibilityLabel("Copy console output")

                Button {
                    if workspace.activeConsoleTab == .messages {
                        workspace.clearMarsMessages(clearErrors: true)
                    } else {
                        workspace.clearRunIO()
                    }
                } label: {
                    Label("Clear", systemImage: "trash")
                        .font(workspace.uiFont(11.5))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Clear current console tab")
                .accessibilityLabel("Clear console tab")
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

    // MARK: - MARS Messages Tab

    private var marsMessagesView: some View {
        ScrollViewReader { proxy in
            ZStack(alignment: .bottomTrailing) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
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
                            .padding(.bottom, 6)
                        }

                        if workspace.marsMessageEntries.isEmpty {
                            Text("Assembler and simulator messages appear here.")
                                .font(workspace.monoFont(12))
                                .foregroundStyle(theme.mutedTextColor)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            ForEach(workspace.marsMessageEntries) { entry in
                                consoleEntryRow(entry, baseFontSize: 12)
                            }
                        }

                        Color.clear
                            .frame(height: 1)
                            .id("messages-bottom")
                    }
                    .padding(10)
                    .textSelection(.enabled)
                }
                .onScrollGeometryChange(for: Bool.self) { geo in
                    geo.contentOffset.y + geo.containerSize.height >= geo.contentSize.height - 28
                } action: { _, isAtBottom in
                    messagesPinnedToBottom = isAtBottom
                }
                .onChange(of: workspace.marsMessageEntries.count) { _, _ in
                    if messagesPinnedToBottom {
                        scrollToBottom(proxy: proxy, id: "messages-bottom")
                    }
                }
                .onChange(of: workspace.marsMessageEntries.last?.id) { _, _ in
                    if messagesPinnedToBottom {
                        scrollToBottom(proxy: proxy, id: "messages-bottom")
                    }
                }
                .onChange(of: workspace.marsMessageEntries.last?.text.count) { _, _ in
                    if messagesPinnedToBottom {
                        scrollToBottom(proxy: proxy, id: "messages-bottom")
                    }
                }

                if !messagesPinnedToBottom && !workspace.marsMessageEntries.isEmpty {
                    jumpToBottomButton {
                        messagesPinnedToBottom = true
                        scrollToBottom(proxy: proxy, id: "messages-bottom")
                    }
                }
            }
        }
    }

    // MARK: - Run I/O Tab + Bulletproof Stdin Bar

    private var runIOView: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ZStack(alignment: .bottomTrailing) {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            if workspace.runIOEntries.isEmpty {
                                Text("MIPS program output (syscalls 1–4, 11, 34–36, stdout) appears here.")
                                    .font(workspace.monoFont(12.5))
                                    .foregroundStyle(theme.mutedTextColor)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                ForEach(workspace.runIOEntries) { entry in
                                    consoleEntryRow(entry, baseFontSize: 12.5)
                                }
                            }

                            Color.clear
                                .frame(height: 1)
                                .id("runio-bottom")
                        }
                        .padding(10)
                        .textSelection(.enabled)
                    }
                    .onScrollGeometryChange(for: Bool.self) { geo in
                        geo.contentOffset.y + geo.containerSize.height >= geo.contentSize.height - 28
                    } action: { _, isAtBottom in
                        runIOPinnedToBottom = isAtBottom
                    }
                    .onChange(of: workspace.runIOEntries.count) { _, _ in
                        if runIOPinnedToBottom {
                            scrollToBottom(proxy: proxy, id: "runio-bottom")
                        }
                    }
                    .onChange(of: workspace.runIOEntries.last?.id) { _, _ in
                        if runIOPinnedToBottom {
                            scrollToBottom(proxy: proxy, id: "runio-bottom")
                        }
                    }
                    .onChange(of: workspace.runIOEntries.last?.text.count) { _, _ in
                        if runIOPinnedToBottom {
                            scrollToBottom(proxy: proxy, id: "runio-bottom")
                        }
                    }

                    if !runIOPinnedToBottom && !workspace.runIOEntries.isEmpty {
                        jumpToBottomButton {
                            runIOPinnedToBottom = true
                            scrollToBottom(proxy: proxy, id: "runio-bottom")
                        }
                    }
                }
            }

            if let req = workspace.inlineInputRequest {
                Divider()
                stdinInputBar(for: req)
            }
        }
        .task(id: workspace.inlineInputRequest?.requestId) {
            guard workspace.inlineInputRequest != nil else { return }
            inlineInputText = ""
            inlineValidationError = nil
            try? await Task.sleep(for: .milliseconds(25))
            inlineInputFocused = true
        }
    }

    // MARK: - Console Entry Styling

    @ViewBuilder
    private func consoleEntryRow(_ entry: ConsoleEntry, baseFontSize: CGFloat) -> some View {
        let displayText = trimmedEntryText(entry)
        switch entry.kind {
        case .stdout:
            Text(displayText)
                .font(workspace.monoFont(baseFontSize))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .stdinEcho:
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text("›")
                    .font(workspace.monoFont(baseFontSize, weight: .bold))
                    .foregroundStyle(theme.accentColor.opacity(0.85))
                Text(displayText)
                    .font(workspace.monoFont(baseFontSize))
                    .foregroundStyle(theme.accentColor)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .stderr:
            Text(displayText)
                .font(workspace.monoFont(baseFontSize))
                .foregroundStyle(.red)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .systemBanner:
            Text(displayText)
                .font(workspace.monoFont(baseFontSize - 0.5).italic())
                .foregroundStyle(theme.mutedTextColor)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .info:
            Text(displayText)
                .font(workspace.monoFont(baseFontSize))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func trimmedEntryText(_ entry: ConsoleEntry) -> String {
        var text = entry.text
        if entry.kind == .systemBanner {
            text = text.trimmingCharacters(in: .newlines)
        } else if text.hasSuffix("\n") {
            text.removeLast()
        }
        return text
    }

    private func jumpToBottomButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label("Jump to Bottom", systemImage: "arrow.down.to.line")
                .font(workspace.uiFont(11, weight: .semibold))
                .foregroundStyle(theme.accentButtonForegroundColor)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(theme.accentColor, in: Capsule())
                .shadow(color: Color.black.opacity(0.32), radius: 5, y: 2)
        }
        .buttonStyle(.plain)
        .padding(10)
        .accessibilityLabel("Jump to bottom of console output")
    }

    private func scrollToBottom(proxy: ScrollViewProxy, id: String) {
        if reduceMotion {
            proxy.scrollTo(id, anchor: .bottom)
        } else {
            withAnimation(.easeOut(duration: 0.14)) {
                proxy.scrollTo(id, anchor: .bottom)
            }
        }
    }

    // MARK: - Stdin Input Bar

    private func stdinTypeBadge(for req: PendingInputRequest) -> String {
        switch req.kind.lowercased() {
        case "int": return "INT"
        case "float": return "FLOAT"
        case "double": return "DOUBLE"
        case "char": return "CHAR"
        case "string":
            return req.maxLength > 0 ? "STR max \(req.maxLength)" : "STR"
        default:
            return req.kind.uppercased()
        }
    }

    private func stdinInputBar(for req: PendingInputRequest) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(stdinTypeBadge(for: req))
                    .font(workspace.monoFont(10, weight: .bold))
                    .foregroundStyle(theme.accentButtonForegroundColor)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2.5)
                    .background(theme.accentColor, in: RoundedRectangle(cornerRadius: 5, style: .continuous))

                Image(systemName: "chevron.right")
                    .font(workspace.monoFont(12, weight: .bold))
                    .foregroundStyle(theme.accentColor)

                TextField(req.prompt, text: $inlineInputText)
                    .textFieldStyle(.plain)
                    .font(workspace.monoFont(12.5))
                    .focused($inlineInputFocused)
                    .onSubmit {
                        submitStdin(for: req)
                    }
                    .onChange(of: inlineInputText) { _, newValue in
                        if inlineValidationError != nil {
                            inlineValidationError = nil
                        }
                        if req.kind == "char", newValue.count >= 1 {
                            let firstChar = String(newValue.prefix(1))
                            inlineInputText = ""
                            inlineValidationError = nil
                            workspace.submitInput(requestId: req.requestId, value: firstChar, cancelled: false)
                        }
                    }

                Button {
                    submitStdin(for: req)
                } label: {
                    Text("Send")
                        .font(workspace.uiFont(11.5, weight: .semibold))
                        .foregroundStyle(theme.accentButtonForegroundColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(theme.accentColor, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Submit stdin input to MIPS program")
                .accessibilityLabel("Send stdin input")

                Button {
                    inlineInputText = ""
                    inlineValidationError = nil
                    Task { await workspace.stopExecution() }
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                        .font(workspace.uiFont(11.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(.red)
                .help("Cancel input and stop program execution (⌘.)")
                .accessibilityLabel("Stop execution and cancel stdin")
            }

            if let err = inlineValidationError {
                Text(err)
                    .font(workspace.uiFont(11, weight: .medium))
                    .foregroundStyle(.red)
                    .padding(.leading, 4)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(theme.accentColor.opacity(0.12))
    }

    private func submitStdin(for req: PendingInputRequest) {
        let kind = req.kind.lowercased()

        // Fix readChar Enter crash: submit "\n" when pressing Enter on empty char input
        if kind == "char" {
            let val = inlineInputText.isEmpty ? "\n" : String(inlineInputText.prefix(1))
            inlineInputText = ""
            inlineValidationError = nil
            workspace.submitInput(requestId: req.requestId, value: val, cancelled: false)
            return
        }

        // Strict inline validation for numeric syscalls
        switch kind {
        case "int":
            switch MarsFormat.parseInt32Strict(inlineInputText) {
            case .success(let int32Val):
                inlineInputText = ""
                inlineValidationError = nil
                workspace.submitInput(requestId: req.requestId, value: String(int32Val), cancelled: false)
            case .failure(let err):
                inlineValidationError = err.localizedDescription
            }

        case "float":
            switch MarsFormat.parseFloatStrict(inlineInputText) {
            case .success(let fVal):
                let payload: String
                if fVal.isNaN { payload = "NaN" }
                else if fVal == .infinity { payload = "Infinity" }
                else if fVal == -.infinity { payload = "-Infinity" }
                else { payload = inlineInputText.trimmingCharacters(in: .whitespacesAndNewlines) }
                inlineInputText = ""
                inlineValidationError = nil
                workspace.submitInput(requestId: req.requestId, value: payload, cancelled: false)
            case .failure(let err):
                inlineValidationError = err.localizedDescription
            }

        case "double":
            switch MarsFormat.parseDoubleStrict(inlineInputText) {
            case .success(let dVal):
                let payload: String
                if dVal.isNaN { payload = "NaN" }
                else if dVal == .infinity { payload = "Infinity" }
                else if dVal == -.infinity { payload = "-Infinity" }
                else { payload = inlineInputText.trimmingCharacters(in: .whitespacesAndNewlines) }
                inlineInputText = ""
                inlineValidationError = nil
                workspace.submitInput(requestId: req.requestId, value: payload, cancelled: false)
            case .failure(let err):
                inlineValidationError = err.localizedDescription
            }

        default:
            let val = inlineInputText
            inlineInputText = ""
            inlineValidationError = nil
            workspace.submitInput(requestId: req.requestId, value: val, cancelled: false)
        }
    }

    private func copyActiveConsoleText() {
        let text = activeTabFullText
        guard !text.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        showCopiedFeedback = true
        copiedFeedbackTask?.cancel()
        copiedFeedbackTask = Task {
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled else { return }
            showCopiedFeedback = false
        }
    }
}
