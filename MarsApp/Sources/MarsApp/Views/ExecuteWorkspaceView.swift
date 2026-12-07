import SwiftUI
import AppKit

// MARK: - Execute Workspace Container

public struct ExecuteWorkspaceView: View {
    @Bindable var workspace: MarsWorkspace
    @Environment(\.controlActiveState) private var controlActiveState

    private var theme: MarsTheme { workspace.activeTheme }
    private var glassStyle: MarsGlassStyle { workspace.settings.glassStyle }
    private var s: CGFloat { workspace.uiScale }

    public var body: some View {
        if !workspace.executionState.assembled {
            notAssembledEmptyState
        } else {
            VSplitView {
                HSplitView {
                    TextSegmentPaneView(workspace: workspace)
                        .frame(minWidth: 320, maxWidth: .infinity, minHeight: 160, maxHeight: .infinity)

                    if workspace.settings.labelWindowVisibility {
                        LabelsPaneView(workspace: workspace)
                            .frame(
                                minWidth: min(230, 195 * s),
                                idealWidth: min(260, 215 * s),
                                maxWidth: max(250, 280 * s),
                                minHeight: 160,
                                maxHeight: .infinity
                            )
                    }
                }
                .frame(minHeight: 180)

                DataSegmentPaneView(workspace: workspace)
                    .frame(minWidth: 320, minHeight: 180)
            }
            .background(Color.clear)
        }
    }

    private var notAssembledEmptyState: some View {
        ZStack {
            MarsAmbientAuraBackground(theme: theme, glassStyle: glassStyle)

            VStack(spacing: 16) {
                MarsGlassIconBadge(
                    systemName: "hammer.fill",
                    tint: theme.accentColor,
                    size: 58 * s,
                    iconSize: 25 * s,
                    cornerRadius: 16
                )

                VStack(spacing: 6) {
                    Text("Program Not Assembled")
                        .font(workspace.uiFont(18, weight: .semibold))
                    Text("Assemble your MIPS program to inspect the Text Segment disassembly, Data Segment memory grid, symbols, and live register stepping.")
                        .font(workspace.uiFont(12.5))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 380 * s)
                }

                GlassEffectContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        Button {
                            Task { await workspace.assembleActiveDocument() }
                        } label: {
                            Label("Assemble Now", systemImage: "hammer.fill")
                                .foregroundStyle(theme.prominentForeground(for: controlActiveState))
                        }
                        .buttonStyle(.glassProminent)
                        .disabled(!workspace.backendReady || workspace.activeDocument == nil || workspace.isSimulatorCommandInFlight)

                        Button("Back to Editor") {
                            workspace.mode = .edit
                        }
                        .buttonStyle(.glass)
                    }
                }

                HStack(spacing: 14) {
                    Text("⌘B / F3 Assemble")
                    Text("•")
                    Text("⌘1 Editor")
                }
                .font(workspace.monoFont(10.5))
                .foregroundStyle(theme.mutedTextColor.opacity(0.85))
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 28)
            .marsFloatingGlass(theme: theme, style: glassStyle, cornerRadius: 20, shadowRadius: 24, shadowY: 10)
            .padding(24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Text Segment Pane

private struct TextSegmentPaneView: View {
    @Bindable var workspace: MarsWorkspace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var headerWidth: CGFloat = 420
    @ViewState private var editingAddress: Int? = nil

    private var theme: MarsTheme { workspace.activeTheme }
    private var s: CGFloat { workspace.uiScale }

    var body: some View {
        let minTableWidth = (36 + 96 + 94 + 195 + 205 + 64) * s
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Label("Text Segment", systemImage: "cpu")
                        .font(workspace.uiFont(12.5, weight: .semibold))
                        .fixedSize()

                    Text("\(workspace.textSegment.count) inst")
                        .font(workspace.uiFont(11))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                        .fixedSize()

                    if workspace.executionState.inDelaySlot {
                        Label("Delay Slot", systemImage: "clock.arrow.circlepath")
                            .font(workspace.uiFont(11, weight: .semibold))
                            .foregroundStyle(.green)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.green.opacity(0.16), in: Capsule())
                            .fixedSize()
                    }

                    if workspace.isAssembledSourceStale {
                        Button {
                            Task { await workspace.assembleActiveDocument() }
                        } label: {
                            Label("Modified — Reassemble", systemImage: "exclamationmark.arrow.trianglehead.2.clockwise.rotate.90")
                                .font(workspace.uiFont(10.5, weight: .semibold))
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2.5)
                                .background(Color.orange.opacity(0.16), in: Capsule())
                                .overlay(
                                    Capsule().strokeBorder(Color.orange.opacity(0.35), lineWidth: 0.75)
                                )
                        }
                        .buttonStyle(.plain)
                        .disabled(workspace.executionState.running || workspace.isSimulatorCommandInFlight)
                        .help("Source file was modified after assembly. Click to reassemble (⌘B).")
                        .fixedSize()
                    }

                    Spacer(minLength: 10)

                    if workspace.settings.programArguments {
                        HStack(spacing: 5) {
                            Text("Args:")
                                .font(workspace.uiFont(11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                            TextField("Program arguments ($a0/$a1)", text: $workspace.programArgumentsText)
                                .textFieldStyle(.roundedBorder)
                                .controlSize(.small)
                                .frame(width: 175 * s)
                        }
                    }

                    Button {
                        workspace.scrollToTextAddress(workspace.executionState.pc)
                    } label: {
                        Label("Jump to PC", systemImage: "scope")
                            .font(workspace.uiFont(11))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Scroll to current Program Counter (\(MarsFormat.hex32(workspace.executionState.pc)))")

                    Button {
                        workspace.settings.labelWindowVisibility.toggle()
                        workspace.syncBackendSettings()
                    } label: {
                        Label("Labels", systemImage: workspace.settings.labelWindowVisibility ? "tag.fill" : "tag")
                            .font(workspace.uiFont(11))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(workspace.settings.labelWindowVisibility ? theme.accentColor : .secondary)
                    .help("Show or hide the Labels symbol table pane")

                    Button {
                        workspace.toggleAllBreakpointsEnabled()
                    } label: {
                        Label(
                            workspace.breakpointsEnabled ? "Bkpts On" : "Bkpts Muted",
                            systemImage: workspace.breakpointsEnabled ? "record.circle.fill" : "record.circle"
                        )
                        .font(workspace.uiFont(11))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(workspace.breakpointsEnabled ? .red : .secondary)
                    .disabled(workspace.executionState.running)
                    .help("Enable or mute all breakpoints without clearing")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .frame(minWidth: max(320, headerWidth))
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { headerWidth = $0 }
            .marsGlassBar(theme: theme, style: workspace.settings.glassStyle, topSpecular: false)

            Divider()

            GeometryReader { geo in
                let tableW = max(geo.size.width, minTableWidth)
                ScrollView(.horizontal, showsIndicators: true) {
                    VStack(spacing: 0) {
                        HStack(spacing: 8) {
                            Button {
                                workspace.toggleAllBreakpointsEnabled()
                            } label: {
                                Text("Bkpt").frame(width: 36 * s, alignment: .center)
                            }
                            .buttonStyle(.plain)
                            .disabled(workspace.executionState.running)
                            .help("Click to toggle all breakpoints")
                            Text("Address").frame(width: 96 * s, alignment: .leading)
                            Text("Code").frame(width: 94 * s, alignment: .leading)
                            Text("Basic").frame(minWidth: 195 * s, maxWidth: .infinity, alignment: .leading)
                            Text("Source").frame(minWidth: 205 * s, maxWidth: .infinity, alignment: .leading)
                        }
                        .font(workspace.uiFont(11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(theme.elevatedColor.opacity(0.75))

                        Divider()

                        ScrollViewReader { proxy in
                            ScrollView(.vertical) {
                                LazyVStack(spacing: 0) {
                                    ForEach(workspace.textSegment.indices, id: \.self) { idx in
                                        let row = workspace.textSegment[idx]
                                        TextSegmentRowView(
                                            workspace: workspace,
                                            row: row,
                                            index: idx,
                                            editingAddress: $editingAddress
                                        )
                                        .id(row.address)
                                    }
                                }
                            }
                            .scrollEdgeEffectStyle(.soft, for: .top)
                            .onAppear {
                                performScroll(proxy: proxy, animated: false)
                            }
                            .onChange(of: workspace.executionState.pc) { _, _ in
                                performScroll(proxy: proxy, animated: true)
                            }
                            .onChange(of: workspace.requestedTextScrollToken) { _, _ in
                                performScroll(proxy: proxy, animated: true)
                            }
                        }
                    }
                    .frame(width: tableW)
                }
            }
            .background(theme.canvasColor)
        }
    }

    private func performScroll(proxy: ScrollViewProxy, animated: Bool) {
        let target = workspace.requestedTextScrollAddress ?? workspace.executionState.pc
        if workspace.requestedTextScrollAddress != nil {
            workspace.requestedTextScrollAddress = nil
        }
        guard workspace.textSegment.contains(where: { $0.address == target }) else { return }
        if animated && !reduceMotion {
            withAnimation(.easeOut(duration: 0.16)) {
                proxy.scrollTo(target, anchor: .center)
            }
        } else {
            proxy.scrollTo(target, anchor: .center)
        }
    }
}

private struct TextSegmentRowView: View {
    @Bindable var workspace: MarsWorkspace
    let row: TextSegmentRow
    let index: Int
    @Binding var editingAddress: Int?
    @ViewState private var isRowHovered: Bool = false

    private var theme: MarsTheme { workspace.activeTheme }
    private var s: CGFloat { workspace.uiScale }

    private var isEditingThisRow: Binding<Bool> {
        Binding(
            get: { editingAddress == row.address },
            set: { isPresented in
                if !isPresented && editingAddress == row.address {
                    editingAddress = nil
                }
            }
        )
    }

    var body: some View {
        let isCurrentPC = (row.address == workspace.executionState.pc)
        let isDelaySlot = isCurrentPC && workspace.executionState.inDelaySlot
        let hasBp = workspace.breakpoints.contains(row.address)
        let pcBarColor: Color = isDelaySlot ? .green : theme.pcHighlightColor
        let canEditCode = workspace.settings.selfModifyingCode && !workspace.executionState.running

        HStack(spacing: 8) {
            // Combined Breakpoint + Current PC indicator
            Button {
                workspace.toggleBreakpoint(at: row.address)
            } label: {
                ZStack {
                    if hasBp && isCurrentPC {
                        Circle()
                            .fill(workspace.breakpointsEnabled ? Color.red : Color.secondary.opacity(0.65))
                            .frame(width: 16 * s, height: 16 * s)
                            .overlay(
                                Circle()
                                    .strokeBorder(pcBarColor, lineWidth: 1.25)
                            )
                        Image(systemName: "play.fill")
                            .font(.system(size: 7.5 * s, weight: .bold))
                            .foregroundStyle(.white)
                            .offset(x: 0.5)
                    } else if hasBp {
                        Circle()
                            .fill(workspace.breakpointsEnabled ? Color.red : Color.secondary.opacity(0.45))
                            .frame(width: 11 * s, height: 11 * s)
                    } else if isCurrentPC {
                        Image(systemName: "arrowtriangle.right.fill")
                            .font(.system(size: 9.5 * s))
                            .foregroundStyle(pcBarColor)
                            .shadow(color: pcBarColor.opacity(0.65), radius: 3)
                    } else if isRowHovered && !workspace.executionState.running {
                        Circle()
                            .fill(Color.red.opacity(0.22))
                            .frame(width: 10 * s, height: 10 * s)
                            .overlay(
                                Circle()
                                    .strokeBorder(Color.red.opacity(0.75), lineWidth: 1)
                            )
                    } else {
                        Circle()
                            .strokeBorder(Color.secondary.opacity(0.14), lineWidth: 0.85)
                            .frame(width: 8 * s, height: 8 * s)
                    }
                }
                .frame(width: 36 * s, height: 22 * s)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(workspace.executionState.running)
            .help(
                hasBp && isCurrentPC
                    ? "PC at Breakpoint (\(MarsFormat.hex32(row.address))) — Click to toggle breakpoint"
                    : "Toggle Breakpoint at \(MarsFormat.hex32(row.address))"
            )
            .accessibilityLabel(
                hasBp && isCurrentPC
                    ? "Current instruction with breakpoint at \(MarsFormat.hex32(row.address))"
                    : (hasBp ? "Remove breakpoint at \(MarsFormat.hex32(row.address))" : "Set breakpoint at \(MarsFormat.hex32(row.address))")
            )

            Text(MarsFormat.formatAddress(row.address, hex: workspace.settings.displayAddressesInHex))
                .foregroundStyle(isCurrentPC ? .primary : .secondary)
                .frame(width: 96 * s, alignment: .leading)

            Group {
                if canEditCode {
                    Button {
                        editingAddress = row.address
                    } label: {
                        Text(MarsFormat.hex32(row.code))
                            .underline(color: theme.accentColor.opacity(0.55))
                    }
                    .buttonStyle(.plain)
                    .help("Click to patch machine code (Self-modifying code enabled)")
                } else {
                    Text(MarsFormat.hex32(row.code))
                }
            }
            .foregroundStyle(.secondary)
            .frame(width: 94 * s, alignment: .leading)
            .popover(isPresented: isEditingThisRow, arrowEdge: .bottom) {
                TextCodeEditPopover(workspace: workspace, row: row) {
                    editingAddress = nil
                }
            }

            MarsBasicInstructionText(line: row.basic, theme: theme, isCurrentPC: isCurrentPC)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(minWidth: 195 * s, maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 6) {
                Group {
                    if row.sourceLine > 0 {
                        Button {
                            workspace.jumpToSource(file: row.sourceFile, line: row.sourceLine)
                        } label: {
                            Text("\(row.sourceLine)")
                                .font(workspace.monoFont(10.5))
                                .foregroundStyle(theme.mutedTextColor)
                                .underline(color: theme.mutedTextColor.opacity(0.35))
                                .frame(width: 32 * s, alignment: .trailing)
                        }
                        .buttonStyle(.plain)
                        .help("Reveal line \(row.sourceLine) in Editor")
                    } else {
                        Text("")
                            .frame(width: 32 * s, alignment: .trailing)
                    }
                }

                Text(row.source.trimmingCharacters(in: .whitespaces))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(minWidth: 205 * s, maxWidth: .infinity, alignment: .leading)
        }
        .font(workspace.monoFont(12, weight: isCurrentPC ? .semibold : .regular))
        .padding(.horizontal, 12)
        .padding(.vertical, 3 * s)
        .background(
            isDelaySlot
                ? Color.green.opacity(0.24)
                : (isCurrentPC
                    ? theme.pcHighlightColor.opacity(0.22)
                    : (isRowHovered
                        ? Color.white.opacity(0.055)
                        : (index % 2 == 1 ? Color.white.opacity(0.022) : Color.clear)))
        )
        .overlay(alignment: .leading) {
            if isCurrentPC {
                Capsule()
                    .fill(pcBarColor)
                    .frame(width: 3)
                    .padding(.vertical, 1)
            }
        }
        .onHover { hovering in
            isRowHovered = hovering
        }
        .contextMenu {
            Button("Reveal in Editor") {
                workspace.jumpToSource(file: row.sourceFile, line: row.sourceLine)
            }
            .disabled(row.sourceLine <= 0)

            Button(hasBp ? "Remove Breakpoint" : "Toggle Breakpoint") {
                workspace.toggleBreakpoint(at: row.address)
            }
            .disabled(workspace.executionState.running)

            Divider()

            Button("Copy Address") {
                copyToPasteboard(MarsFormat.formatAddress(row.address, hex: workspace.settings.displayAddressesInHex))
            }
            Button("Copy Machine Code") {
                copyToPasteboard(MarsFormat.hex32(row.code))
            }
            Button("Copy Basic Instruction") {
                copyToPasteboard(row.basic)
            }
            Button("Copy Source") {
                copyToPasteboard(row.source.trimmingCharacters(in: .whitespaces))
            }
            .disabled(row.source.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }
}

private struct TextCodeEditPopover: View {
    @Bindable var workspace: MarsWorkspace
    let row: TextSegmentRow
    let onDismiss: () -> Void

    @ViewState private var codeString: String = ""
    @ViewState private var rpcError: String? = nil
    @ViewState private var isSubmitting: Bool = false
    @FocusState private var isFieldFocused: Bool

    private var theme: MarsTheme { workspace.activeTheme }

    private var validationResult: Result<Int32, MarsValidationError> {
        MarsFormat.parseInt32Strict(codeString)
    }

    private var parsedValue: Int32? {
        if case .success(let val) = validationResult { return val }
        return nil
    }

    private var validationErrorText: String? {
        if let rpcError { return rpcError }
        if case .failure(let err) = validationResult {
            return err.localizedDescription
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Edit Instruction Word")
                .font(.headline)
            Text("Address: \(MarsFormat.hex32(row.address))")
                .font(workspace.monoFont(11.5))
                .foregroundStyle(.secondary)

            TextField("32-bit hex (0x…) or integer", text: $codeString)
                .textFieldStyle(.roundedBorder)
                .font(workspace.monoFont(12.5))
                .frame(width: 230)
                .focused($isFieldFocused)
                .onChange(of: codeString) { _, _ in
                    rpcError = nil
                }
                .onSubmit { commit() }

            if let errText = validationErrorText {
                Text(errText)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 230, alignment: .leading)
            }

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Spacer()
                    Button("Cancel") { onDismiss() }
                        .buttonStyle(.glass)
                        .keyboardShortcut(.cancelAction)
                    Button {
                        commit()
                    } label: {
                        Text(isSubmitting ? "Patching…" : "Patch")
                            .foregroundStyle(theme.accentButtonForegroundColor)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(parsedValue == nil || isSubmitting)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(14)
        .preferredColorScheme(.dark)
        .tint(theme.accentColor)
        .onAppear {
            codeString = MarsFormat.hex32(row.code)
            rpcError = nil
            isFieldFocused = true
        }
    }

    private func commit() {
        guard let value = parsedValue, !isSubmitting else { return }
        isSubmitting = true
        rpcError = nil
        Task {
            let err = await workspace.updateTextSegmentWordValidating(address: row.address, value: Int(value))
            isSubmitting = false
            if let err {
                rpcError = err
            } else {
                onDismiss()
            }
        }
    }
}

// MARK: - Labels Subpane

private enum LabelFilterScope: String, CaseIterable, Identifiable {
    case all = "All"
    case data = "Data"
    case text = "Text"
    var id: String { rawValue }
}

private struct LabelsPaneView: View {
    @Bindable var workspace: MarsWorkspace
    @ViewState private var scope: LabelFilterScope = .all
    @ViewState private var searchText: String = ""
    @ViewState private var sortByName: Bool = false
    @ViewState private var sortAscending: Bool = true
    @ViewState private var hoveredLabelId: String? = nil

    private var theme: MarsTheme { workspace.activeTheme }
    private var s: CGFloat { workspace.uiScale }

    private var filteredAndSortedLabels: [LabelSymbol] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = workspace.labels.filter { sym in
            let matchesScope: Bool
            switch scope {
            case .all: matchesScope = true
            case .data: matchesScope = sym.isData
            case .text: matchesScope = !sym.isData
            }
            guard matchesScope else { return false }
            if q.isEmpty { return true }
            return sym.name.localizedCaseInsensitiveContains(q)
                || MarsFormat.hex32(sym.address).localizedCaseInsensitiveContains(q)
        }
        return filtered.sorted { a, b in
            if sortByName {
                let cmp = a.name.localizedCaseInsensitiveCompare(b.name)
                return sortAscending ? (cmp == .orderedAscending) : (cmp == .orderedDescending)
            } else {
                let ua = UInt32(bitPattern: Int32(truncatingIfNeeded: a.address))
                let ub = UInt32(bitPattern: Int32(truncatingIfNeeded: b.address))
                return sortAscending ? (ua < ub) : (ua > ub)
            }
        }
    }

    var body: some View {
        let rows = filteredAndSortedLabels
        VStack(spacing: 0) {
            // 2-row compact header so controls never clip
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Label("Labels", systemImage: "tag")
                        .font(workspace.uiFont(12, weight: .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Picker("Scope", selection: $scope) {
                        ForEach(LabelFilterScope.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.small)
                    .fixedSize()
                }

                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .font(workspace.uiFont(10.5))
                        .foregroundStyle(.secondary)
                    TextField("Filter labels…", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(workspace.uiFont(11.5))
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear label filter")
                    }
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .marsGlassBar(theme: theme, style: workspace.settings.glassStyle, topSpecular: false)

            Divider()

            HStack {
                Button {
                    if sortByName { sortAscending.toggle() } else { sortByName = true; sortAscending = true }
                } label: {
                    HStack(spacing: 3) {
                        Text("Label")
                        if sortByName {
                            Image(systemName: sortAscending ? "chevron.up" : "chevron.down").font(.caption2)
                        }
                    }
                }
                .buttonStyle(.plain)
                Spacer()
                Button {
                    if !sortByName { sortAscending.toggle() } else { sortByName = false; sortAscending = true }
                } label: {
                    HStack(spacing: 3) {
                        Text("Address")
                        if !sortByName {
                            Image(systemName: sortAscending ? "chevron.up" : "chevron.down").font(.caption2)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            .font(workspace.uiFont(11, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(theme.elevatedColor.opacity(0.75))

            Divider()

            if rows.isEmpty {
                if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ContentUnavailableView.search(text: searchText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ContentUnavailableView(
                        "No Labels",
                        systemImage: "tag",
                        description: Text("No \(scope == .all ? "" : scope.rawValue.lowercased() + " ")symbols in this program.")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(rows.indices, id: \.self) { idx in
                            let sym = rows[idx]
                            let addrText = MarsFormat.formatAddress(sym.address, hex: workspace.settings.displayAddressesInHex)
                            let isHovered = (hoveredLabelId == sym.id)
                            Button {
                                workspace.jumpToLabel(sym)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: sym.isData ? "tablecells" : "chevron.left.forwardslash.chevron.right")
                                        .font(.system(size: 10 * s))
                                        .foregroundStyle(sym.isData ? theme.labelColor : theme.accentColor)
                                        .frame(width: 14 * s)
                                    Text(sym.name)
                                        .foregroundStyle(sym.isData ? theme.labelColor : .primary)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                    Spacer(minLength: 4)
                                    Text(addrText)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                .font(workspace.monoFont(11.5))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4 * s)
                                .background(
                                    isHovered
                                        ? Color.white.opacity(0.065)
                                        : (idx % 2 == 1 ? Color.white.opacity(0.025) : Color.clear)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .onHover { hovering in
                                hoveredLabelId = hovering ? sym.id : (hoveredLabelId == sym.id ? nil : hoveredLabelId)
                            }
                            .contextMenu {
                                Button("Jump to \(sym.isData ? "Data Segment" : "Text Segment")") {
                                    workspace.jumpToLabel(sym)
                                }
                                Divider()
                                Button("Copy Name") {
                                    copyToPasteboard(sym.name)
                                }
                                Button("Copy Address") {
                                    copyToPasteboard(addrText)
                                }
                            }
                        }
                    }
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
                .clipped()
            }
        }
        .background(theme.canvasColor)
    }
}

// MARK: - Data Segment Pane

private struct DataSegmentPaneView: View {
    @Bindable var workspace: MarsWorkspace
    @ViewState private var headerWidth: CGFloat = 420
    @ViewState private var customJumpAddress: String = ""
    @ViewState private var jumpValidationError: String? = nil
    @ViewState private var editingMemoryAddress: Int? = nil

    private var theme: MarsTheme { workspace.activeTheme }
    private var s: CGFloat { workspace.uiScale }

    var body: some View {
        let cellColW: CGFloat = workspace.dataSegmentAscii ? 98 : 86
        let minGridWidth = (100 + 8 * cellColW + 32) * s

        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Label("Data Segment", systemImage: "memorychip")
                        .font(workspace.uiFont(12.5, weight: .semibold))
                        .fixedSize()

                    HStack(spacing: 2) {
                        Button {
                            workspace.pageDataSegment(deltaRows: -8)
                        } label: {
                            Image(systemName: "chevron.left")
                        }
                        .help("Previous 256 bytes")
                        .accessibilityLabel("Previous 256 bytes")

                        Button {
                            workspace.selectDataSegmentPreset(workspace.dataSegmentPreset)
                        } label: {
                            Text("Base")
                                .font(workspace.uiFont(11, weight: .medium))
                        }
                        .help("Reset view to \(workspace.dataSegmentPreset.rawValue) base address")
                        .accessibilityLabel("Jump to segment base address")

                        Button {
                            workspace.pageDataSegment(deltaRows: 8)
                        } label: {
                            Image(systemName: "chevron.right")
                        }
                        .help("Next 256 bytes")
                        .accessibilityLabel("Next 256 bytes")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Picker("Segment", selection: Binding(
                        get: { workspace.dataSegmentPreset },
                        set: { workspace.selectDataSegmentPreset($0) }
                    )) {
                        ForEach(DataSegmentPreset.allCases) { preset in
                            Text(preset.label(
                                memoryMap: workspace.executionState.memoryMap,
                                gpr: workspace.executionState.gpr,
                                hex: workspace.settings.displayAddressesInHex
                            ))
                            .tag(preset)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 210 * s)

                    HStack(spacing: 5) {
                        TextField("Go to addr, $sp, label…", text: $customJumpAddress)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                            .font(workspace.monoFont(11.5))
                            .frame(width: 145 * s)
                            .onChange(of: customJumpAddress) { _, _ in
                                if jumpValidationError != nil {
                                    jumpValidationError = nil
                                }
                            }
                            .onSubmit {
                                submitJumpTarget()
                            }

                        if let jumpErr = jumpValidationError {
                            Text(jumpErr)
                                .font(workspace.uiFont(10.5, weight: .medium))
                                .foregroundStyle(.red)
                                .lineLimit(1)
                                .fixedSize()
                        }
                    }

                    Spacer(minLength: 10)

                    Toggle("Hex Addr", isOn: Binding(
                        get: { workspace.settings.displayAddressesInHex },
                        set: { workspace.settings.displayAddressesInHex = $0; workspace.syncBackendSettings() }
                    ))
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                    .fixedSize()

                    Toggle("Hex Val", isOn: Binding(
                        get: { workspace.settings.displayValuesInHex },
                        set: { workspace.settings.displayValuesInHex = $0; workspace.syncBackendSettings() }
                    ))
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                    .fixedSize()

                    Toggle("ASCII", isOn: $workspace.dataSegmentAscii)
                        .toggleStyle(.checkbox)
                        .controlSize(.small)
                        .fixedSize()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .frame(minWidth: max(320, headerWidth))
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { headerWidth = $0 }
            .marsGlassBar(theme: theme, style: workspace.settings.glassStyle, topSpecular: false)

            Divider()

            if workspace.dataSegmentWords.isEmpty {
                ContentUnavailableView(
                    "No Memory Words Loaded",
                    systemImage: "memorychip",
                    description: Text("Select a segment preset or assemble a program to inspect memory words.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                GeometryReader { geo in
                    let gridW = max(geo.size.width, minGridWidth)
                    ScrollView(.horizontal, showsIndicators: true) {
                        VStack(spacing: 0) {
                            HStack(spacing: 4) {
                                Text("Address")
                                    .frame(width: 96 * s, alignment: .leading)
                                ForEach(0..<8, id: \.self) { col in
                                    Text(workspace.settings.displayAddressesInHex ? String(format: "+%x", col * 4) : "+\(col * 4)")
                                        .frame(maxWidth: .infinity, alignment: .trailing)
                                }
                            }
                            .font(workspace.monoFont(11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(theme.elevatedColor.opacity(0.75))

                            Divider()

                            ScrollView(.vertical) {
                                LazyVStack(spacing: 0) {
                                    let words = workspace.dataSegmentWords
                                    let rowCount = (words.count + 7) / 8
                                    ForEach(0..<rowCount, id: \.self) { rowIdx in
                                        let startIdx = rowIdx * 8
                                        let endIdx = min(startIdx + 8, words.count)
                                        if startIdx < endIdx {
                                            let first = words[startIdx]
                                            HStack(spacing: 4) {
                                                Text(MarsFormat.formatAddress(first.address, hex: workspace.settings.displayAddressesInHex))
                                                    .foregroundStyle(.secondary)
                                                    .frame(width: 96 * s, alignment: .leading)

                                                ForEach(startIdx..<endIdx, id: \.self) { wordIdx in
                                                    MemoryCellView(
                                                        workspace: workspace,
                                                        word: words[wordIdx],
                                                        editingMemoryAddress: $editingMemoryAddress
                                                    )
                                                }

                                                if endIdx - startIdx < 8 {
                                                    ForEach(0..<(8 - (endIdx - startIdx)), id: \.self) { _ in
                                                        Color.clear
                                                            .frame(maxWidth: .infinity)
                                                    }
                                                }
                                            }
                                            .font(workspace.monoFont(11.5))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 2 * s)
                                            .background(rowIdx % 2 == 1 ? Color.white.opacity(0.025) : Color.clear)
                                        }
                                    }
                                }
                            }
                            .scrollEdgeEffectStyle(.soft, for: .top)
                        }
                        .frame(width: gridW)
                    }
                }
                .background(theme.canvasColor)
            }
        }
    }

    private func submitJumpTarget() {
        let trimmed = customJumpAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            jumpValidationError = nil
            return
        }
        if let addr = workspace.resolveJumpTarget(trimmed) {
            jumpValidationError = nil
            workspace.jumpToMemoryAddress(addr)
        } else {
            jumpValidationError = "Unknown target '\(trimmed)'"
        }
    }
}

private struct MemoryCellView: View {
    @Bindable var workspace: MarsWorkspace
    let word: MemoryWord
    @Binding var editingMemoryAddress: Int?
    @ViewState private var isHovered: Bool = false

    private var theme: MarsTheme { workspace.activeTheme }
    private var s: CGFloat { workspace.uiScale }

    private var isEditingThisCell: Binding<Bool> {
        Binding(
            get: { editingMemoryAddress == word.address },
            set: { isPresented in
                if !isPresented && editingMemoryAddress == word.address {
                    editingMemoryAddress = nil
                }
            }
        )
    }

    var body: some View {
        let isChanged = workspace.settings.dataSegmentHighlighting && workspace.changedDataAddresses.contains(word.address)
        let isSelected = workspace.selectedDataAddress == word.address
        let canEdit = workspace.executionState.assembled && !workspace.executionState.running

        let hexStr = MarsFormat.hex32(word.value)
        let signedVal = Int32(truncatingIfNeeded: word.value)
        let unsignedVal = UInt32(bitPattern: signedVal)
        let asciiStr = MarsFormat.wordToAscii(word.value)

        Button {
            guard canEdit else { return }
            editingMemoryAddress = word.address
        } label: {
            Text(
                workspace.dataSegmentAscii
                    ? asciiStr
                    : MarsFormat.formatValue(word.value, hex: workspace.settings.displayValuesInHex)
            )
            .foregroundStyle(word.value == 0 && !isChanged && !isSelected ? theme.mutedTextColor.opacity(0.65) : .primary)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.horizontal, 4)
            .padding(.vertical, 2 * s)
            .background(
                Group {
                    if isChanged {
                        RoundedRectangle(cornerRadius: 4.5, style: .continuous).fill(theme.dataChangeColor.opacity(0.28))
                    } else if isHovered {
                        RoundedRectangle(cornerRadius: 4.5, style: .continuous).fill(Color.white.opacity(0.08))
                    }
                }
            )
            .overlay(
                Group {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            .strokeBorder(theme.accentColor, lineWidth: 1.5)
                    } else if isHovered && canEdit {
                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75)
                    }
                }
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .help("\(MarsFormat.hex32(word.address)) • Hex: \(hexStr) • Dec: \(signedVal) • ASCII: \(asciiStr)\(canEdit ? " (Click to edit)" : "")")
        .popover(isPresented: isEditingThisCell, arrowEdge: .bottom) {
            MemoryWordEditPopover(workspace: workspace, word: word) {
                editingMemoryAddress = nil
            }
        }
        .contextMenu {
            Button("Copy Address") {
                copyToPasteboard(MarsFormat.formatAddress(word.address, hex: workspace.settings.displayAddressesInHex))
            }
            Divider()
            Button("Copy Hex (\(hexStr))") {
                copyToPasteboard(hexStr)
            }
            Button("Copy Signed Dec (\(signedVal))") {
                copyToPasteboard(String(signedVal))
            }
            Button("Copy Unsigned Dec (\(unsignedVal))") {
                copyToPasteboard(String(unsignedVal))
            }
            Button("Copy ASCII (\(asciiStr))") {
                copyToPasteboard(asciiStr)
            }
        }
    }
}

private enum MemoryEditInputMode: String, CaseIterable, Identifiable {
    case numeric = "Number"
    case ascii = "ASCII (4 chars)"
    var id: String { rawValue }
}

private struct MemoryWordEditPopover: View {
    @Bindable var workspace: MarsWorkspace
    let word: MemoryWord
    let onDismiss: () -> Void

    @ViewState private var editMode: MemoryEditInputMode = .numeric
    @ViewState private var valueString: String = ""
    @ViewState private var asciiString: String = ""
    @ViewState private var rpcError: String? = nil
    @ViewState private var isSubmitting: Bool = false
    @FocusState private var isFieldFocused: Bool

    private var theme: MarsTheme { workspace.activeTheme }

    private var parsedInt32: Result<Int32, MarsValidationError> {
        switch editMode {
        case .numeric:
            return MarsFormat.parseInt32Strict(valueString)
        case .ascii:
            let scalars = Array(asciiString.unicodeScalars)
            guard scalars.count <= 4 else {
                return .failure(.outOfRange("ASCII mode accepts at most 4 characters (1 word)."))
            }
            for sc in scalars {
                guard sc.value <= 0xFF else {
                    return .failure(.invalidFormat("Only 8-bit ASCII characters are supported."))
                }
            }
            var packed: UInt32 = 0
            for (idx, sc) in scalars.enumerated() {
                packed |= (sc.value & 0xFF) << UInt32(idx * 8)
            }
            return .success(Int32(bitPattern: packed))
        }
    }

    private var validInt32: Int32? {
        if case .success(let val) = parsedInt32 { return val }
        return nil
    }

    private var previewValue: Int32 {
        validInt32 ?? Int32(truncatingIfNeeded: word.value)
    }

    private var errorText: String? {
        if let rpcError { return rpcError }
        if case .failure(let err) = parsedInt32 {
            return err.localizedDescription
        }
        return nil
    }

    var body: some View {
        let previewSigned = previewValue
        let previewUnsigned = UInt32(bitPattern: previewSigned)
        let previewInt = Int(previewSigned)

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Edit Memory Word")
                    .font(.headline)
                Spacer()
                Text(MarsFormat.hex32(word.address))
                    .font(workspace.monoFont(11.5, weight: .semibold))
                    .foregroundStyle(theme.accentColor)
            }

            Picker("Input Mode", selection: $editMode) {
                ForEach(MemoryEditInputMode.allCases) { m in
                    Text(m.rawValue).tag(m)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)

            if editMode == .numeric {
                TextField("Hex (0x…), Dec, Binary (0b…), or 'a'", text: $valueString)
                    .textFieldStyle(.roundedBorder)
                    .font(workspace.monoFont(12.5))
                    .focused($isFieldFocused)
                    .onChange(of: valueString) { _, _ in
                        rpcError = nil
                    }
                    .onSubmit { commit() }
            } else {
                TextField("Up to 4 ASCII chars (little-endian)", text: $asciiString)
                    .textFieldStyle(.roundedBorder)
                    .font(workspace.monoFont(12.5))
                    .focused($isFieldFocused)
                    .onChange(of: asciiString) { _, _ in
                        rpcError = nil
                    }
                    .onSubmit { commit() }
            }

            // Live Multi-Format Preview
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Hex:")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(MarsFormat.hex32(previewInt))
                }
                HStack {
                    Text("Signed:")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(previewSigned)")
                }
                HStack {
                    Text("Unsigned:")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(previewUnsigned)")
                }
                HStack {
                    Text("ASCII:")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(MarsFormat.wordToAscii(previewInt))
                }
            }
            .font(workspace.monoFont(11))
            .padding(8)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

            if let errorText {
                Text(errorText)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Spacer()
                    Button("Cancel") { onDismiss() }
                        .buttonStyle(.glass)
                        .keyboardShortcut(.cancelAction)
                    Button {
                        commit()
                    } label: {
                        Text(isSubmitting ? "Updating…" : "Update")
                            .foregroundStyle(theme.accentButtonForegroundColor)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(validInt32 == nil || isSubmitting)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(14)
        .frame(width: 274)
        .preferredColorScheme(.dark)
        .tint(theme.accentColor)
        .onAppear {
            valueString = MarsFormat.formatValue(word.value, hex: workspace.settings.displayValuesInHex)
            asciiString = decodePrintableAsciiBytes(word.value)
            editMode = workspace.dataSegmentAscii ? .ascii : .numeric
            rpcError = nil
            isFieldFocused = true
        }
    }

    private func decodePrintableAsciiBytes(_ value: Int) -> String {
        let u = UInt32(bitPattern: Int32(truncatingIfNeeded: value))
        var out = ""
        for shift in stride(from: 0, through: 24, by: 8) {
            let b = Int((u >> shift) & 0xFF)
            if b == 0 { break }
            if b >= 32 && b <= 126, let scalar = UnicodeScalar(b) {
                out.append(Character(scalar))
            }
        }
        return out
    }

    private func commit() {
        guard let val = validInt32, !isSubmitting else { return }
        isSubmitting = true
        rpcError = nil
        Task {
            let err = await workspace.updateMemoryWordValidating(address: word.address, value: Int(val))
            isSubmitting = false
            if let err {
                rpcError = err
            } else {
                onDismiss()
            }
        }
    }
}

// MARK: - Pasteboard Helper

@MainActor
private func copyToPasteboard(_ text: String) {
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.setString(text, forType: .string)
}
