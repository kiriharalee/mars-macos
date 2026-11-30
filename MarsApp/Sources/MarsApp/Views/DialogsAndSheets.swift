import SwiftUI
import AppKit

// MARK: - Dump Memory Sheet (all MARS segments & dump formats)

public struct DumpMemorySheetView: View {
    @Bindable var workspace: MarsWorkspace
    @Environment(\.dismiss) private var dismiss
    @ViewState private var selectedSegmentId: String = ""
    @ViewState private var selectedFormatId: String = "HexText"
    @ViewState private var errorMessage: String? = nil

    private var selectedSegment: DumpSegmentInfo? {
        workspace.dumpSegments.first(where: { $0.id == selectedSegmentId }) ?? workspace.dumpSegments.first
    }

    private var selectedFormat: DumpFormatInfo? {
        workspace.dumpFormats.first(where: { $0.id == selectedFormatId }) ?? workspace.dumpFormats.first
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(systemName: "square.and.arrow.down.on.square")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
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
                .scrollDisabled(true)
            }

            if let err = errorMessage {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Dump to File…") {
                    chooseFileAndDump()
                }
                .buttonStyle(.glassProminent)
                .disabled(selectedSegment == nil || selectedFormat == nil)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480)
        .onAppear {
            selectedSegmentId = workspace.dumpSegments.first?.id ?? ""
            selectedFormatId = workspace.dumpFormats.first?.id ?? "HexText"
        }
    }

    private func chooseFileAndDump() {
        guard let seg = selectedSegment, let fmt = selectedFormat else { return }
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
        if panel.runModal() == .OK, let url = panel.url {
            Task {
                let err = await workspace.performDumpMemory(segment: seg, format: fmt, outputURL: url)
                if let err {
                    errorMessage = err
                } else {
                    dismiss()
                }
            }
        }
    }
}

// MARK: - Syscall Popup Input Sheet (syscalls 5, 6, 7, 8, 12 when Popup Input is enabled)

public struct SyscallPopupInputSheet: View {
    let request: PendingInputRequest
    let onSubmit: (String?, Bool) -> Void
    @ViewState private var inputText: String = ""

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "keyboard.badge.ellipsis")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("MIPS Program Input")
                        .font(.headline)
                    Text(request.prompt)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            TextField("Enter \(request.kind) value…", text: $inputText)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 13, design: .monospaced))
                .onSubmit {
                    onSubmit(inputText, false)
                }

            HStack {
                Spacer()
                Button("Cancel") {
                    onSubmit(nil, true)
                }
                .keyboardShortcut(.cancelAction)
                Button("OK") {
                    onSubmit(inputText, false)
                }
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 400)
    }
}

// MARK: - Syscall Dialog Sheet (syscalls 50-59: Confirm, InputDialog, MessageDialog)

public struct SyscallDialogSheet: View {
    let request: PendingDialogRequest
    let onReply: (String?, Bool, Int) -> Void
    @ViewState private var inputText: String = ""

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
                VStack(alignment: .leading, spacing: 4) {
                    Text(titleText)
                        .font(.headline)
                    Text(request.message)
                        .font(.body)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if request.kind == "input" {
                TextField("Enter \(request.expectedKind)…", text: $inputText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 13, design: .monospaced))
                    .onSubmit {
                        onReply(inputText, false, 0)
                    }
            }

            HStack {
                Spacer()
                if request.kind == "confirm" {
                    Button("Cancel") { onReply(nil, true, 2) }
                    Button("No") { onReply(nil, false, 1) }
                    Button("Yes") { onReply(nil, false, 0) }
                        .buttonStyle(.glassProminent)
                        .keyboardShortcut(.defaultAction)
                } else if request.kind == "input" {
                    Button("Cancel") { onReply(nil, true, 2) }
                        .keyboardShortcut(.cancelAction)
                    Button("OK") { onReply(inputText, false, 0) }
                        .buttonStyle(.glassProminent)
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button("OK") { onReply(nil, false, 0) }
                        .buttonStyle(.glassProminent)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(20)
        .frame(width: 420)
    }

    private var titleText: String {
        switch request.kind {
        case "confirm": return "MIPS Confirm Dialog (Syscall 50)"
        case "input": return "MIPS Input Dialog (\(request.expectedKind.capitalized))"
        default: return "MIPS Message Dialog"
        }
    }
}

// MARK: - Starter Templates Sheet

public struct TemplateChooserSheet: View {
    @Bindable var workspace: MarsWorkspace
    @Environment(\.dismiss) private var dismiss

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
            }

            VStack(spacing: 8) {
                ForEach(MipsTemplate.all) { tpl in
                    Button {
                        workspace.newDocument(from: tpl)
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "doc.text.fill")
                                .font(.title3)
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 28)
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
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}

// MARK: - Go to Line Sheet

public struct GoToLineSheet: View {
    @Bindable var workspace: MarsWorkspace
    @Environment(\.dismiss) private var dismiss
    @ViewState private var lineText: String = ""

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Go to Line")
                .font(.headline)
            TextField("Line number", text: $lineText)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 13, design: .monospaced))
                .onSubmit { go() }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Go") { go() }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 280)
    }

    private func go() {
        if let n = Int(lineText.trimmingCharacters(in: .whitespaces)), n > 0 {
            workspace.activeDocument?.jumpTo(line: n)
            workspace.mode = .edit
            dismiss()
        }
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

            Text("Native macOS Liquid Glass visual rewrite powered by the official MARS 4.5 Java assembler & simulator backend by Pete Sanderson and Kenneth Vollmar (MIT License).")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)

            Divider()

            HStack {
                Text("© 2003–2014 Pete Sanderson & Kenneth Vollmar")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 400)
    }
}
