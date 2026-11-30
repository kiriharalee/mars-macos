import SwiftUI

public struct RegistersInspectorView: View {
    @Bindable var workspace: MarsWorkspace
    @ViewState private var filterText: String = ""
    @ViewState private var editingTarget: RegisterEditTarget? = nil
    @ViewState private var editValueText: String = ""

    private var theme: MarsTheme { workspace.activeTheme }
    private var s: CGFloat { workspace.uiScale }

    struct RegisterEditTarget: Identifiable {
        let id = UUID()
        let bank: String
        let regId: Int
        let title: String
        let subtitle: String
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
                        TextField("Filter…", text: $filterText)
                            .textFieldStyle(.plain)
                            .font(workspace.uiFont(12))
                        if !filterText.isEmpty {
                            Button { filterText = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                    Button {
                        workspace.settings.displayValuesInHex.toggle()
                        workspace.syncBackendSettings()
                    } label: {
                        Text(workspace.settings.displayValuesInHex ? "HEX" : "DEC")
                            .font(workspace.monoFont(10.5, weight: .bold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(theme.accentColor.opacity(0.18), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .foregroundStyle(theme.accentColor)
                    }
                    .buttonStyle(.plain)
                    .help("Toggle Hexadecimal / Decimal display for registers & memory values")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(theme.surfaceColor)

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
        .background(theme.canvasColor)
        .popover(item: $editingTarget) { target in
            VStack(alignment: .leading, spacing: 10) {
                Text("Edit \(target.title)")
                    .font(.headline)
                Text(target.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("Value", text: $editValueText)
                    .textFieldStyle(.roundedBorder)
                    .font(workspace.monoFont(12.5))
                    .frame(width: 220)
                    .onSubmit { commitRegisterEdit(target) }
                HStack {
                    Spacer()
                    Button("Cancel") { editingTarget = nil }
                    Button("Apply") { commitRegisterEdit(target) }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding(14)
            .preferredColorScheme(.dark)
        }
    }

    // MARK: - General Purpose Registers

    private var filteredGPRs: [RegisterItem] {
        let q = filterText.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return workspace.executionState.gpr }
        return workspace.executionState.gpr.filter {
            $0.name.localizedCaseInsensitiveContains(q) || "\($0.number)".contains(q)
        }
    }

    private var gprTableView: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Name").frame(width: 52 * s, alignment: .leading)
                Text("#").frame(width: 26 * s, alignment: .trailing)
                Spacer()
                Text("Value")
            }
            .font(workspace.uiFont(10.5, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(theme.surfaceColor.opacity(0.9))

            Divider()

            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(filteredGPRs) { reg in
                        let isChanged = workspace.settings.registersHighlighting && workspace.executionState.changedGpr.contains(reg.number)
                        let editable = reg.number != 0
                        Button {
                            guard editable else { return }
                            editingTarget = RegisterEditTarget(
                                bank: "gpr",
                                regId: reg.number,
                                title: reg.name,
                                subtitle: "Enter hexadecimal (0x…) or signed decimal integer"
                            )
                            editValueText = MarsFormat.formatValue(reg.value, hex: workspace.settings.displayValuesInHex)
                        } label: {
                            HStack(spacing: 4) {
                                Text(reg.name)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(reg.number == 32 ? theme.accentColor : .primary)
                                    .frame(width: 52 * s, alignment: .leading)
                                Text(reg.number < 32 ? "\(reg.number)" : "—")
                                    .foregroundStyle(.tertiary)
                                    .frame(width: 26 * s, alignment: .trailing)
                                Spacer(minLength: 4)
                                Text(reg.number == 32
                                     ? MarsFormat.formatUnsigned(reg.value, hex: workspace.settings.displayValuesInHex)
                                     : MarsFormat.formatValue(reg.value, hex: workspace.settings.displayValuesInHex))
                                    .foregroundStyle(reg.value == 0 && !isChanged ? .secondary : .primary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                            }
                            .font(workspace.monoFont(11.5))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 4 * s)
                            .background(
                                isChanged
                                    ? RoundedRectangle(cornerRadius: 6, style: .continuous).fill(theme.regChangeColor.opacity(0.24))
                                    : nil
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(editable ? "Click to edit \(reg.name)" : "$zero is hardwired to 0")
                    }
                }
                .padding(.vertical, 6)
            }
            .clipped()
        }
    }

    // MARK: - Coprocessor 1 (FPU + Condition Flags)

    private var filteredCP1: [CP1RegisterItem] {
        let q = filterText.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return workspace.executionState.cp1 }
        return workspace.executionState.cp1.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    private var cp1TableView: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text("Reg").frame(width: 34 * s, alignment: .leading)
                Text("Float").frame(width: 78 * s, alignment: .trailing)
                Text("Double").frame(maxWidth: .infinity, alignment: .trailing)
            }
            .font(workspace.uiFont(10.5, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(theme.surfaceColor.opacity(0.9))

            Divider()

            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(filteredCP1) { reg in
                        let isChanged = workspace.settings.registersHighlighting && workspace.executionState.changedCp1.contains(reg.number)
                        HStack(spacing: 4) {
                            Text(reg.name)
                                .fontWeight(.semibold)
                                .frame(width: 34 * s, alignment: .leading)

                            Button {
                                editingTarget = RegisterEditTarget(
                                    bank: "cp1_float",
                                    regId: reg.number,
                                    title: "\(reg.name) (Float)",
                                    subtitle: "Enter float value or 32-bit hex (0x…)"
                                )
                                editValueText = workspace.settings.displayValuesInHex ? MarsFormat.hex32(reg.rawInt) : reg.floatValue
                            } label: {
                                Text(workspace.settings.displayValuesInHex ? MarsFormat.hex32(reg.rawInt) : reg.floatValue)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                    .frame(width: 78 * s, alignment: .trailing)
                            }
                            .buttonStyle(.plain)
                            .help("Edit single-precision float \(reg.name)")

                            if reg.number % 2 == 0 {
                                Button {
                                    editingTarget = RegisterEditTarget(
                                        bank: "cp1_double",
                                        regId: reg.number,
                                        title: "\(reg.name)/$f\(reg.number + 1) (Double)",
                                        subtitle: "Enter double value or 64-bit hex (0x…)"
                                    )
                                    editValueText = workspace.settings.displayValuesInHex ? reg.doubleRawHex : reg.doubleValue
                                } label: {
                                    Text(workspace.settings.displayValuesInHex ? reg.doubleRawHex : reg.doubleValue)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.70)
                                        .frame(maxWidth: .infinity, alignment: .trailing)
                                }
                                .buttonStyle(.plain)
                                .help("Edit double-precision pair \(reg.name)–$f\(reg.number + 1)")
                            } else {
                                Text("")
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                            }
                        }
                        .font(workspace.monoFont(11))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 3.5 * s)
                        .background(
                            isChanged
                                ? RoundedRectangle(cornerRadius: 6, style: .continuous).fill(theme.regChangeColor.opacity(0.24))
                                : nil
                        )
                    }
                }
                .padding(.vertical, 6)
            }
            .clipped()

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Condition Flags")
                    .font(workspace.uiFont(11, weight: .semibold))
                    .foregroundStyle(.secondary)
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
                                    .foregroundStyle(active ? theme.accentColor : .secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4 * s)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(active ? theme.accentColor.opacity(0.18) : Color.primary.opacity(0.06))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(10)
            .background(theme.surfaceColor)
        }
    }

    // MARK: - Coprocessor 0

    private var filteredCP0: [RegisterItem] {
        let q = filterText.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return workspace.executionState.cp0 }
        return workspace.executionState.cp0.filter {
            $0.name.localizedCaseInsensitiveContains(q) || "\($0.number)".contains(q)
        }
    }

    private var cp0TableView: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Name").frame(width: 78 * s, alignment: .leading)
                Text("#").frame(width: 26 * s, alignment: .trailing)
                Spacer()
                Text("Value")
            }
            .font(workspace.uiFont(10.5, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(theme.surfaceColor.opacity(0.9))

            Divider()

            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(filteredCP0) { reg in
                        let isChanged = workspace.settings.registersHighlighting && workspace.executionState.changedCp0.contains(reg.number)
                        Button {
                            editingTarget = RegisterEditTarget(
                                bank: "cp0",
                                regId: reg.number,
                                title: "\(reg.name) (CP0)",
                                subtitle: "Enter hexadecimal (0x…) or decimal value"
                            )
                            editValueText = MarsFormat.formatValue(reg.value, hex: workspace.settings.displayValuesInHex)
                        } label: {
                            HStack {
                                Text(reg.name)
                                    .fontWeight(.semibold)
                                    .frame(width: 78 * s, alignment: .leading)
                                Text("$\(reg.number)")
                                    .foregroundStyle(.tertiary)
                                    .frame(width: 26 * s, alignment: .trailing)
                                Spacer()
                                Text(MarsFormat.formatValue(reg.value, hex: workspace.settings.displayValuesInHex))
                                    .lineLimit(1)
                            }
                            .font(workspace.monoFont(11.5))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6 * s)
                            .background(
                                isChanged
                                    ? RoundedRectangle(cornerRadius: 6, style: .continuous).fill(theme.regChangeColor.opacity(0.24))
                                    : nil
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 6)
            }
            .clipped()
        }
    }

    private func commitRegisterEdit(_ target: RegisterEditTarget) {
        let val = editValueText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !val.isEmpty else { return }
        editingTarget = nil
        Task {
            await workspace.updateRegister(bank: target.bank, id: target.regId, valueString: val)
        }
    }
}
