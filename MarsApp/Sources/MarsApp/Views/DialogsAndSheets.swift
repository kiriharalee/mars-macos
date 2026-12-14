import SwiftUI
import AppKit

// MARK: - Dump Memory Sheet (all MARS segments & dump formats)

public struct DumpMemorySheetView: View {
    @Bindable var workspace: MarsWorkspace
    @Environment(\.dismiss) private var dismiss
    @ViewState private var selectedSegmentId: String = ""
    @ViewState private var selectedFormatId: String = "HexText"
    @ViewState private var errorMessage: String? = nil
    @ViewState private var isDumping: Bool = false

    private static let udLastSegmentKey = "mars.dump.lastSegment"
    private static let udLastFormatKey = "mars.dump.lastFormat"
    private static let udLastDirectoryKey = "mars.dump.lastDirectory"

    private var selectedSegment: DumpSegmentInfo? {
        workspace.dumpSegments.first(where: { $0.id == selectedSegmentId }) ?? workspace.dumpSegments.first
    }

    private var selectedFormat: DumpFormatInfo? {
        workspace.dumpFormats.first(where: { $0.id == selectedFormatId }) ?? workspace.dumpFormats.first
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                MarsGlassIconBadge(systemName: "square.and.arrow.down.on.square", tint: workspace.activeTheme.accentColor, size: 40, iconSize: 18, cornerRadius: 11)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Dump Memory to File")
                        .font(.title3.weight(.semibold))
                    Text("Export assembled machine code or data in any official MARS dump format.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if workspace.dumpSegments.isEmpty {
                ContentUnavailableView(
                    "Nothing to Dump",
                    systemImage: "memorychip",
                    description: Text("Assemble a MIPS program first so .text or .data memory is populated.")
                )
                .frame(height: 140)
            } else {
                Form {
                    Picker("Memory Segment", selection: $selectedSegmentId) {
                        ForEach(workspace.dumpSegments) { seg in
                            Text(seg.label).tag(seg.id)
                        }
                    }

                    Picker("Dump Format", selection: $selectedFormatId) {
                        ForEach(workspace.dumpFormats) { fmt in
                            Text(fmt.name).tag(fmt.id)
                        }
                    }

                    if let fmt = selectedFormat {
                        LabeledContent("Description") {
                            Text(fmt.description)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                }
                .formStyle(.grouped)
                .frame(minHeight: 150, maxHeight: 240)
                .onChange(of: selectedSegmentId) { _, _ in
                    errorMessage = nil
                }
                .onChange(of: selectedFormatId) { _, _ in
                    errorMessage = nil
                }
            }

            if let err = errorMessage {
                Label(err, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                if isDumping {
                    ProgressView()
                        .controlSize(.small)
                    Text("Dumping memory…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        Button("Cancel") { dismiss() }
                            .buttonStyle(.glass)
                            .keyboardShortcut(.cancelAction)
                            .disabled(isDumping)
                        Button {
                            chooseFileAndDump()
                        } label: {
                            Text("Dump to File…")
                                .foregroundStyle(workspace.activeTheme.accentButtonForegroundColor)
                        }
                        .buttonStyle(.glassProminent)
                        .disabled(selectedSegment == nil || selectedFormat == nil || isDumping)
                        .keyboardShortcut(.defaultAction)
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 480)
        .onAppear {
            let ud = UserDefaults.standard
            let savedSeg = ud.string(forKey: Self.udLastSegmentKey)
            let savedFmt = ud.string(forKey: Self.udLastFormatKey)
            if let savedSeg, workspace.dumpSegments.contains(where: { $0.id == savedSeg }) {
                selectedSegmentId = savedSeg
            } else {
                selectedSegmentId = workspace.dumpSegments.first?.id ?? ""
            }
            if let savedFmt, workspace.dumpFormats.contains(where: { $0.id == savedFmt }) {
                selectedFormatId = savedFmt
            } else {
                selectedFormatId = workspace.dumpFormats.first?.id ?? "HexText"
            }
            errorMessage = nil
        }
    }

    private func chooseFileAndDump() {
        guard !isDumping, let seg = selectedSegment, let fmt = selectedFormat else { return }
        errorMessage = nil
        isDumping = true

        Task { @MainActor in
            defer { isDumping = false }

            let panel = NSSavePanel()
            panel.title = "Dump \(seg.name) (\(fmt.name))"
            let ext: String
            if !fmt.fileExtension.isEmpty {
                ext = fmt.fileExtension
            } else if fmt.commandDescriptor == "Binary" {
                ext = "bin"
            } else {
                ext = "txt"
            }
            panel.nameFieldStringValue = "mars_\(seg.name.replacingOccurrences(of: ".", with: "")).\(ext)"

            let ud = UserDefaults.standard
            if let dirPath = ud.string(forKey: Self.udLastDirectoryKey), !dirPath.isEmpty {
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: dirPath, isDirectory: &isDir), isDir.boolValue {
                    panel.directoryURL = URL(fileURLWithPath: dirPath, isDirectory: true)
                }
            }

            let response = await panel.begin()
            guard response == .OK, let url = panel.url else { return }

            ud.set(seg.id, forKey: Self.udLastSegmentKey)
            ud.set(fmt.id, forKey: Self.udLastFormatKey)
            ud.set(url.deletingLastPathComponent().path, forKey: Self.udLastDirectoryKey)

            let err = await workspace.performDumpMemory(segment: seg, format: fmt, outputURL: url)
            if let err {
                errorMessage = err
            } else {
                dismiss()
            }
        }
    }
}

// MARK: - Syscall Popup Input Sheet (syscalls 5, 6, 7, 8, 12 when Popup Input is enabled)

public struct SyscallPopupInputSheet: View {
    let request: PendingInputRequest
    let onSubmit: (String?, Bool) -> Void
    let onStop: () -> Void
    @ViewState private var inputText: String = ""
    @ViewState private var validationError: String? = nil
    @ViewState private var didRespond: Bool = false
    @FocusState private var fieldFocused: Bool

    private var showsCharLimit: Bool {
        request.kind == "string" && request.maxLength > 0
    }

    private var maxEditableChars: Int {
        max(0, request.maxLength - 1)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                MarsGlassIconBadge(systemName: "keyboard.badge.ellipsis", tint: MarsWorkspace.shared.activeTheme.accentColor, size: 38, iconSize: 17, cornerRadius: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text("MIPS Program Input")
                        .font(.headline)
                    Text(request.prompt)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                TextField("Enter \(request.kind) value…", text: $inputText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 13, design: .monospaced))
                    .focused($fieldFocused)
                    .onSubmit {
                        attemptSubmit()
                    }
                    .onChange(of: inputText) { _, _ in
                        validationError = nil
                    }

                if showsCharLimit {
                    HStack {
                        Text("Buffer limit: \(request.maxLength) bytes (up to \(maxEditableChars) chars + NUL)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(inputText.count)/\(maxEditableChars)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(inputText.count > maxEditableChars ? .orange : .secondary)
                    }
                }

                if let err = validationError {
                    Label(err, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            HStack {
                Button {
                    didRespond = true
                    onStop()
                } label: {
                    Label("Stop Program", systemImage: "stop.fill")
                }
                .buttonStyle(.bordered)
                .tint(.red)
                .help("Abort input and stop program execution (⌘. / F11)")

                Spacer()
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        Button("Cancel") {
                            sendResponse(value: nil, cancelled: true)
                        }
                        .buttonStyle(.glass)
                        .keyboardShortcut(.cancelAction)
                        Button {
                            attemptSubmit()
                        } label: {
                            Text("OK")
                                .foregroundStyle(MarsWorkspace.shared.activeTheme.accentButtonForegroundColor)
                        }
                        .buttonStyle(.glassProminent)
                        .keyboardShortcut(.defaultAction)
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 420)
        .interactiveDismissDisabled(true)
        .onAppear {
            fieldFocused = true
        }
        .onDisappear {
            if !didRespond {
                sendResponse(value: nil, cancelled: true)
            }
        }
    }

    private func attemptSubmit() {
        switch validateAndNormalizeInput(inputText, kind: request.kind) {
        case .invalid(let err):
            validationError = err
        case .valid(let normalized):
            sendResponse(value: normalized, cancelled: false)
        }
    }

    private func sendResponse(value: String?, cancelled: Bool) {
        guard !didRespond else { return }
        didRespond = true
        onSubmit(value, cancelled)
    }
}

// MARK: - Syscall Dialog Sheet (syscalls 50-59: Confirm, InputDialog, MessageDialog)

public struct SyscallDialogSheet: View {
    let request: PendingDialogRequest
    let onReply: (String?, Bool, Int) -> Void
    let onStop: () -> Void
    @ViewState private var inputText: String = ""
    @ViewState private var validationError: String? = nil
    @ViewState private var didRespond: Bool = false
    @FocusState private var inputFocused: Bool

    private var iconName: String {
        switch request.kind {
        case "confirm": return "questionmark.circle.fill"
        case "input": return "text.cursor"
        default:
            switch request.messageType {
            case 0: return "xmark.octagon.fill"
            case 2: return "exclamationmark.triangle.fill"
            case 3: return "questionmark.circle.fill"
            default: return "info.circle.fill"
            }
        }
    }

    private var iconColor: Color {
        switch request.kind {
        case "confirm": return .blue
        case "input": return .accentColor
        default:
            switch request.messageType {
            case 0: return .red
            case 2: return .orange
            case 3: return .blue
            default: return .accentColor
            }
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: iconName)
                    .font(.system(size: 28))
                    .foregroundStyle(iconColor)
                VStack(alignment: .leading, spacing: 6) {
                    Text(titleText)
                        .font(.headline)
                    ScrollView {
                        Text(request.message)
                            .font(.body)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 260)
                }
            }

            if request.kind == "input" {
                VStack(alignment: .leading, spacing: 6) {
                    TextField("Enter \(request.expectedKind)…", text: $inputText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 13, design: .monospaced))
                        .focused($inputFocused)
                        .onSubmit {
                            attemptInputReply()
                        }
                        .onChange(of: inputText) { _, _ in
                            validationError = nil
                        }
                    if let err = validationError {
                        Label(err, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }

            HStack {
                Button {
                    didRespond = true
                    onStop()
                } label: {
                    Label("Stop Program", systemImage: "stop.fill")
                }
                .buttonStyle(.bordered)
                .tint(.red)
                .help("Dismiss dialog and stop program execution (⌘. / F11)")

                Spacer()
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        let promFg = MarsWorkspace.shared.activeTheme.accentButtonForegroundColor
                        if request.kind == "confirm" {
                            Button("Cancel") { sendReply(value: nil, cancelled: true, buttonIndex: 2) }
                                .buttonStyle(.glass)
                                .keyboardShortcut(.cancelAction)
                            Button("No") { sendReply(value: nil, cancelled: false, buttonIndex: 1) }
                                .buttonStyle(.glass)
                            Button {
                                sendReply(value: nil, cancelled: false, buttonIndex: 0)
                            } label: {
                                Text("Yes").foregroundStyle(promFg)
                            }
                            .buttonStyle(.glassProminent)
                            .keyboardShortcut(.defaultAction)
                        } else if request.kind == "input" {
                            Button("Cancel") { sendReply(value: nil, cancelled: true, buttonIndex: 2) }
                                .buttonStyle(.glass)
                                .keyboardShortcut(.cancelAction)
                            Button {
                                attemptInputReply()
                            } label: {
                                Text("OK").foregroundStyle(promFg)
                            }
                            .buttonStyle(.glassProminent)
                            .keyboardShortcut(.defaultAction)
                        } else {
                            Button {
                                sendReply(value: nil, cancelled: false, buttonIndex: 0)
                            } label: {
                                Text("OK").foregroundStyle(promFg)
                            }
                            .buttonStyle(.glassProminent)
                            .keyboardShortcut(.defaultAction)
                            .background {
                                Button("") { sendReply(value: nil, cancelled: false, buttonIndex: 0) }
                                    .keyboardShortcut(.cancelAction)
                                    .opacity(0)
                                    .frame(width: 0, height: 0)
                                    .allowsHitTesting(false)
                            }
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 440)
        .interactiveDismissDisabled(true)
        .onAppear {
            if request.kind == "input" {
                inputFocused = true
            }
        }
        .onDisappear {
            if !didRespond {
                if request.kind == "message" {
                    sendReply(value: nil, cancelled: false, buttonIndex: 0)
                } else {
                    sendReply(value: nil, cancelled: true, buttonIndex: 2)
                }
            }
        }
    }

    private func attemptInputReply() {
        switch validateAndNormalizeInput(inputText, kind: request.expectedKind) {
        case .invalid(let err):
            validationError = err
        case .valid(let normalized):
            sendReply(value: normalized, cancelled: false, buttonIndex: 0)
        }
    }

    private func sendReply(value: String?, cancelled: Bool, buttonIndex: Int) {
        guard !didRespond else { return }
        didRespond = true
        onReply(value, cancelled, buttonIndex)
    }

    private var titleText: String {
        switch request.kind {
        case "confirm": return "MIPS Confirm Dialog (Syscall 50)"
        case "input": return "MIPS Input Dialog (\(request.expectedKind.capitalized))"
        default: return "MIPS Message Dialog"
        }
    }
}

private enum NormalizedInputResult {
    case valid(String)
    case invalid(String)
}

private func validateAndNormalizeInput(_ raw: String, kind: String) -> NormalizedInputResult {
    switch kind.lowercased() {
    case "int", "integer":
        switch MarsFormat.parseInt32Strict(raw) {
        case .success(let value):
            return .valid(String(value))
        case .failure(let err):
            return .invalid(err.errorDescription ?? "Enter a valid 32-bit integer.")
        }
    case "float":
        switch MarsFormat.parseFloatStrict(raw) {
        case .success(let value):
            if value.isNaN { return .valid("NaN") }
            if value.isInfinite { return .valid(value > 0 ? "Infinity" : "-Infinity") }
            return .valid(raw.trimmingCharacters(in: .whitespacesAndNewlines))
        case .failure(let err):
            return .invalid(err.errorDescription ?? "Enter a valid 32-bit floating-point number.")
        }
    case "double":
        switch MarsFormat.parseDoubleStrict(raw) {
        case .success(let value):
            if value.isNaN { return .valid("NaN") }
            if value.isInfinite { return .valid(value > 0 ? "Infinity" : "-Infinity") }
            return .valid(raw.trimmingCharacters(in: .whitespacesAndNewlines))
        case .failure(let err):
            return .invalid(err.errorDescription ?? "Enter a valid 64-bit floating-point number.")
        }
    case "char":
        return .valid(raw.isEmpty ? "\n" : String(raw.prefix(1)))
    default:
        return .valid(raw)
    }
}

// MARK: - Starter Templates Sheet

public struct TemplateChooserSheet: View {
    @Bindable var workspace: MarsWorkspace
    @Environment(\.dismiss) private var dismiss
    @ViewState private var hoveredTemplateId: UUID? = nil

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("New MIPS Assembly Program")
                        .font(.title3.weight(.semibold))
                    Text("Choose a starter template to explore MARS on macOS.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            ScrollView {
                VStack(spacing: 8) {
                    ForEach(MipsTemplate.all) { tpl in
                        let isHovered = (hoveredTemplateId == tpl.id)
                        Button {
                            workspace.newDocument(from: tpl)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                MarsGlassIconBadge(systemName: "doc.text.fill", tint: workspace.activeTheme.accentColor, size: 34, iconSize: 15, cornerRadius: 9)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tpl.name)
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                    Text(tpl.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(tpl.filename)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(12)
                            .background(
                                Color.primary.opacity(isHovered ? 0.11 : 0.05),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(isHovered ? Color.accentColor.opacity(0.6) : Color.clear, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in
                            hoveredTemplateId = hovering ? tpl.id : (hoveredTemplateId == tpl.id ? nil : hoveredTemplateId)
                        }
                    }
                }
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .frame(maxHeight: 360)
        }
        .padding(20)
        .frame(width: 500)
    }
}

// MARK: - Go to Line Sheet

public struct GoToLineSheet: View {
    @Bindable var workspace: MarsWorkspace
    @Environment(\.dismiss) private var dismiss
    @ViewState private var lineText: String = ""
    @ViewState private var errorText: String? = nil
    @FocusState private var lineFieldFocused: Bool

    private var totalLines: Int {
        guard let content = workspace.activeDocument?.content, !content.isEmpty else { return 1 }
        return max(1, content.reduce(1) { $0 + ($1 == "\n" ? 1 : 0) })
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Go to Line")
                    .font(.headline)
                Spacer()
                Text("1–\(totalLines)")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 5) {
                TextField("Line number (1–\(totalLines))", text: $lineText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 13, design: .monospaced))
                    .focused($lineFieldFocused)
                    .onSubmit { go() }
                    .onChange(of: lineText) { _, _ in
                        errorText = nil
                    }

                if let err = errorText {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Spacer()
                    Button("Cancel") { dismiss() }
                        .buttonStyle(.glass)
                        .keyboardShortcut(.cancelAction)
                    Button {
                        go()
                    } label: {
                        Text("Go")
                            .foregroundStyle(workspace.activeTheme.accentButtonForegroundColor)
                    }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(18)
        .frame(width: 300)
        .onAppear {
            if let cur = workspace.activeDocument?.cursorLine, cur > 0 {
                lineText = "\(cur)"
            }
            lineFieldFocused = true
        }
    }

    private func go() {
        let trimmed = lineText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorText = "Enter a line number between 1 and \(totalLines)."
            return
        }
        guard let n = Int(trimmed) else {
            errorText = "'\(trimmed)' is not a valid line number."
            return
        }
        guard n >= 1 && n <= totalLines else {
            errorText = "Line \(n) is out of range (valid: 1–\(totalLines))."
            return
        }
        workspace.activeDocument?.jumpTo(line: n)
        workspace.mode = .edit
        dismiss()
    }
}

// MARK: - About MARS Sheet

public struct AboutMarsSheet: View {
    let version: String
    @Environment(\.dismiss) private var dismiss

    public var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 96, height: 96)

            Text("MARS for macOS")
                .font(.title2.weight(.bold))

            Text("MIPS Assembler and Runtime Simulator • Engine \(version)")
                .font(.callout)
                .foregroundStyle(.secondary)

            Text("Based on MARS 4.5 by Pete Sanderson and Kenneth Vollmar.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)

            Text("I made this unofficial side project for fun. It comes as is, without warranty. Use it at your own risk. To the extent permitted by law, I’m not responsible for incorrect results, lost work, or other damage caused by using it.")
                .font(.callout)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Divider()

            HStack {
                if let licenses = Bundle.main.url(forResource: "licenses", withExtension: nil) {
                    Button("Show Licenses") {
                        NSWorkspace.shared.open(licenses)
                    }
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Text("Done")
                        .foregroundStyle(MarsWorkspace.shared.activeTheme.accentButtonForegroundColor)
                }
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
                    .background {
                        Button("") { dismiss() }
                            .keyboardShortcut(.cancelAction)
                            .opacity(0)
                            .frame(width: 0, height: 0)
                            .allowsHitTesting(false)
                    }
            }
        }
        .padding(24)
        .frame(width: 400)
    }
}
