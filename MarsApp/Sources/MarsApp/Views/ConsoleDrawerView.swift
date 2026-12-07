import SwiftUI
import AppKit

public struct ConsoleDrawerView: View {
    @Bindable var workspace: MarsWorkspace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var controlActiveState

    @ViewState private var inlineInputText: String = ""
    @ViewState private var inlineValidationError: String? = nil
    @FocusState private var inlineInputFocused: Bool

    @ViewState private var messagesPinnedToBottom: Bool = true
    @ViewState private var runIOPinnedToBottom: Bool = true
    @ViewState private var showCopiedFeedback: Bool = false
    @ViewState private var copiedFeedbackTask: Task<Void, Never>? = nil
    @ViewState private var hoveredErrorId: UUID? = nil
    @ViewState private var seenMessagesRevision: Int = 0
    @ViewState private var seenRunIORevision: Int = 0

    private var theme: MarsTheme { workspace.activeTheme }
    private var glassStyle: MarsGlassStyle { workspace.settings.glassStyle }
    private var s: CGFloat { workspace.uiScale }

    private var hasUnreadMessages: Bool {
        workspace.activeConsoleTab != .messages
            && workspace.marsMessagesRevision > seenMessagesRevision
            && !workspace.marsMessageEntries.isEmpty
    }

    private var hasUnreadRunIO: Bool {
        workspace.activeConsoleTab != .runIO
            && workspace.runIORevision > seenRunIORevision
            && !workspace.runIOEntries.isEmpty
    }

    private var isActiveTabEmpty: Bool {
        workspace.activeConsoleTab == .messages ? workspace.marsMessageEntries.isEmpty : workspace.runIOEntries.isEmpty
    }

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

                if hasUnreadRunIO {
                    Button {
                        workspace.activeConsoleTab = .runIO
                    } label: {
                        HStack(spacing: 4) {
                            Circle().fill(theme.accentColor).frame(width: 6, height: 6)
                            Text("New Output")
                        }
                        .font(workspace.uiFont(10.5, weight: .semibold))
                        .foregroundStyle(theme.accentColor)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(theme.accentColor.opacity(0.15), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("New stdout arrived in Run I/O — click to view")
                } else if hasUnreadMessages {
                    Button {
                        workspace.activeConsoleTab = .messages
                    } label: {
                        HStack(spacing: 4) {
                            Circle().fill(Color.orange).frame(width: 6, height: 6)
                            Text("New Msg")
                        }
                        .font(workspace.uiFont(10.5, weight: .semibold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.orange.opacity(0.15), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("New assembler/simulator messages — click to view")
                }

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
                .disabled(isActiveTabEmpty)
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
            .marsGlassBar(theme: theme, style: glassStyle, topSpecular: false)

            Divider()

            if workspace.activeConsoleTab == .messages {
                marsMessagesView
                    .background(theme.canvasColor)
            } else {
                runIOView
                    .background(theme.canvasColor)
            }
        }
        .background(Color.clear)
        .onAppear {
            seenMessagesRevision = workspace.marsMessagesRevision
            seenRunIORevision = workspace.runIORevision
        }
        .onChange(of: workspace.activeConsoleTab) { _, tab in
            if tab == .messages {
                seenMessagesRevision = workspace.marsMessagesRevision
            } else {
                seenRunIORevision = workspace.runIORevision
            }
        }
        .onChange(of: workspace.marsMessagesRevision) { _, rev in
            if workspace.activeConsoleTab == .messages {
                seenMessagesRevision = rev
            }
        }
        .onChange(of: workspace.runIORevision) { _, rev in
            if workspace.activeConsoleTab == .runIO {
                seenRunIORevision = rev
            }
        }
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
                                    let isHovered = (hoveredErrorId == err.id)
                                    let errTint: Color = err.isWarning ? .orange : .red
                                    Button {
                                        workspace.jumpToError(err)
                                    } label: {
                                        HStack(alignment: .top, spacing: 8) {
                                            Image(systemName: err.isWarning ? "exclamationmark.triangle.fill" : "xmark.circle.fill")
                                                .foregroundStyle(errTint)
                                                .font(workspace.uiFont(12))
                                                .padding(.top, 2)
                                            VStack(alignment: .leading, spacing: 2) {
                                                HStack(spacing: 6) {
                                                    if err.line > 0 {
                                                        Text("Line \(err.line)\(err.position > 0 ? ":\(err.position)" : "")")
                                                            .font(workspace.monoFont(11, weight: .semibold))
                                                            .foregroundStyle(errTint)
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
                                                    .foregroundStyle(isHovered ? errTint : .secondary)
                                            }
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6.5)
                                        .background(
                                            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                                .fill(errTint.opacity(isHovered ? 0.18 : 0.11))
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                                .strokeBorder(errTint.opacity(isHovered ? 0.45 : 0.18), lineWidth: 0.75)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .onHover { hovering in
                                        hoveredErrorId = hovering ? err.id : (hoveredErrorId == err.id ? nil : hoveredErrorId)
                                    }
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
                .scrollEdgeEffectStyle(.soft, for: .top)
                .onScrollGeometryChange(for: Bool.self) { geo in
                    geo.contentOffset.y + geo.containerSize.height >= geo.contentSize.height - 28
                } action: { _, isAtBottom in
                    messagesPinnedToBottom = isAtBottom
                }
                .onChange(of: workspace.marsMessagesRevision) { _, _ in
                    if messagesPinnedToBottom {
                        scrollToBottom(proxy: proxy, id: "messages-bottom", animate: !workspace.executionState.running)
                    }
                }

                if !messagesPinnedToBottom && !workspace.marsMessageEntries.isEmpty {
                    jumpToBottomButton {
                        messagesPinnedToBottom = true
                        scrollToBottom(proxy: proxy, id: "messages-bottom")
                    }
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: messagesPinnedToBottom)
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
                    .scrollEdgeEffectStyle(.soft, for: .top)
                    .onScrollGeometryChange(for: Bool.self) { geo in
                        geo.contentOffset.y + geo.containerSize.height >= geo.contentSize.height - 28
                    } action: { _, isAtBottom in
                        runIOPinnedToBottom = isAtBottom
                    }
                    .onChange(of: workspace.runIORevision) { _, _ in
                        if runIOPinnedToBottom {
                            scrollToBottom(proxy: proxy, id: "runio-bottom", animate: !workspace.executionState.running)
                        }
                    }

                    if !runIOPinnedToBottom && !workspace.runIOEntries.isEmpty {
                        jumpToBottomButton {
                            runIOPinnedToBottom = true
                            scrollToBottom(proxy: proxy, id: "runio-bottom")
                        }
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: runIOPinnedToBottom)
            }

            if let req = workspace.inlineInputRequest {
                stdinInputBar(for: req)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 8)
                    .padding(.top, 2)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: workspace.inlineInputRequest?.requestId)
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
                .foregroundStyle(theme.prominentForeground(for: controlActiveState))
        }
        .buttonStyle(.glassProminent)
        .controlSize(.small)
        .shadow(color: Color.black.opacity(0.32), radius: 8, y: 3)
        .padding(10)
        .accessibilityLabel("Jump to bottom of console output")
    }

    private func scrollToBottom(proxy: ScrollViewProxy, id: String, animate: Bool = true) {
        if reduceMotion || !animate {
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

                GlassEffectContainer(spacing: 6) {
                    HStack(spacing: 6) {
                        Button {
                            submitStdin(for: req)
                        } label: {
                            Text("Send")
                                .font(workspace.uiFont(11.5, weight: .semibold))
                                .foregroundStyle(theme.prominentForeground(for: controlActiveState))
                        }
                        .buttonStyle(.glassProminent)
                        .controlSize(.small)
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
                        .buttonStyle(.glass)
                        .controlSize(.small)
                        .tint(.red)
                        .help("Cancel input and stop program execution (⌘.)")
                        .accessibilityLabel("Stop execution and cancel stdin")
                    }
                }
            }

            if let err = inlineValidationError {
                Text(err)
                    .font(workspace.uiFont(11, weight: .medium))
                    .foregroundStyle(.red)
                    .padding(.leading, 4)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .marsFloatingGlass(
            theme: theme,
            style: glassStyle,
            cornerRadius: 11,
            tintColor: theme.accentColor,
            tintOpacityOverride: 0.16,
            accentRim: theme.accentColor,
            shadowRadius: 10,
            shadowY: 3
        )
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
