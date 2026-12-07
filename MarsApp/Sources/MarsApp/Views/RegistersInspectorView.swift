import SwiftUI
import AppKit

// MARK: - CP1 Display Mode & GPR Quick Filter

private enum CP1DisplayMode: String, CaseIterable, Identifiable {
    case both = "Both"
    case floatOnly = "Float"
    case doubleOnly = "Double"
    var id: String { rawValue }
}

private enum GPRFilterMode: String, CaseIterable, Identifiable {
    case all = "All"
    case changed = "Changed"
    case nonZero = "Non-Zero"
    var id: String { rawValue }
}

// MARK: - Registers Inspector View

public struct RegistersInspectorView: View {
    @Bindable var workspace: MarsWorkspace
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ViewState private var filterText: String = ""
    @ViewState private var gprFilterMode: GPRFilterMode = .all
    @ViewState private var cp1DisplayMode: CP1DisplayMode = .both
    @ViewState private var editingKey: String? = nil

    private var theme: MarsTheme { workspace.activeTheme }
    private var glassStyle: MarsGlassStyle { workspace.settings.glassStyle }
    private var s: CGFloat { workspace.uiScale }

    private static let abiDividerBeforeNumbers: Set<Int> = [2, 4, 8, 16, 24, 26, 28, 32]

    private var mutedLabelColor: Color {
        contrast == .increased ? Color.primary.opacity(0.84) : theme.mutedTextColor
    }

    private var canEditRegisters: Bool {
        workspace.executionState.assembled && !workspace.executionState.running
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Bank Segmented Picker + Filter + Instant Hex/Dec Toggle
            VStack(spacing: 8) {
                Picker("Register Bank", selection: $workspace.activeRegisterBank) {
                    ForEach(RegisterBankTab.allCases) { bank in
                        Text(bank.rawValue).tag(bank)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                HStack(spacing: 6) {
                    HStack(spacing: 5) {
                        Image(systemName: "magnifyingglass")
                            .font(workspace.uiFont(11))
                            .foregroundStyle(.secondary)
                        TextField("Filter name, #, or ABI role…", text: $filterText)
                            .textFieldStyle(.plain)
                            .font(workspace.uiFont(12))
                        if !filterText.isEmpty {
                            Button { filterText = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Clear register filter")
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.09), lineWidth: 0.75)
                    )

                    Button {
                        workspace.settings.displayValuesInHex.toggle()
                        workspace.syncBackendSettings()
                    } label: {
                        Text(workspace.settings.displayValuesInHex ? "HEX" : "DEC")
                            .font(workspace.monoFont(10.5, weight: .bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4.5)
                            .background(theme.accentColor.opacity(0.20), in: Capsule())
                            .overlay(Capsule().strokeBorder(theme.accentColor.opacity(0.42), lineWidth: 0.75))
                            .foregroundStyle(theme.accentColor)
                    }
                    .buttonStyle(.plain)
                    .help("Toggle Hexadecimal / Decimal display for registers & memory values")
                    .accessibilityLabel("Number display format: \(workspace.settings.displayValuesInHex ? "Hexadecimal" : "Decimal")")
                }

                if workspace.activeRegisterBank == .registers && workspace.executionState.assembled {
                    let changedCount = workspace.executionState.changedGpr.count
                    HStack(spacing: 4) {
                        ForEach(GPRFilterMode.allCases) { mode in
                            let isSelected = (gprFilterMode == mode)
                            Button {
                                gprFilterMode = mode
                            } label: {
                                HStack(spacing: 4) {
                                    Text(mode.rawValue)
                                    if mode == .changed && changedCount > 0 {
                                        Text("\(changedCount)")
                                            .font(workspace.monoFont(9, weight: .bold))
                                            .foregroundStyle(isSelected ? theme.regChangeColor : .secondary)
                                            .padding(.horizontal, 4)
                                            .padding(.vertical, 0.5)
                                            .background(theme.regChangeColor.opacity(0.20), in: Capsule())
                                    }
                                }
                                .font(workspace.uiFont(10.5, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? (mode == .changed ? theme.regChangeColor : theme.accentColor) : .secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 3)
                                .background(
                                    Capsule()
                                        .fill(
                                            isSelected
                                                ? (mode == .changed ? theme.regChangeColor : theme.accentColor).opacity(0.18)
                                                : Color.primary.opacity(0.045)
                                        )
                                )
                                .overlay(
                                    Capsule()
                                        .strokeBorder(
                                            isSelected
                                                ? (mode == .changed ? theme.regChangeColor : theme.accentColor).opacity(0.42)
                                                : Color.white.opacity(0.06),
                                            lineWidth: 0.7
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if workspace.activeRegisterBank == .cp1 {
                    Picker("CP1 Format", selection: $cp1DisplayMode) {
                        ForEach(CP1DisplayMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.small)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(reduceTransparency ? theme.surfaceColor : theme.surfaceColor.opacity(glassStyle.inspectorTintOpacity * 1.4))

            Divider()

            switch workspace.activeRegisterBank {
            case .registers:
                gprTableView
            case .cp1:
                cp1TableView
            case .cp0:
                cp0TableView
            }
        }
        // Keep background whisper-thin so macOS 26's native .inspector Liquid Glass breathes cleanly
        .background(reduceTransparency ? theme.canvasColor : theme.canvasColor.opacity(glassStyle.inspectorTintOpacity))
        .onChange(of: workspace.activeRegisterBank) { _, _ in
            editingKey = nil
        }
    }

    // MARK: - General Purpose Registers

    private var filteredGPRs: [RegisterItem] {
        let modeFiltered: [RegisterItem]
        if workspace.executionState.assembled {
            switch gprFilterMode {
            case .all:
                modeFiltered = workspace.executionState.gpr
            case .changed:
                modeFiltered = workspace.executionState.gpr.filter { workspace.executionState.changedGpr.contains($0.number) }
            case .nonZero:
                modeFiltered = workspace.executionState.gpr.filter { $0.value != 0 || workspace.executionState.changedGpr.contains($0.number) }
            }
        } else {
            modeFiltered = workspace.executionState.gpr
        }

        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return modeFiltered }
        return modeFiltered.filter { reg in
            if reg.name.localizedCaseInsensitiveContains(q) || "\(reg.number)".contains(q) {
                return true
            }
            if let role = MipsRegisterInfo.abiRole(for: reg.name) {
                return role.short.localizedCaseInsensitiveContains(q)
                    || role.detail.localizedCaseInsensitiveContains(q)
            }
            return false
        }
    }

    private var gprTableView: some View {
        let rows = filteredGPRs
        let showGroupDividers = gprFilterMode == .all && filterText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text("Name").frame(width: 48 * s, alignment: .leading)
                Text("ABI").frame(minWidth: 52 * s, alignment: .leading)
                Spacer(minLength: 4)
                Text("Value")
            }
            .font(workspace.uiFont(10.5, weight: .semibold))
            .foregroundStyle(mutedLabelColor)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(reduceTransparency ? theme.surfaceColor : Color.white.opacity(0.03))

            Divider()

            if rows.isEmpty && !filterText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                ContentUnavailableView.search(text: filterText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if rows.isEmpty && gprFilterMode != .all {
                ContentUnavailableView(
                    gprFilterMode == .changed ? "No Changed Registers" : "All Registers Zero",
                    systemImage: gprFilterMode == .changed ? "waveform.path.ecg" : "0.circle",
                    description: Text(
                        gprFilterMode == .changed
                            ? "Step or run an instruction to see modified registers here."
                            : "Every general-purpose register currently holds 0."
                    )
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(rows) { reg in
                            if showGroupDividers && Self.abiDividerBeforeNumbers.contains(reg.number) {
                                Rectangle()
                                    .fill(Color.white.opacity(0.07))
                                    .frame(height: 0.75)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 3)
                            }
                            GPRRowView(
                                workspace: workspace,
                                reg: reg,
                                canEdit: canEditRegisters && reg.number != 0,
                                mutedColor: mutedLabelColor,
                                editingKey: $editingKey
                            )
                        }
                    }
                    .padding(.vertical, 6)
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
                .scrollEdgeEffectStyle(.soft, for: .bottom)
                .clipped()
            }
        }
    }

    // MARK: - Coprocessor 1 (FPU + Condition Flags)

    private var filteredCP1: [CP1RegisterItem] {
        let base = cp1DisplayMode == .doubleOnly
            ? workspace.executionState.cp1.filter { $0.number % 2 == 0 }
            : workspace.executionState.cp1
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return base }
        return base.filter { reg in
            if reg.name.localizedCaseInsensitiveContains(q) || "\(reg.number)".contains(q) {
                return true
            }
            if cp1DisplayMode == .doubleOnly {
                let oddNum = reg.number + 1
                if "$f\(oddNum)".localizedCaseInsensitiveContains(q) || "\(oddNum)".contains(q) {
                    return true
                }
            }
            return false
        }
    }

    private var cp1TableView: some View {
        let rows = filteredCP1
        return VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text("Reg").frame(width: 34 * s, alignment: .leading)
                if cp1DisplayMode == .both {
                    Text("Float").frame(width: 78 * s, alignment: .trailing)
                    Text("Double").frame(maxWidth: .infinity, alignment: .trailing)
                } else if cp1DisplayMode == .floatOnly {
                    Text("Float (32-bit)").frame(maxWidth: .infinity, alignment: .trailing)
                } else {
                    Text("Double Pair (64-bit)").frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .font(workspace.uiFont(10.5, weight: .semibold))
            .foregroundStyle(mutedLabelColor)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(reduceTransparency ? theme.surfaceColor : Color.white.opacity(0.03))

            Divider()

            if rows.isEmpty && !filterText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                ContentUnavailableView.search(text: filterText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(rows) { reg in
                            if cp1DisplayMode != .doubleOnly || reg.number % 2 == 0 {
                                CP1RowView(
                                    workspace: workspace,
                                    reg: reg,
                                    displayMode: cp1DisplayMode,
                                    canEdit: canEditRegisters,
                                    mutedColor: mutedLabelColor,
                                    editingKey: $editingKey
                                )
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
                .scrollEdgeEffectStyle(.soft, for: .bottom)
                .clipped()
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Condition Flags")
                    .font(workspace.uiFont(11, weight: .semibold))
                    .foregroundStyle(mutedLabelColor)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                    ForEach(0..<workspace.executionState.cp1Flags.count, id: \.self) { idx in
                        let active = workspace.executionState.cp1Flags[idx]
                        Button {
                            Task {
                                await workspace.updateRegister(bank: "cp1_flag", id: idx, valueString: active ? "0" : "1")
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text("\(idx)")
                                    .font(workspace.monoFont(11, weight: .semibold))
                                Image(systemName: active ? "checkmark.circle.fill" : "circle")
                                    .font(.caption2)
                                    .foregroundStyle(active ? theme.accentColor : mutedLabelColor)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4 * s)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(active ? theme.accentColor.opacity(0.20) : Color.primary.opacity(0.07))
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(!canEditRegisters)
                        .help(canEditRegisters ? "Toggle CP1 Condition Flag \(idx)" : "Assemble and pause execution to toggle Condition Flag \(idx)")
                        .accessibilityLabel("Condition Flag \(idx)")
                        .accessibilityValue(active ? "True" : "False")
                    }
                }
            }
            .padding(10)
            .background(reduceTransparency ? theme.surfaceColor : theme.surfaceColor.opacity(glassStyle.inspectorTintOpacity * 1.4))
        }
    }

    // MARK: - Coprocessor 0

    private var filteredCP0: [RegisterItem] {
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return workspace.executionState.cp0 }
        return workspace.executionState.cp0.filter { reg in
            if reg.name.localizedCaseInsensitiveContains(q) || "\(reg.number)".contains(q) {
                return true
            }
            if let role = MipsRegisterInfo.abiRole(for: reg.name) {
                return role.short.localizedCaseInsensitiveContains(q)
                    || role.detail.localizedCaseInsensitiveContains(q)
            }
            return false
        }
    }

    private var decodedCP0ExceptionBanner: (code: Int, mnemonic: String, description: String, epc: Int?, vaddr: Int?)? {
        guard let causeReg = workspace.executionState.cp0.first(where: { $0.number == 13 }) else { return nil }
        let cause32 = Int32(truncatingIfNeeded: causeReg.value)
        guard let decoded = MipsRegisterInfo.decodeCP0Exception(cause: cause32), decoded.code != 0 else {
            return nil
        }
        let epc = workspace.executionState.cp0.first(where: { $0.number == 14 })?.value
        let vaddr = workspace.executionState.cp0.first(where: { $0.number == 8 })?.value
        return (decoded.code, decoded.mnemonic, decoded.description, epc, vaddr)
    }

    private var cp0TableView: some View {
        let rows = filteredCP0
        return VStack(spacing: 0) {
            if let exc = decodedCP0ExceptionBanner {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.octagon.fill")
                            .foregroundStyle(.red)
                            .font(workspace.uiFont(12))
                        Text("ExcCode \(exc.code) • \(exc.mnemonic)")
                            .font(workspace.monoFont(11.5, weight: .bold))
                            .foregroundStyle(.red)
                        Spacer()
                    }
                    Text(exc.description)
                        .font(workspace.uiFont(11))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 10) {
                        if let epc = exc.epc {
                            Button {
                                workspace.scrollToTextAddress(epc)
                            } label: {
                                Text("EPC: \(MarsFormat.hex32(epc))")
                                    .font(workspace.monoFont(10.5, weight: .semibold))
                                    .foregroundStyle(theme.accentColor)
                                    .underline(color: theme.accentColor.opacity(0.45))
                            }
                            .buttonStyle(.plain)
                            .help("Jump to faulting instruction at EPC \(MarsFormat.hex32(epc))")
                        }
                        if let vaddr = exc.vaddr, vaddr != 0 {
                            Text("BadVAddr: \(MarsFormat.hex32(vaddr))")
                                .font(workspace.monoFont(10.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.red.opacity(0.14))
                .overlay(alignment: .bottom) {
                    Divider()
                }
            }

            HStack {
                Text("Name").frame(width: 78 * s, alignment: .leading)
                Text("#").frame(width: 28 * s, alignment: .trailing)
                Spacer()
                Text("Value")
            }
            .font(workspace.uiFont(10.5, weight: .semibold))
            .foregroundStyle(mutedLabelColor)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(reduceTransparency ? theme.surfaceColor : Color.white.opacity(0.03))

            Divider()

            if rows.isEmpty && !filterText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                ContentUnavailableView.search(text: filterText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(rows) { reg in
                            CP0RowView(
                                workspace: workspace,
                                reg: reg,
                                canEdit: canEditRegisters,
                                mutedColor: mutedLabelColor,
                                editingKey: $editingKey
                            )
                        }
                    }
                    .padding(.vertical, 6)
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
                .scrollEdgeEffectStyle(.soft, for: .bottom)
                .clipped()
            }
        }
    }
}

// MARK: - GPR Row View (Anchored Popover + ABI Role + Context Menu)

private struct GPRRowView: View {
    @Bindable var workspace: MarsWorkspace
    let reg: RegisterItem
    let canEdit: Bool
    let mutedColor: Color
    @Binding var editingKey: String?
    @ViewState private var isHovered: Bool = false

    private var theme: MarsTheme { workspace.activeTheme }
    private var s: CGFloat { workspace.uiScale }
    private var rowKey: String { "gpr:\(reg.number)" }

    private var isEditing: Binding<Bool> {
        Binding(
            get: { editingKey == rowKey },
            set: { if !$0 && editingKey == rowKey { editingKey = nil } }
        )
    }

    var body: some View {
        let isChanged = workspace.settings.registersHighlighting && workspace.executionState.changedGpr.contains(reg.number)
        let role = MipsRegisterInfo.abiRole(for: reg.name)
        let displayValue = reg.number == 32
            ? MarsFormat.formatUnsigned(reg.value, hex: workspace.settings.displayValuesInHex)
            : MarsFormat.formatValue(reg.value, hex: workspace.settings.displayValuesInHex)

        let hexStr = MarsFormat.hex32(reg.value)
        let signedVal = Int32(truncatingIfNeeded: reg.value)
        let unsignedVal = UInt32(bitPattern: signedVal)

        let helpText: String = {
            let rolePart = role.map { "\($0.short) — \($0.detail)" } ?? reg.name
            if reg.number == 0 {
                return "\(rolePart) (read-only)"
            } else if !workspace.executionState.assembled {
                return "\(rolePart) (Assemble to edit)"
            } else if workspace.executionState.running {
                return "\(rolePart) (Pause to edit)"
            } else {
                return "\(rolePart) • Click to edit"
            }
        }()

        Button {
            guard canEdit else { return }
            editingKey = rowKey
        } label: {
            HStack(spacing: 4) {
                Text(reg.name)
                    .fontWeight(.semibold)
                    .foregroundStyle(reg.number == 32 ? theme.accentColor : .primary)
                    .frame(width: 48 * s, alignment: .leading)

                if let role {
                    Text(reg.number < 32 ? "#\(reg.number) \(role.short)" : role.short)
                        .font(workspace.uiFont(9.5))
                        .foregroundStyle(mutedColor)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: 4)

                Text(displayValue)
                    .foregroundStyle(reg.value == 0 && !isChanged ? mutedColor : .primary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(2)
            }
            .font(workspace.monoFont(11.5))
            .padding(.horizontal, 10)
            .padding(.vertical, 4 * s)
            .background(
                Group {
                    if isChanged {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(theme.regChangeColor.opacity(isHovered ? 0.30 : 0.22))
                    } else if isHovered {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.primary.opacity(0.07))
                    }
                }
            )
            .overlay(alignment: .leading) {
                if isChanged {
                    Capsule()
                        .fill(theme.regChangeColor)
                        .frame(width: 2.5)
                        .padding(.vertical, 3)
                }
            }
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .help(helpText)
        .popover(isPresented: isEditing, arrowEdge: .leading) {
            RegisterEditPopoverView(
                workspace: workspace,
                bank: "gpr",
                regId: reg.number,
                title: reg.name,
                subtitle: role?.detail ?? "Enter hexadecimal (0x…), binary (0b…), or 32-bit integer",
                initialValue: displayValue
            ) {
                editingKey = nil
            }
        }
        .contextMenu {
            Button("Copy Hex (\(hexStr))") {
                copyRegPasteboard(hexStr)
            }
            Button("Copy Signed Dec (\(signedVal))") {
                copyRegPasteboard(String(signedVal))
            }
            Button("Copy Unsigned Dec (\(unsignedVal))") {
                copyRegPasteboard(String(unsignedVal))
            }
            Button("Copy \(reg.name) = \(displayValue)") {
                copyRegPasteboard("\(reg.name) = \(displayValue)")
            }
            Divider()
            Button("Inspect Address in Data Segment") {
                workspace.mode = .execute
                workspace.jumpToMemoryAddress(reg.value)
            }
            .disabled(!workspace.executionState.assembled)
        }
    }
}

// MARK: - CP1 Row View (Anchored Float/Double Popovers + Highlighting + Context Menu)

private struct CP1RowView: View {
    @Bindable var workspace: MarsWorkspace
    let reg: CP1RegisterItem
    let displayMode: CP1DisplayMode
    let canEdit: Bool
    let mutedColor: Color
    @Binding var editingKey: String?
    @ViewState private var isHovered: Bool = false

    private var theme: MarsTheme { workspace.activeTheme }
    private var s: CGFloat { workspace.uiScale }

    private var floatKey: String { "cp1_float:\(reg.number)" }
    private var doubleKey: String { "cp1_double:\(reg.number)" }

    private var isEditingFloat: Binding<Bool> {
        Binding(
            get: { editingKey == floatKey },
            set: { if !$0 && editingKey == floatKey { editingKey = nil } }
        )
    }

    private var isEditingDouble: Binding<Bool> {
        Binding(
            get: { editingKey == doubleKey },
            set: { if !$0 && editingKey == doubleKey { editingKey = nil } }
        )
    }

    var body: some View {
        let isFloatChanged = workspace.settings.registersHighlighting
            && workspace.executionState.changedCp1.contains(reg.number)
        let isDoubleChanged = workspace.settings.registersHighlighting
            && reg.number % 2 == 0
            && (workspace.executionState.changedCp1.contains(reg.number)
                || workspace.executionState.changedCp1.contains(reg.number + 1))

        let floatDisplay = workspace.settings.displayValuesInHex ? MarsFormat.hex32(reg.rawInt) : reg.floatValue
        let doubleDisplay = workspace.settings.displayValuesInHex ? reg.doubleRawHex : reg.doubleValue

        HStack(spacing: 4) {
            Text(displayMode == .doubleOnly ? "\(reg.name)/\(reg.number + 1)" : reg.name)
                .fontWeight(.semibold)
                .frame(width: displayMode == .doubleOnly ? 52 * s : 34 * s, alignment: .leading)

            if displayMode != .doubleOnly {
                Button {
                    guard canEdit else { return }
                    editingKey = floatKey
                } label: {
                    Text(floatDisplay)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                        .frame(
                            width: displayMode == .both ? 78 * s : nil,
                            alignment: .trailing
                        )
                        .frame(maxWidth: displayMode == .floatOnly ? .infinity : nil, alignment: .trailing)
                        .padding(.horizontal, 3)
                        .padding(.vertical, 1)
                        .background(
                            isFloatChanged
                                ? RoundedRectangle(cornerRadius: 4, style: .continuous).fill(theme.regChangeColor.opacity(0.24))
                                : nil
                        )
                }
                .buttonStyle(.plain)
                .help(canEdit ? "Edit single-precision float \(reg.name)" : "Assemble and pause to edit \(reg.name)")
                .popover(isPresented: isEditingFloat, arrowEdge: .leading) {
                    RegisterEditPopoverView(
                        workspace: workspace,
                        bank: "cp1_float",
                        regId: reg.number,
                        title: "\(reg.name) (Float)",
                        subtitle: "Enter IEEE 754 float (e.g. 3.14, -inf, nan) or 32-bit hex (0x…)",
                        initialValue: floatDisplay
                    ) {
                        editingKey = nil
                    }
                }
            }

            if displayMode != .floatOnly {
                if reg.number % 2 == 0 {
                    Button {
                        guard canEdit else { return }
                        editingKey = doubleKey
                    } label: {
                        Text(doubleDisplay)
                            .foregroundStyle(isDoubleChanged ? .primary : mutedColor)
                            .lineLimit(1)
                            .minimumScaleFactor(displayMode == .doubleOnly ? 0.85 : 0.72)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .padding(.horizontal, 3)
                            .padding(.vertical, 1)
                            .background(
                                isDoubleChanged
                                    ? RoundedRectangle(cornerRadius: 4, style: .continuous).fill(theme.regChangeColor.opacity(0.24))
                                    : nil
                            )
                    }
                    .buttonStyle(.plain)
                    .help(canEdit ? "Edit double-precision pair \(reg.name)–$f\(reg.number + 1)" : "Assemble and pause to edit double pair")
                    .popover(isPresented: isEditingDouble, arrowEdge: .leading) {
                        RegisterEditPopoverView(
                            workspace: workspace,
                            bank: "cp1_double",
                            regId: reg.number,
                            title: "\(reg.name)/$f\(reg.number + 1) (Double)",
                            subtitle: "Enter IEEE 754 double (e.g. 3.14159, inf, nan) or 64-bit hex (0x…)",
                            initialValue: doubleDisplay
                        ) {
                            editingKey = nil
                        }
                    }
                } else {
                    Text("")
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
        .font(workspace.monoFont(11))
        .padding(.horizontal, 10)
        .padding(.vertical, 3.5 * s)
        .background(
            Group {
                if isFloatChanged || isDoubleChanged {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(theme.regChangeColor.opacity(isHovered ? 0.22 : 0.14))
                } else if isHovered {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(0.065))
                }
            }
        )
        .overlay(alignment: .leading) {
            if isFloatChanged || isDoubleChanged {
                Capsule()
                    .fill(theme.regChangeColor)
                    .frame(width: 2.5)
                    .padding(.vertical, 3)
            }
        }
        .padding(.horizontal, 4)
        .onHover { hovering in
            isHovered = hovering
        }
        .contextMenu {
            Button("Copy Hex (\(MarsFormat.hex32(reg.rawInt)))") {
                copyRegPasteboard(MarsFormat.hex32(reg.rawInt))
            }
            Button("Copy Float (\(reg.floatValue))") {
                copyRegPasteboard(reg.floatValue)
            }
            if reg.number % 2 == 0 {
                Divider()
                Button("Copy Double Hex (\(reg.doubleRawHex))") {
                    copyRegPasteboard(reg.doubleRawHex)
                }
                Button("Copy Double (\(reg.doubleValue))") {
                    copyRegPasteboard(reg.doubleValue)
                }
            }
            Divider()
            Button("Copy \(reg.name) = \(floatDisplay)") {
                copyRegPasteboard("\(reg.name) = \(floatDisplay)")
            }
        }
    }
}

// MARK: - CP0 Row View (Anchored Popover + Context Menu)

private struct CP0RowView: View {
    @Bindable var workspace: MarsWorkspace
    let reg: RegisterItem
    let canEdit: Bool
    let mutedColor: Color
    @Binding var editingKey: String?
    @ViewState private var isHovered: Bool = false

    private var theme: MarsTheme { workspace.activeTheme }
    private var s: CGFloat { workspace.uiScale }
    private var rowKey: String { "cp0:\(reg.number)" }

    private var isEditing: Binding<Bool> {
        Binding(
            get: { editingKey == rowKey },
            set: { if !$0 && editingKey == rowKey { editingKey = nil } }
        )
    }

    var body: some View {
        let isChanged = workspace.settings.registersHighlighting && workspace.executionState.changedCp0.contains(reg.number)
        let role = MipsRegisterInfo.abiRole(for: reg.name)
        let displayValue = MarsFormat.formatValue(reg.value, hex: workspace.settings.displayValuesInHex)
        let hexStr = MarsFormat.hex32(reg.value)
        let signedVal = Int32(truncatingIfNeeded: reg.value)
        let unsignedVal = UInt32(bitPattern: signedVal)

        Button {
            guard canEdit else { return }
            editingKey = rowKey
        } label: {
            HStack {
                Text(reg.name)
                    .fontWeight(.semibold)
                    .frame(width: 78 * s, alignment: .leading)
                Text("$\(reg.number)")
                    .foregroundStyle(mutedColor)
                    .frame(width: 28 * s, alignment: .trailing)
                Spacer()
                Text(displayValue)
                    .lineLimit(1)
            }
            .font(workspace.monoFont(11.5))
            .padding(.horizontal, 10)
            .padding(.vertical, 6 * s)
            .background(
                Group {
                    if isChanged {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(theme.regChangeColor.opacity(isHovered ? 0.30 : 0.22))
                    } else if isHovered {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.primary.opacity(0.065))
                    }
                }
            )
            .overlay(alignment: .leading) {
                if isChanged {
                    Capsule()
                        .fill(theme.regChangeColor)
                        .frame(width: 2.5)
                        .padding(.vertical, 3)
                }
            }
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .help("\(role?.detail ?? reg.name)\(canEdit ? " • Click to edit" : "")")
        .popover(isPresented: isEditing, arrowEdge: .leading) {
            RegisterEditPopoverView(
                workspace: workspace,
                bank: "cp0",
                regId: reg.number,
                title: "\(reg.name) (CP0)",
                subtitle: role?.detail ?? "Enter hexadecimal (0x…) or 32-bit integer",
                initialValue: displayValue
            ) {
                editingKey = nil
            }
        }
        .contextMenu {
            Button("Copy Hex (\(hexStr))") {
                copyRegPasteboard(hexStr)
            }
            Button("Copy Signed Dec (\(signedVal))") {
                copyRegPasteboard(String(signedVal))
            }
            Button("Copy Unsigned Dec (\(unsignedVal))") {
                copyRegPasteboard(String(unsignedVal))
            }
            Button("Copy \(reg.name) = \(displayValue)") {
                copyRegPasteboard("\(reg.name) = \(displayValue)")
            }
            Divider()
            Button("Inspect Address in Data Segment") {
                workspace.mode = .execute
                workspace.jumpToMemoryAddress(reg.value)
            }
            .disabled(!workspace.executionState.assembled)
        }
    }
}

// MARK: - Anchored Validated Register Edit Popover

private struct RegisterEditPopoverView: View {
    @Bindable var workspace: MarsWorkspace
    let bank: String
    let regId: Int
    let title: String
    let subtitle: String
    let initialValue: String
    let onDismiss: () -> Void

    @ViewState private var editValueText: String = ""
    @ViewState private var rpcError: String? = nil
    @ViewState private var isSubmitting: Bool = false
    @FocusState private var isFocused: Bool

    private var theme: MarsTheme { workspace.activeTheme }

    private var previewInt32: Int32? {
        guard bank == "gpr" || bank == "cp0" else { return nil }
        let trimmed = editValueText.trimmingCharacters(in: .whitespacesAndNewlines)
        if case .success(let val) = MarsFormat.parseInt32Strict(trimmed) {
            return val
        }
        return nil
    }

    private var validatedPayload: Result<String, MarsValidationError> {
        let trimmed = editValueText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.empty) }

        switch bank {
        case "cp1_float":
            if trimmed.hasPrefix("0x") || trimmed.hasPrefix("0X") {
                return MarsFormat.parseHex32Strict(trimmed).map { MarsFormat.hex32(Int32(bitPattern: $0)) }
            }
            return MarsFormat.parseFloatStrict(trimmed).map { f in
                if f.isNaN { return "NaN" }
                if f == .infinity { return "Infinity" }
                if f == -.infinity { return "-Infinity" }
                return trimmed
            }

        case "cp1_double":
            if trimmed.hasPrefix("0x") || trimmed.hasPrefix("0X") {
                return MarsFormat.parseHex64Strict(trimmed).map { MarsFormat.hex64($0) }
            }
            return MarsFormat.parseDoubleStrict(trimmed).map { d in
                if d.isNaN { return "NaN" }
                if d == .infinity { return "Infinity" }
                if d == -.infinity { return "-Infinity" }
                return trimmed
            }

        default: // gpr, cp0
            return MarsFormat.parseInt32Strict(trimmed).map { val in
                if trimmed.hasPrefix("0x") || trimmed.hasPrefix("0X") {
                    return MarsFormat.hex32(val)
                }
                return String(val)
            }
        }
    }

    private var validPayloadString: String? {
        if case .success(let payload) = validatedPayload { return payload }
        return nil
    }

    private var errorText: String? {
        if let rpcError { return rpcError }
        if case .failure(let err) = validatedPayload {
            return err.localizedDescription
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Edit \(title)")
                .font(.headline)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 245, alignment: .leading)

            TextField("Value", text: $editValueText)
                .textFieldStyle(.roundedBorder)
                .font(workspace.monoFont(12.5))
                .frame(width: 245)
                .focused($isFocused)
                .onChange(of: editValueText) { _, _ in
                    rpcError = nil
                }
                .onSubmit { commit() }

            if let previewVal = previewInt32 {
                let u = UInt32(bitPattern: previewVal)
                let i = Int(previewVal)
                VStack(alignment: .leading, spacing: 3.5) {
                    HStack {
                        Text("Hex").foregroundStyle(.secondary)
                        Spacer()
                        Text(MarsFormat.hex32(i))
                    }
                    HStack {
                        Text("Signed").foregroundStyle(.secondary)
                        Spacer()
                        Text("\(previewVal)")
                    }
                    HStack {
                        Text("Unsigned").foregroundStyle(.secondary)
                        Spacer()
                        Text("\(u)")
                    }
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text("Binary (32-bit)").foregroundStyle(.secondary)
                        Text(MarsFormat.binary32Grouped(i))
                            .font(workspace.monoFont(9.5))
                            .foregroundStyle(theme.accentColor.opacity(0.92))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .font(workspace.monoFont(10.5))
                .padding(8)
                .frame(width: 245, alignment: .leading)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            if let errorText {
                Text(errorText)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 245, alignment: .leading)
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
                        Text(isSubmitting ? "Applying…" : "Apply")
                            .foregroundStyle(theme.accentButtonForegroundColor)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(validPayloadString == nil || isSubmitting)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(14)
        .preferredColorScheme(.dark)
        .tint(theme.accentColor)
        .onAppear {
            editValueText = initialValue
            rpcError = nil
            isFocused = true
        }
    }

    private func commit() {
        guard let payload = validPayloadString, !isSubmitting else { return }
        isSubmitting = true
        rpcError = nil
        Task {
            let err = await workspace.updateRegisterValidating(bank: bank, id: regId, valueString: payload)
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
private func copyRegPasteboard(_ text: String) {
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.setString(text, forType: .string)
}
