import SwiftUI

public struct ExecuteWorkspaceView: View {
    @Bindable var workspace: MarsWorkspace
    @ViewState private var editingTextRow: TextSegmentRow? = nil
    @ViewState private var editingTextCodeString: String = ""
    @ViewState private var editingMemoryWord: MemoryWord? = nil
    @ViewState private var editingMemoryValueString: String = ""
    @ViewState private var showDataLabels: Bool = true
    @ViewState private var showTextLabels: Bool = true
    @ViewState private var labelSortByName: Bool = false
    @ViewState private var labelSortAscending: Bool = true
    @ViewState private var customJumpAddress: String = ""

    private var theme: MarsTheme { workspace.activeTheme }
    private var s: CGFloat { workspace.uiScale }

    private var sortedLabels: [LabelSymbol] {
        let filtered = workspace.labels.filter { ($0.isData && showDataLabels) || (!$0.isData && showTextLabels) }
        return filtered.sorted { a, b in
            if labelSortByName {
                let cmp = a.name.localizedCaseInsensitiveCompare(b.name)
                return labelSortAscending ? (cmp == .orderedAscending) : (cmp == .orderedDescending)
            } else {
                let ua = UInt32(bitPattern: Int32(truncatingIfNeeded: a.address))
                let ub = UInt32(bitPattern: Int32(truncatingIfNeeded: b.address))
                return labelSortAscending ? (ua < ub) : (ua > ub)
            }
        }
    }

    public var body: some View {
        if !workspace.executionState.assembled {
            notAssembledEmptyState
        } else {
            VSplitView {
                HSplitView {
                    textSegmentSection
                        .frame(minWidth: 380, maxWidth: .infinity, minHeight: 160, maxHeight: .infinity)

                    if workspace.settings.labelWindowVisibility {
                        labelsSubpane
                            .frame(minWidth: 165 * s, idealWidth: 195 * s, maxWidth: 245 * s, minHeight: 160, maxHeight: .infinity)
                    }
                }
                .frame(minHeight: 180)

                dataSegmentSection
                    .frame(minHeight: 180)
            }
            .background(theme.canvasColor)
            .popover(item: $editingMemoryWord) { word in
                editMemoryWordPopover(word: word)
            }
            .popover(item: $editingTextRow) { row in
                editTextCodePopover(row: row)
            }
        }
    }

    private var notAssembledEmptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "hammer.circle")
                .font(.system(size: 42 * s, weight: .light))
                .foregroundStyle(theme.accentColor.opacity(0.85))
            Text("Program Not Assembled")
                .font(workspace.uiFont(18, weight: .semibold))
            Text("Assemble your MIPS program (F3 or ⌘B) to inspect the Text Segment, Data Segment, Registers, and step through instructions.")
                .font(workspace.uiFont(13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420 * s)
            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 10) {
                    Button {
                        Task { await workspace.assembleActiveDocument() }
                    } label: {
                        Label("Assemble Now", systemImage: "hammer.fill")
                    }
                    .buttonStyle(.glassProminent)

                    Button("Back to Editor") {
                        workspace.mode = .edit
                    }
                    .buttonStyle(.glass)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.canvasColor)
    }

    // MARK: - Text Segment

    private var textSegmentSection: some View {
        let minTableWidth = (36 + 96 + 94 + 200 + 210 + 60) * s
        return VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    Label("Text Segment", systemImage: "cpu")
                        .font(workspace.uiFont(12.5, weight: .semibold))
                    Text("\(workspace.textSegment.count) inst")
                        .font(workspace.uiFont(11))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.08), in: Capsule())

                    if workspace.executionState.inDelaySlot {
                        Label("Delay Slot", systemImage: "clock.arrow.circlepath")
                            .font(workspace.uiFont(11, weight: .semibold))
                            .foregroundStyle(.green)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.green.opacity(0.16), in: Capsule())
                    }

                    Spacer(minLength: 12)

                    if workspace.settings.programArguments {
                        HStack(spacing: 6) {
                            Text("Args:")
                                .font(workspace.uiFont(11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                            TextField("Program arguments ($a0/$a1)", text: $workspace.programArgumentsText)
                                .textFieldStyle(.roundedBorder)
                                .controlSize(.small)
                                .frame(width: 190 * s)
                        }
                    }

                    Button {
                        workspace.toggleAllBreakpointsEnabled()
                    } label: {
                        Label(workspace.breakpointsEnabled ? "Bkpts On" : "Bkpts Muted", systemImage: workspace.breakpointsEnabled ? "record.circle.fill" : "record.circle")
                            .font(workspace.uiFont(11))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(workspace.breakpointsEnabled ? .red : .secondary)
                    .help("Enable or disable all breakpoints without clearing")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .frame(minWidth: 420)
            }
            .background(theme.surfaceColor)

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
                                    ForEach(Array(workspace.textSegment.enumerated()), id: \.element.address) { idx, row in
                                        textRowView(row: row, index: idx)
                                            .id(row.address)
                                    }
                                }
                            }
                                .onChange(of: workspace.executionState.pc) { _, newPC in
                                    withAnimation(.easeOut(duration: 0.16)) {
                                        proxy.scrollTo(newPC, anchor: .center)
                                    }
                                }
                                .onChange(of: workspace.requestedTextScrollToken) { _, _ in
                                    if let addr = workspace.requestedTextScrollAddress {
                                        withAnimation(.easeOut(duration: 0.16)) {
                                            proxy.scrollTo(addr, anchor: .center)
                                        }
                                    }
                                }
                        }
                    }
                    .frame(width: tableW)
                }
            }
        }
    }

    @ViewBuilder
    private func textRowView(row: TextSegmentRow, index: Int) -> some View {
        let isCurrentPC = (row.address == workspace.executionState.pc)
        let isDelaySlot = isCurrentPC && workspace.executionState.inDelaySlot
        let hasBp = workspace.breakpoints.contains(row.address)

        HStack(spacing: 8) {
            Button {
                workspace.toggleBreakpoint(at: row.address)
            } label: {
                ZStack {
                    if hasBp {
                        Circle()
                            .fill(workspace.breakpointsEnabled ? Color.red : Color.secondary.opacity(0.45))
                            .frame(width: 11 * s, height: 11 * s)
                    } else if isCurrentPC {
                        Image(systemName: "arrowtriangle.right.fill")
                            .font(.system(size: 9 * s))
                            .foregroundStyle(isDelaySlot ? .green : theme.pcHighlightColor)
                    } else {
                        Circle()
                            .strokeBorder(Color.secondary.opacity(0.28), lineWidth: 1)
                            .frame(width: 10 * s, height: 10 * s)
                    }
                }
                .frame(width: 36 * s, height: 22 * s)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Toggle Breakpoint at \(MarsFormat.hex32(row.address))")

            Text(MarsFormat.formatAddress(row.address, hex: workspace.settings.displayAddressesInHex))
                .foregroundStyle(isCurrentPC ? .primary : .secondary)
                .frame(width: 96 * s, alignment: .leading)

            Group {
                if workspace.settings.selfModifyingCode {
                    Button {
                        editingTextRow = row
                        editingTextCodeString = MarsFormat.hex32(row.code)
                    } label: {
                        Text(MarsFormat.hex32(row.code))
                            .underline(color: theme.accentColor.opacity(0.5))
                    }
                    .buttonStyle(.plain)
                    .help("Click to edit machine code (Self-modifying code enabled)")
                } else {
                    Text(MarsFormat.hex32(row.code))
                }
            }
            .foregroundStyle(.secondary)
            .frame(width: 94 * s, alignment: .leading)

            Text(row.basic)
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(minWidth: 195 * s, maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 6) {
                if row.sourceLine > 0 {
                    Text("\(row.sourceLine)")
                        .font(workspace.monoFont(10.5))
                        .foregroundStyle(.tertiary)
                        .frame(width: 32 * s, alignment: .trailing)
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
                    : (index % 2 == 1 ? Color.white.opacity(0.025) : Color.clear))
        )
    }

    // MARK: - Labels Subpane

    private var labelsSubpane: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Label("Labels", systemImage: "tag")
                    .font(workspace.uiFont(12.5, weight: .semibold))
                Spacer()
                Toggle("Data", isOn: $showDataLabels)
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                Toggle("Text", isOn: $showTextLabels)
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(theme.surfaceColor)

            Divider()

            HStack {
                Button {
                    if labelSortByName { labelSortAscending.toggle() } else { labelSortByName = true; labelSortAscending = true }
                } label: {
                    HStack(spacing: 3) {
                        Text("Label")
                        if labelSortByName { Image(systemName: labelSortAscending ? "chevron.up" : "chevron.down").font(.caption2) }
                    }
                }
                .buttonStyle(.plain)
                Spacer()
                Button {
                    if !labelSortByName { labelSortAscending.toggle() } else { labelSortByName = false; labelSortAscending = true }
                } label: {
                    HStack(spacing: 3) {
                        Text("Address")
                        if !labelSortByName { Image(systemName: labelSortAscending ? "chevron.up" : "chevron.down").font(.caption2) }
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

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(sortedLabels.enumerated()), id: \.element.id) { idx, sym in
                        Button {
                            workspace.jumpToLabel(sym)
                        } label: {
                            HStack {
                                Text(sym.name)
                                    .foregroundStyle(sym.isData ? Color(hex: theme.labelHex) : .primary)
                                    .lineLimit(1)
                                Spacer()
                                Text(MarsFormat.formatAddress(sym.address, hex: workspace.settings.displayAddressesInHex))
                                    .foregroundStyle(.secondary)
                            }
                            .font(workspace.monoFont(11.5))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4 * s)
                            .background(idx % 2 == 1 ? Color.white.opacity(0.025) : Color.clear)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .clipped()
        }
        .background(theme.canvasColor)
    }

    // MARK: - Data Segment Inspector

    private var dataSegmentSection: some View {
        let cellColW: CGFloat = workspace.dataSegmentAscii ? 98 : 86
        let minGridWidth = (100 + 8 * cellColW + 32) * s
        return VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    Label("Data Segment", systemImage: "memorychip")
                        .font(workspace.uiFont(12.5, weight: .semibold))

                    HStack(spacing: 2) {
                        Button { workspace.pageDataSegment(deltaRows: -8) } label: { Image(systemName: "chevron.left") }
                            .help("Previous 256 bytes")
                        Button { workspace.pageDataSegment(deltaRows: 8) } label: { Image(systemName: "chevron.right") }
                            .help("Next 256 bytes")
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
                    .frame(width: 215 * s)

                    TextField("Go to 0x…", text: $customJumpAddress)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .font(workspace.monoFont(11.5))
                        .frame(width: 106 * s)
                        .onSubmit {
                            if let addr = MarsFormat.parseIntLiteral(customJumpAddress) {
                                workspace.jumpToMemoryAddress(addr)
                            }
                        }

                    Spacer(minLength: 10)

                    Toggle("Hex Addr", isOn: Binding(
                        get: { workspace.settings.displayAddressesInHex },
                        set: { workspace.settings.displayAddressesInHex = $0; workspace.syncBackendSettings() }
                    ))
                    .toggleStyle(.checkbox)
                    .controlSize(.small)

                    Toggle("Hex Val", isOn: Binding(
                        get: { workspace.settings.displayValuesInHex },
                        set: { workspace.settings.displayValuesInHex = $0; workspace.syncBackendSettings() }
                    ))
                    .toggleStyle(.checkbox)
                    .controlSize(.small)

                    Toggle("ASCII", isOn: $workspace.dataSegmentAscii)
                        .toggleStyle(.checkbox)
                        .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
            }
            .background(theme.surfaceColor)

            Divider()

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
                                let rowCount = workspace.dataSegmentWords.count / 8
                                ForEach(0..<rowCount, id: \.self) { rowIdx in
                                    let startIdx = rowIdx * 8
                                    let rowWords = Array(workspace.dataSegmentWords[startIdx..<min(startIdx + 8, workspace.dataSegmentWords.count)])
                                    if let first = rowWords.first {
                                        HStack(spacing: 4) {
                                            Text(MarsFormat.formatAddress(first.address, hex: workspace.settings.displayAddressesInHex))
                                                .foregroundStyle(.secondary)
                                                .frame(width: 96 * s, alignment: .leading)

                                            ForEach(rowWords) { word in
                                                let isHighlighted = (workspace.settings.dataSegmentHighlighting && workspace.highlightedDataAddress == word.address)
                                                Button {
                                                    editingMemoryWord = word
                                                    editingMemoryValueString = MarsFormat.formatValue(word.value, hex: workspace.settings.displayValuesInHex)
                                                } label: {
                                                    Text(
                                                        workspace.dataSegmentAscii
                                                            ? MarsFormat.wordToAscii(word.value)
                                                            : MarsFormat.formatValue(word.value, hex: workspace.settings.displayValuesInHex)
                                                    )
                                                    .foregroundStyle(word.value == 0 && !isHighlighted ? .tertiary : .primary)
                                                    .lineLimit(1)
                                                    .frame(maxWidth: .infinity, alignment: .trailing)
                                                    .padding(.horizontal, 4)
                                                    .padding(.vertical, 2 * s)
                                                    .background(
                                                        isHighlighted
                                                            ? RoundedRectangle(cornerRadius: 4, style: .continuous).fill(theme.dataChangeColor.opacity(0.28))
                                                            : nil
                                                    )
                                                }
                                                .buttonStyle(.plain)
                                                .help("Click to edit memory at \(MarsFormat.hex32(word.address))")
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
                    }
                    .frame(width: gridW)
                }
            }
        }
    }

    // MARK: - Inline Edit Popovers

    private func editMemoryWordPopover(word: MemoryWord) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Edit Memory Word")
                .font(.headline)
            Text("Address: \(MarsFormat.hex32(word.address))")
                .font(workspace.monoFont(12))
                .foregroundStyle(.secondary)
            TextField("Hex (0x…) or Decimal", text: $editingMemoryValueString)
                .textFieldStyle(.roundedBorder)
                .font(workspace.monoFont(12.5))
                .frame(width: 210)
                .onSubmit { commitMemoryWordEdit(word) }
            HStack {
                Spacer()
                Button("Cancel") { editingMemoryWord = nil }
                Button("Update") { commitMemoryWordEdit(word) }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .preferredColorScheme(.dark)
    }

    private func commitMemoryWordEdit(_ word: MemoryWord) {
        guard let parsed = MarsFormat.parseIntLiteral(editingMemoryValueString) else { return }
        editingMemoryWord = nil
        Task { await workspace.writeMemoryWord(address: word.address, value: parsed) }
    }

    private func editTextCodePopover(row: TextSegmentRow) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Edit Instruction Word")
                .font(.headline)
            Text("Address: \(MarsFormat.hex32(row.address))")
                .font(workspace.monoFont(12))
                .foregroundStyle(.secondary)
            TextField("32-bit hex word", text: $editingTextCodeString)
                .textFieldStyle(.roundedBorder)
                .font(workspace.monoFont(12.5))
                .frame(width: 210)
                .onSubmit { commitTextWordEdit(row) }
            HStack {
                Spacer()
                Button("Cancel") { editingTextRow = nil }
                Button("Patch") { commitTextWordEdit(row) }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .preferredColorScheme(.dark)
    }

    private func commitTextWordEdit(_ row: TextSegmentRow) {
        guard let parsed = MarsFormat.parseIntLiteral(editingTextCodeString) else { return }
        editingTextRow = nil
        Task { await workspace.writeMemoryWord(address: row.address, value: parsed) }
    }
}
