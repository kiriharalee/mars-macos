import SwiftUI
import AppKit

public struct MarsSettingsView: View {
    @Bindable var workspace: MarsWorkspace

    private var theme: MarsTheme { workspace.activeTheme }

    public var body: some View {
        TabView {
            appearanceAndFXTab
                .tabItem { Label("Themes & FX", systemImage: "paintpalette") }

            editorTab
                .tabItem { Label("Editor", systemImage: "chevron.left.forwardslash.chevron.right") }

            assemblerTab
                .tabItem { Label("Assembler", systemImage: "hammer") }

            executionTab
                .tabItem { Label("Execution", systemImage: "play.circle") }

            memoryConfigTab
                .tabItem { Label("Memory Map", systemImage: "memorychip") }
        }
        .frame(width: 660, height: 560)
        .preferredColorScheme(.dark)
        .tint(theme.accentColor)
    }

    // MARK: - 1. Themes, UI Scale, Font Picker & Visual Typing FX

    private var appearanceAndFXTab: some View {
        Form {
            Section("Dark Liquid Glass Theme") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 175), spacing: 10)], spacing: 10) {
                    ForEach(MarsTheme.all) { t in
                        let selected = (workspace.settings.themeId == t.id)
                        Button {
                            workspace.settings.themeId = t.id
                            workspace.syncBackendSettings()
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 4) {
                                    ForEach(Array(t.swatchColors.enumerated()), id: \.offset) { _, swatch in
                                        Circle()
                                            .fill(swatch)
                                            .frame(width: 12, height: 12)
                                            .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75))
                                    }
                                    Spacer()
                                    if selected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(t.accentColor)
                                            .font(.caption)
                                    }
                                }
                                Text(t.name)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(.primary)
                                Text(t.tagline)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(t.canvasColor, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(selected ? t.accentColor : Color.white.opacity(0.12), lineWidth: selected ? 2 : 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            }

            Section("Interface Scale & Code Font") {
                HStack(spacing: 8) {
                    Text("UI Scale")
                    Spacer()
                    ForEach([0.85, 1.0, 1.15, 1.25, 1.40, 1.50], id: \.self) { preset in
                        let isCur = abs(workspace.settings.uiScale - preset) < 0.02
                        Button("\(Int((preset * 100.0).rounded()))%") {
                            workspace.setUIScale(preset)
                        }
                        .buttonStyle(.bordered)
                        .tint(isCur ? theme.accentColor : .secondary)
                        .controlSize(.small)
                    }
                }

                HStack {
                    Text("Fine Scale")
                    Spacer()
                    Slider(
                        value: Binding(
                            get: { workspace.settings.uiScale },
                            set: { workspace.setUIScale($0) }
                        ),
                        in: 0.85...1.50,
                        step: 0.05
                    )
                    .frame(width: 220)
                    Text(workspace.uiScalePercentText)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .frame(width: 48, alignment: .trailing)
                }

                Picker("Monospace Font", selection: binding(\.editorFontFamily)) {
                    ForEach(MarsFonts.availableMonospaceFamilies, id: \.self) { fam in
                        Text(fam)
                            .font(MarsFonts.swiftUIMonoFont(family: fam, size: 13))
                            .tag(fam)
                    }
                }

                HStack {
                    Text("Base Editor Font Size")
                    Spacer()
                    Slider(value: binding(\.editorFontSize), in: 10...24, step: 0.5)
                        .frame(width: 200)
                    Text(String(format: "%.1f pt", workspace.settings.editorFontSize))
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 52, alignment: .trailing)
                }

                // Live Font & Theme Preview
                HStack {
                    Text("addi  $t0, $s1, 42   # Preview \(workspace.settings.editorFontFamily)")
                        .font(workspace.monoFont(CGFloat(workspace.settings.editorFontSize)))
                        .foregroundStyle(Color(hex: theme.opcodeHex))
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(theme.canvasColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }

            Section("Cursor Style & Visual Typing Effects") {
                Toggle("Enable visual typing & cursor effects", isOn: binding(\.typingEffectsEnabled))

                Picker("Cursor Shape", selection: binding(\.cursorStyle)) {
                    ForEach(MarsCursorStyle.allCases) { style in
                        Text(style.shortLabel).tag(style)
                    }
                }
                .pickerStyle(.segmented)

                Picker("Cursor Animation", selection: binding(\.cursorBlinkMode)) {
                    ForEach(MarsCursorBlinkMode.allCases) { bm in
                        Text(bm.displayName).tag(bm)
                    }
                }

                Toggle("Smooth gliding cursor interpolation", isOn: binding(\.smoothCursorEnabled))
                    .disabled(!workspace.settings.typingEffectsEnabled)
                Toggle("Cursor comet motion trail", isOn: binding(\.cursorTrailEnabled))
                    .disabled(!workspace.settings.typingEffectsEnabled || !workspace.settings.smoothCursorEnabled)
                Toggle("Keystroke glow & ember spark particles", isOn: binding(\.keystrokeGlowEnabled))
                    .disabled(!workspace.settings.typingEffectsEnabled)
                Toggle("Active line accent glow bar", isOn: binding(\.activeLineGlowEnabled))
                    .disabled(!workspace.settings.typingEffectsEnabled)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - 2. Editor & Suggestions Mode Tab

    private var editorTab: some View {
        Form {
            Section("Code Intelligence & Suggestions Mode") {
                Picker("Suggestions Mode", selection: binding(\.suggestionMode)) {
                    ForEach(MipsSuggestionMode.allCases) { mode in
                        Label(mode.displayName, systemImage: mode.symbolName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                if workspace.settings.suggestionMode == .smart {
                    Text("Smart IDE (VS Code) mode checks your MIPS code live for typos, invalid registers, $zero writes, misaligned loads/stores, undefined labels, stack imbalances, and syscall mistakes — with wavy underlines, 1-click Quick Fixes, and context-aware opcode, directive, register, and label completions.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Original MARS mode matches classic MARS 4.5 popup instruction and directive syntax suggestions without live bug squiggles.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Toggle("Show instruction / syntax suggestion popup while typing", isOn: binding(\.popupInstructionGuidance))
                Stepper("Minimum prefix length: \(workspace.settings.popupPrefixLength) character(s)", value: binding(\.popupPrefixLength), in: 1...3)
                    .disabled(!workspace.settings.popupInstructionGuidance)
            }

            Section("Files & Editing") {
                Toggle("Auto-save saved files automatically while editing", isOn: binding(\.autoSaveEnabled))
                Stepper("Tab Size: \(workspace.settings.editorTabSize) spaces", value: binding(\.editorTabSize), in: 1...16)
                Toggle("Display line numbers in gutter", isOn: binding(\.showLineNumbers))
                Toggle("Highlight current line", isOn: binding(\.highlightCurrentLine))
                Toggle("Auto-indent on new line", isOn: binding(\.autoIndent))
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - 3. Assembler Tab

    private var assemblerTab: some View {
        Form {
            Section("Assembly Behavior") {
                Toggle("Permit extended (pseudo) instructions and formats", isOn: binding(\.extendedAssembler))
                Toggle("Initialize Program Counter to global 'main' if defined", isOn: binding(\.startAtMain))
                Toggle("Assembler warnings are considered errors", isOn: binding(\.warningsAreErrors))
                Toggle("Assemble all files in directory", isOn: binding(\.assembleAll))
                Toggle("Assemble file upon opening", isOn: binding(\.assembleOnOpen))
            }

            Section("Exception Handler") {
                Toggle("Include exception handler file in all assembly operations", isOn: binding(\.exceptionHandlerEnabled))
                HStack {
                    TextField("Path to MIPS exception handler (.asm / .s)", text: binding(\.exceptionHandlerPath))
                        .textFieldStyle(.roundedBorder)
                        .disabled(!workspace.settings.exceptionHandlerEnabled)
                    Button("Browse…") {
                        let panel = NSOpenPanel()
                        panel.allowsMultipleSelection = false
                        panel.canChooseDirectories = false
                        panel.title = "Choose MIPS Exception Handler"
                        if panel.runModal() == .OK, let url = panel.url {
                            workspace.settings.exceptionHandlerPath = url.path
                            workspace.syncBackendSettings()
                        }
                    }
                    .disabled(!workspace.settings.exceptionHandlerEnabled)
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - 4. Execution Tab

    private var executionTab: some View {
        Form {
            Section("Simulator Options") {
                Toggle("Delayed branching (simulate MIPS branch delay slot)", isOn: binding(\.delayedBranching))
                    .disabled(workspace.executionState.running)
                Toggle("Self-modifying code (allow writes/branches in text segment)", isOn: binding(\.selfModifyingCode))
                Toggle("Program arguments provided to MIPS program ($a0/$a1)", isOn: binding(\.programArguments))
                Toggle("Popup dialog for input syscalls (5, 6, 7, 8, 12)", isOn: binding(\.popupSyscallInput))
            }

            Section("Execute Display & Highlighting") {
                Toggle("Show Labels window (symbol table) in Execute view", isOn: binding(\.labelWindowVisibility))
                Toggle("Display memory addresses in hexadecimal", isOn: binding(\.displayAddressesInHex))
                Toggle("Display memory and register values in hexadecimal", isOn: binding(\.displayValuesInHex))
                Toggle("Highlight modified cells in Data Segment", isOn: binding(\.dataSegmentHighlighting))
                Toggle("Highlight modified registers in Registers Inspector", isOn: binding(\.registersHighlighting))
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - 5. Memory Configuration Tab

    private var memoryConfigTab: some View {
        let activeConfig = workspace.memoryConfigurations.first(where: { $0.id == workspace.settings.memoryConfiguration })
            ?? workspace.memoryConfigurations.first

        return Form {
            Section("Simulated MIPS Memory Configuration") {
                Picker("Configuration", selection: binding(\.memoryConfiguration)) {
                    ForEach(workspace.memoryConfigurations) { cfg in
                        Text(cfg.name).tag(cfg.id)
                    }
                }
                .pickerStyle(.radioGroup)
                .disabled(workspace.executionState.running)
            }

            if let cfg = activeConfig {
                Section("Segment Base & Limit Addresses") {
                    ForEach(cfg.items) { item in
                        HStack {
                            Text(item.name)
                                .font(.callout)
                            Spacer()
                            Text(MarsFormat.hex32(item.address))
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func binding<T>(_ keyPath: WritableKeyPath<MarsSettingsModel, T>) -> Binding<T> {
        Binding(
            get: { workspace.settings[keyPath: keyPath] },
            set: { newValue in
                workspace.settings[keyPath: keyPath] = newValue
                workspace.syncBackendSettings()
            }
        )
    }
}
