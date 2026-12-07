import SwiftUI
import AppKit
import UniformTypeIdentifiers

public struct MarsSettingsView: View {
    @Bindable var workspace: MarsWorkspace

    private enum SettingsTab: String, Hashable {
        case themes
        case displayFX
        case editor
        case assembler
        case execution
        case memoryMap
    }

    @ViewState private var selectedTab: SettingsTab = .themes
    @ViewState private var showResetDefaultsConfirm: Bool = false
    @ViewState private var showDeleteThemeConfirm: Bool = false
    @ViewState private var showImportJSONSheet: Bool = false
    @ViewState private var importJSONText: String = ""
    @ViewState private var importJSONError: String? = nil
    @ViewState private var copiedJSONFeedback: Bool = false
    @ViewState private var fxPreviewTriggerToken: Int = 0
    @ViewState private var fxPreviewTriggerKind: CursorFXInteractivePreview.PreviewTriggerKind = .typeStep

    private enum MetadataField: Hashable {
        case name
        case tagline
    }

    @ViewState private var customNameDraft: String = ""
    @ViewState private var customTaglineDraft: String = ""
    @FocusState private var metadataFocus: MetadataField?
    @ViewState private var exceptionHandlerPathDraft: String = ""
    @FocusState private var exceptionPathFocused: Bool

    private var theme: MarsTheme { workspace.activeTheme }

    private static let curatedAccents: [(name: String, hex: UInt32)] = [
        ("Martian Ember", 0xFF5A36),
        ("Sapphire", 0x3898FF),
        ("Synth Magenta", 0xFF2E97),
        ("Electric Violet", 0x9B7BFF),
        ("Phosphor Jade", 0x2CE59B),
        ("Glacier Cyan", 0x4FD1E5),
        ("Solar Amber", 0xFE9F19),
        ("Coral Rose", 0xFF6482)
    ]

    public var body: some View {
        TabView(selection: $selectedTab) {
            themeStudioTab
                .tabItem { Label("Themes", systemImage: "paintpalette") }
                .tag(SettingsTab.themes)

            displayAndFXTab
                .tabItem { Label("Display & FX", systemImage: "sparkles") }
                .tag(SettingsTab.displayFX)

            editorTab
                .tabItem { Label("Editor", systemImage: "chevron.left.forwardslash.chevron.right") }
                .tag(SettingsTab.editor)

            assemblerTab
                .tabItem { Label("Assembler", systemImage: "hammer") }
                .tag(SettingsTab.assembler)

            executionTab
                .tabItem { Label("Execution", systemImage: "play.circle") }
                .tag(SettingsTab.execution)

            memoryConfigTab
                .tabItem { Label("Memory Map", systemImage: "memorychip") }
                .tag(SettingsTab.memoryMap)
        }
        .frame(minWidth: 780, idealWidth: 820, minHeight: 600, idealHeight: 640)
        .preferredColorScheme(.dark)
        .tint(theme.accentColor)
        .onAppear {
            applyRequestedSettingsTab()
            syncThemeMetadataDrafts()
            exceptionHandlerPathDraft = workspace.settings.exceptionHandlerPath
        }
        .onChange(of: workspace.requestedSettingsTab) { _, _ in
            applyRequestedSettingsTab()
        }
        .onChange(of: workspace.settings.themeId) { _, _ in
            metadataFocus = nil
            syncThemeMetadataDrafts(force: true)
        }
        .onChange(of: workspace.activeThemeRevision) { _, _ in
            syncThemeMetadataDrafts(force: false)
        }
        .onChange(of: workspace.settings.exceptionHandlerPath) { _, newValue in
            if !exceptionPathFocused {
                exceptionHandlerPathDraft = newValue
            }
        }
        .alert("Reset All Settings to Defaults?", isPresented: $showResetDefaultsConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Reset to Defaults", role: .destructive) {
                workspace.resetSettingsToDefaults()
                exceptionHandlerPathDraft = workspace.settings.exceptionHandlerPath
            }
        } message: {
            Text("This restores editor, assembler, execution, font, UI scale, and cursor preferences to their defaults. Your custom themes will be preserved.")
        }
        .alert("Delete Custom Theme \"\(theme.name)\"?", isPresented: $showDeleteThemeConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Delete Theme", role: .destructive) {
                workspace.deleteCustomTheme(id: theme.id)
            }
        } message: {
            Text("This permanently removes the custom theme from your workspace.")
        }
        .sheet(isPresented: $showImportJSONSheet) {
            importThemeJSONSheet
        }
    }

    private func applyRequestedSettingsTab() {
        guard let req = workspace.requestedSettingsTab else { return }
        switch req.lowercased() {
        case "themes": selectedTab = .themes
        case "display", "displayfx", "fx": selectedTab = .displayFX
        case "editor": selectedTab = .editor
        case "assembler": selectedTab = .assembler
        case "execution": selectedTab = .execution
        case "memory", "memorymap": selectedTab = .memoryMap
        default: break
        }
        workspace.requestedSettingsTab = nil
    }

    private func syncThemeMetadataDrafts(force: Bool = true) {
        let current = workspace.activeTheme
        if (force || metadataFocus != .name) && customNameDraft != current.name {
            customNameDraft = current.name
        }
        if (force || metadataFocus != .tagline) && customTaglineDraft != current.tagline {
            customTaglineDraft = current.tagline
        }
    }

    // MARK: - 1. Theme Studio Tab

    private var themeStudioTab: some View {
        VStack(spacing: 0) {
            // Live Syntax & Debugger Preview Banner
            liveThemePreviewBanner
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 12)
                .background(theme.surfaceColor.opacity(0.6))

            Divider()

            // Main Split: Theme Selector (Left) + Live Customizer (Right)
            HStack(spacing: 0) {
                themeSelectorColumn
                    .frame(width: 244)
                    .background(theme.surfaceColor.opacity(0.45))

                Divider()

                themeCustomizerColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var liveThemePreviewBanner: some View {
        let activeLine = 6
        return VStack(spacing: 10) {
            HStack(spacing: 0) {
                // Mini gutter with line numbers
                VStack(alignment: .trailing, spacing: 2) {
                    ForEach(1...8, id: \.self) { lineNum in
                        Text("\(lineNum)")
                            .font(MarsFonts.swiftUIMonoFont(family: workspace.settings.editorFontFamily, size: 11))
                            .foregroundStyle(lineNum == activeLine ? theme.accentColor : theme.mutedTextColor.opacity(0.7))
                            .frame(height: 16, alignment: .trailing)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(theme.gutterColor)

                // Code preview lines
                VStack(alignment: .leading, spacing: 2) {
                    previewCodeRow(lineNumber: 1, active: false) {
                        Text(".data").foregroundStyle(theme.directiveColor)
                    }
                    previewCodeRow(lineNumber: 2, active: false) {
                        HStack(spacing: 0) {
                            Text("msg: ").foregroundStyle(theme.labelColor)
                            Text(".asciiz ").foregroundStyle(theme.directiveColor)
                            Text("\"Hi MARS\"").foregroundStyle(theme.stringColor)
                        }
                    }
                    previewCodeRow(lineNumber: 3, active: false) {
                        Text(".text").foregroundStyle(theme.directiveColor)
                    }
                    previewCodeRow(lineNumber: 4, active: false) {
                        HStack(spacing: 0) {
                            Text(".globl ").foregroundStyle(theme.directiveColor)
                            Text("main").foregroundStyle(theme.labelColor)
                        }
                    }
                    previewCodeRow(lineNumber: 5, active: false) {
                        Text("main:").foregroundStyle(theme.labelColor)
                    }
                    previewCodeRow(lineNumber: 6, active: true) {
                        HStack(spacing: 0) {
                            Text("    ")
                            Text("addi ").foregroundStyle(theme.opcodeColor)
                            Text("$t0").foregroundStyle(theme.registerColor)
                            Text(", ").foregroundStyle(theme.textColor)
                            Text("$zero").foregroundStyle(theme.registerColor)
                            Text(", ").foregroundStyle(theme.textColor)
                            Text("42").foregroundStyle(theme.numberColor)
                            liveCursorIndicator
                            Text("  # live preview").foregroundStyle(theme.commentColor)
                        }
                    }
                    previewCodeRow(lineNumber: 7, active: false) {
                        HStack(spacing: 0) {
                            Text("    ")
                            Text("lw   ").foregroundStyle(theme.opcodeColor)
                            Text("$s0").foregroundStyle(theme.registerColor)
                            Text(", ").foregroundStyle(theme.textColor)
                            Text("0").foregroundStyle(theme.numberColor)
                            Text("(").foregroundStyle(theme.textColor)
                            Text("$sp").foregroundStyle(theme.registerColor)
                            Text(")").foregroundStyle(theme.textColor)
                        }
                    }
                    previewCodeRow(lineNumber: 8, active: false) {
                        HStack(spacing: 0) {
                            Text("    ")
                            Text("syscall").foregroundStyle(theme.opcodeColor)
                        }
                    }
                }
                .font(MarsFonts.swiftUIMonoFont(family: workspace.settings.editorFontFamily, size: 11.5))
                .padding(.vertical, 8)
                .padding(.trailing, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.canvasColor)

                // Mock debugger & accent preview chips
                VStack(alignment: .leading, spacing: 7) {
                    Text("LIVE CHIPS")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(theme.mutedTextColor)

                    HStack(spacing: 5) {
                        Circle().fill(theme.pcHighlightColor).frame(width: 7, height: 7)
                        Text("Current PC")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(theme.textColor)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.pcHighlightColor.opacity(0.24), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(theme.pcHighlightColor.opacity(0.65), lineWidth: 1))

                    HStack(spacing: 5) {
                        Circle().fill(theme.regChangeColor).frame(width: 7, height: 7)
                        Text("$t0 = 42")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(theme.regChangeColor)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.regChangeColor.opacity(0.16), in: RoundedRectangle(cornerRadius: 6, style: .continuous))

                    HStack(spacing: 5) {
                        Circle().fill(theme.dataChangeColor).frame(width: 7, height: 7)
                        Text("Mem Updated")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(theme.dataChangeColor)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.dataChangeColor.opacity(0.16), in: RoundedRectangle(cornerRadius: 6, style: .continuous))

                    HStack(spacing: 5) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 9.5, weight: .bold))
                        Text("Accent Button")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundStyle(theme.accentButtonForegroundColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity)
                    .background(theme.accentColor, in: Capsule())
                }
                .padding(10)
                .frame(width: 156)
                .background(theme.elevatedColor)
            }
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
            )
        }
    }

    private func previewCodeRow<Content: View>(lineNumber: Int, active: Bool, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 0) {
            if active {
                Rectangle()
                    .fill(theme.accentColor)
                    .frame(width: 2.5, height: 16)
                    .padding(.trailing, 7.5)
            } else {
                Spacer().frame(width: 10)
            }
            content()
            Spacer(minLength: 0)
        }
        .frame(height: 16)
        .background(active ? theme.accentColor.opacity(0.12) : Color.clear)
    }

    @ViewBuilder
    private var liveCursorIndicator: some View {
        switch workspace.settings.cursorStyle {
        case .bar:
            Rectangle()
                .fill(theme.caretColor)
                .frame(width: 1.8, height: 13)
                .padding(.horizontal, 1)
        case .thickBar:
            Capsule()
                .fill(theme.caretColor)
                .frame(width: 3.5, height: 13)
                .padding(.horizontal, 1)
        case .block:
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(theme.caretColor.opacity(0.82))
                .frame(width: 7, height: 13)
                .padding(.horizontal, 0.5)
        case .hollowBlock:
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .strokeBorder(theme.caretColor, lineWidth: 1.5)
                .frame(width: 7, height: 13)
                .padding(.horizontal, 0.5)
        case .underline:
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                Rectangle()
                    .fill(theme.caretColor)
                    .frame(width: 7, height: 2.2)
            }
            .frame(height: 13)
            .padding(.horizontal, 0.5)
        }
    }

    private var themeSelectorColumn: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("Built-In Themes")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)

                        ForEach(workspace.builtInThemes) { t in
                            themePreviewCard(t, badge: workspace.isBuiltInThemeModified(t.id) ? "Modified" : nil)
                        }
                    }

                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text("My Custom Themes")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(workspace.customThemes.count)")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 4)

                        if workspace.customThemes.isEmpty {
                            Text("Click \"+ New Theme\" to duplicate any palette and craft your own.")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        } else {
                            ForEach(workspace.customThemes) { t in
                                themePreviewCard(t, badge: "Custom")
                            }
                        }
                    }
                }
                .padding(12)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)

            Divider()

            HStack(spacing: 8) {
                Button {
                    let count = workspace.customThemes.count + 1
                    _ = workspace.createCustomTheme(from: theme.id, name: "\(theme.name) \(count)")
                } label: {
                    Label("New Theme", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    importJSONText = ""
                    importJSONError = nil
                    showImportJSONSheet = true
                } label: {
                    Label("Import JSON", systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(10)
        }
    }

    private func themePreviewCard(_ t: MarsTheme, badge: String?) -> some View {
        let selected = (workspace.settings.themeId == t.id)
        return Button {
            workspace.selectTheme(id: t.id)
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                // Miniature code preview strip
                HStack(spacing: 0) {
                    Rectangle()
                        .fill(t.gutterColor)
                        .frame(width: 14)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            Capsule().fill(t.directiveColor).frame(width: 24, height: 3.5)
                            Capsule().fill(t.labelColor).frame(width: 30, height: 3.5)
                        }
                        HStack(spacing: 4) {
                            Capsule().fill(t.opcodeColor).frame(width: 20, height: 3.5)
                            Capsule().fill(t.registerColor).frame(width: 16, height: 3.5)
                            Capsule().fill(t.numberColor).frame(width: 12, height: 3.5)
                            Capsule().fill(t.commentColor).frame(width: 34, height: 3.5)
                        }
                        HStack(spacing: 4) {
                            Capsule().fill(t.stringColor).frame(width: 40, height: 3.5)
                            Capsule().fill(t.textColor.opacity(0.75)).frame(width: 22, height: 3.5)
                        }
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(t.canvasColor)

                    VStack {
                        Capsule()
                            .fill(t.accentColor)
                            .frame(width: 6, height: 18)
                    }
                    .padding(.trailing, 6)
                    .frame(maxHeight: .infinity)
                    .background(t.canvasColor)
                }
                .frame(height: 30)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.75)
                )

                HStack(spacing: 6) {
                    Text(t.name)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if let badge {
                        Text(badge)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(badge == "Custom" ? t.accentColor : .orange)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background((badge == "Custom" ? t.accentColor : Color.orange).opacity(0.16), in: Capsule())
                    }
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12.5))
                            .foregroundStyle(t.accentColor)
                    }
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? t.elevatedColor : Color.white.opacity(0.03))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(selected ? t.accentColor : Color.white.opacity(0.10), lineWidth: selected ? 1.8 : 0.8)
            )
        }
        .buttonStyle(.plain)
    }

    private var themeCustomizerColumn: some View {
        let commentRatio = MarsTheme.contrastRatio(theme.commentHex, theme.canvasHex)
        let passesAA = commentRatio >= 4.5

        return VStack(spacing: 0) {
            // Theme Metadata Header
            VStack(alignment: .leading, spacing: 10) {
                if theme.isCustom {
                    HStack(alignment: .top, spacing: 10) {
                        VStack(alignment: .leading, spacing: 6) {
                            TextField("Theme Name", text: $customNameDraft)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 13.5, weight: .semibold))
                                .focused($metadataFocus, equals: .name)
                                .onSubmit { commitCustomMetadata() }
                                .onChange(of: customNameDraft) { _, newValue in
                                    guard metadataFocus == .name else { return }
                                    if !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && newValue != theme.name {
                                        workspace.updateCustomThemeMetadata(themeId: theme.id, name: newValue, tagline: customTaglineDraft, trim: false)
                                    }
                                }
                            TextField("Tagline / Description", text: $customTaglineDraft)
                                .textFieldStyle(.roundedBorder)
                                .font(.caption)
                                .focused($metadataFocus, equals: .tagline)
                                .onSubmit { commitCustomMetadata() }
                                .onChange(of: customTaglineDraft) { _, newValue in
                                    guard metadataFocus == .tagline else { return }
                                    if newValue != theme.tagline {
                                        workspace.updateCustomThemeMetadata(themeId: theme.id, name: customNameDraft, tagline: newValue, trim: false)
                                    }
                                }
                                .onChange(of: metadataFocus) { oldFocus, newFocus in
                                    if oldFocus != nil && newFocus == nil {
                                        commitCustomMetadata()
                                    }
                                }
                        }

                        Button(role: .destructive) {
                            showDeleteThemeConfirm = true
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                } else {
                    HStack(alignment: .top, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 8) {
                                Text(theme.name)
                                    .font(.headline)
                                if workspace.isBuiltInThemeModified(theme.id) {
                                    Text("Modified")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(.orange)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.orange.opacity(0.16), in: Capsule())
                                }
                            }
                            Text(theme.tagline)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Duplicate as Custom") {
                            let count = workspace.customThemes.count + 1
                            _ = workspace.createCustomTheme(from: theme.id, name: "\(theme.name) Custom \(count)")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("Reset to Default") {
                            workspace.resetBuiltInTheme(id: theme.id)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(!workspace.isBuiltInThemeModified(theme.id))
                    }
                }

                // Action Bar: Copy JSON + Readability Contrast Badge
                HStack(spacing: 10) {
                    Button {
                        if let json = workspace.exportThemeJSON(id: theme.id) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(json, forType: .string)
                            copiedJSONFeedback = true
                            Task {
                                try? await Task.sleep(nanoseconds: 1_800_000_000)
                                copiedJSONFeedback = false
                            }
                        }
                    } label: {
                        Label(copiedJSONFeedback ? "Copied!" : "Copy Theme JSON", systemImage: copiedJSONFeedback ? "checkmark" : "doc.on.doc")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Spacer()

                    HStack(spacing: 5) {
                        Image(systemName: passesAA ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                            .font(.caption)
                        Text(String(format: "Comments %.1f:1 %@", commentRatio, passesAA ? "AA" : "Low"))
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    }
                    .foregroundStyle(passesAA ? Color.green : Color.orange)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background((passesAA ? Color.green : Color.orange).opacity(0.14), in: Capsule())
                    .help("WCAG 2.1 contrast ratio of comments against the editor canvas (>= 4.5:1 recommended for AA readability).")
                }

                // Quick Accent Swatches Row
                HStack(spacing: 8) {
                    Text("Quick Accent")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    ForEach(Self.curatedAccents, id: \.hex) { swatch in
                        let isCur = theme.accentHex == swatch.hex
                        Button {
                            workspace.updateThemeColor(themeId: theme.id, role: .accent, hex: swatch.hex)
                        } label: {
                            Circle()
                                .fill(Color(hex: swatch.hex))
                                .frame(width: 18, height: 18)
                                .overlay(
                                    Circle()
                                        .strokeBorder(isCur ? Color.white : Color.white.opacity(0.25), lineWidth: isCur ? 2 : 0.8)
                                )
                                .scaleEffect(isCur ? 1.12 : 1.0)
                        }
                        .buttonStyle(.plain)
                        .help("Set accent to \(swatch.name) (\(MarsTheme.hexString(swatch.hex)))")
                    }
                }
            }
            .padding(14)

            Divider()

            // Categorized Color Editor
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(MarsThemeColorGroup.allCases) { group in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(group.displayName)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 4)

                            VStack(spacing: 0) {
                                let roles = MarsThemeColorRole.roles(in: group)
                                ForEach(Array(roles.enumerated()), id: \.element.id) { idx, role in
                                    ThemeColorRoleRow(
                                        role: role,
                                        hex: theme.hex(for: role),
                                        onUpdate: { newHex in
                                            workspace.updateThemeColor(themeId: theme.id, role: role, hex: newHex)
                                        }
                                    )
                                    .id("\(theme.id):\(role.id)")
                                    if idx < roles.count - 1 {
                                        Divider().padding(.leading, 12)
                                    }
                                }
                            }
                            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.75)
                            )
                        }
                    }
                }
                .padding(14)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
        }
    }

    private func commitCustomMetadata() {
        guard theme.isCustom else { return }
        workspace.updateCustomThemeMetadata(themeId: theme.id, name: customNameDraft, tagline: customTaglineDraft)
    }

    private var importThemeJSONSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Import Custom Theme JSON")
                        .font(.headline)
                    Text("Paste JSON exported from Theme Studio's \"Copy Theme JSON\" button.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Paste Clipboard") {
                    if let str = NSPasteboard.general.string(forType: .string) {
                        importJSONText = str
                        importJSONError = nil
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            TextEditor(text: $importJSONText)
                .font(.system(size: 11.5, design: .monospaced))
                .frame(minHeight: 200)
                .padding(6)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
                .onChange(of: importJSONText) { _, _ in
                    importJSONError = nil
                }

            if let err = importJSONError {
                Label(err, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Spacer()
                    Button("Cancel") {
                        showImportJSONSheet = false
                    }
                    .buttonStyle(.glass)
                    .keyboardShortcut(.cancelAction)

                    Button {
                        switch workspace.importCustomThemeJSON(importJSONText) {
                        case .success:
                            showImportJSONSheet = false
                        case .failure(let err):
                            importJSONError = err.message
                        }
                    } label: {
                        Text("Import Theme")
                            .foregroundStyle(theme.accentButtonForegroundColor)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(importJSONText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(20)
        .frame(width: 480)
        .preferredColorScheme(.dark)
        .tint(theme.accentColor)
    }

    // MARK: - 2. Display & FX Tab (Pure Editor Preferences — Zero Backend RPC Spam)

    private var displayAndFXTab: some View {
        Form {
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
                    .frame(width: 240)
                    Text(workspace.uiScalePercentText)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .frame(width: 48, alignment: .trailing)
                }

                Picker("Monospace Font", selection: editorPrefBinding(\.editorFontFamily)) {
                    ForEach(MarsFonts.availableMonospaceFamilies, id: \.self) { fam in
                        Text(fam)
                            .font(MarsFonts.swiftUIMonoFont(family: fam, size: 13))
                            .tag(fam)
                    }
                }

                HStack {
                    Text("Base Editor Font Size")
                    Spacer()
                    Slider(value: editorPrefBinding(\.editorFontSize), in: 10...24, step: 0.5)
                        .frame(width: 220)
                    Text(String(format: "%.1f pt", workspace.settings.editorFontSize))
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 52, alignment: .trailing)
                }

                // Live multi-token syntax & cursor preview using chosen font/size/cursor
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 0) {
                        Text("main: ").foregroundStyle(theme.labelColor)
                        Text("addi ").foregroundStyle(theme.opcodeColor)
                        Text("$t0").foregroundStyle(theme.registerColor)
                        Text(", ").foregroundStyle(theme.textColor)
                        Text("$s1").foregroundStyle(theme.registerColor)
                        Text(", ").foregroundStyle(theme.textColor)
                        Text("42").foregroundStyle(theme.numberColor)
                        liveCursorIndicator
                        Text("  # \(workspace.settings.editorFontFamily)").foregroundStyle(theme.commentColor)
                    }
                    HStack(spacing: 0) {
                        Text("      .asciiz ").foregroundStyle(theme.directiveColor)
                        Text("\"Hello MIPS!\"").foregroundStyle(theme.stringColor)
                    }
                }
                .font(workspace.monoFont(CGFloat(workspace.settings.editorFontSize)))
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.canvasColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.1), lineWidth: 0.8)
                )
            }

            Section("Liquid Glass Appearance") {
                Picker("Material Depth", selection: editorPrefBinding(\.glassStyle)) {
                    ForEach(MarsGlassStyle.allCases) { gs in
                        Text(gs.displayName).tag(gs)
                    }
                }
                .pickerStyle(.segmented)

                Text(workspace.settings.glassStyle.subtitle + ". Automatically adapts when macOS Reduce Transparency is enabled.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Cursor Style & Visual Typing Effects") {
                Toggle("Enable visual typing & cursor effects (120Hz ProMotion, 0% idle CPU)", isOn: editorPrefBinding(\.typingEffectsEnabled))

                // Interactive Live Cursor FX Playground
                VStack(alignment: .leading, spacing: 8) {
                    CursorFXInteractivePreview(
                        theme: theme,
                        settings: workspace.settings,
                        triggerToken: fxPreviewTriggerToken,
                        triggerKind: fxPreviewTriggerKind,
                        compact: false
                    )
                    .frame(height: 62)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.9)
                    )

                    HStack(spacing: 8) {
                        Text("Click anywhere on the preview lines to glide, or trigger:")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        GlassEffectContainer(spacing: 6) {
                            HStack(spacing: 6) {
                                Button("Type FX") {
                                    fxPreviewTriggerKind = .typeStep
                                    fxPreviewTriggerToken &+= 1
                                }
                                .buttonStyle(.glass)
                                .controlSize(.small)

                                Button("Jump Ping") {
                                    fxPreviewTriggerKind = .longJump
                                    fxPreviewTriggerToken &+= 1
                                }
                                .buttonStyle(.glass)
                                .controlSize(.small)

                                Button("Newline") {
                                    fxPreviewTriggerKind = .newlineSweep
                                    fxPreviewTriggerToken &+= 1
                                }
                                .buttonStyle(.glass)
                                .controlSize(.small)
                            }
                        }
                    }
                }
                .padding(.vertical, 2)

                Picker("Cursor Shape", selection: editorPrefBinding(\.cursorStyle)) {
                    ForEach(MarsCursorStyle.allCases) { style in
                        Text(style.shortLabel).tag(style)
                    }
                }
                .pickerStyle(.segmented)

                Picker("Cursor Animation", selection: editorPrefBinding(\.cursorBlinkMode)) {
                    ForEach(MarsCursorBlinkMode.allCases) { bm in
                        Text(bm.displayName).tag(bm)
                    }
                }
                .pickerStyle(.segmented)

                Picker("Caret Glow Halo", selection: editorPrefBinding(\.cursorGlowIntensity)) {
                    ForEach(MarsCursorGlowIntensity.allCases) { glow in
                        Text(glow.displayName).tag(glow)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(!workspace.settings.typingEffectsEnabled)

                Picker("Motion Trail Style", selection: editorPrefBinding(\.cursorTrailStyle)) {
                    ForEach(MarsCursorTrailStyle.allCases) { trail in
                        Label(trail.shortLabel, systemImage: trail.symbolName).tag(trail)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(!workspace.settings.typingEffectsEnabled || !workspace.settings.smoothCursorEnabled || !workspace.settings.cursorTrailEnabled)

                Picker("Keystroke Particle Style", selection: editorPrefBinding(\.keystrokeFXStyle)) {
                    ForEach(MarsKeystrokeFXStyle.allCases) { fx in
                        Label(fx.shortLabel, systemImage: fx.symbolName).tag(fx)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(!workspace.settings.typingEffectsEnabled || !workspace.settings.keystrokeGlowEnabled)

                Toggle("Smooth gliding cursor interpolation & velocity stretch", isOn: editorPrefBinding(\.smoothCursorEnabled))
                    .disabled(!workspace.settings.typingEffectsEnabled)
                Toggle("Cursor motion trail during movement", isOn: editorPrefBinding(\.cursorTrailEnabled))
                    .disabled(!workspace.settings.typingEffectsEnabled || !workspace.settings.smoothCursorEnabled)
                Toggle("Keystroke glow, particle burst, delete & newline sweep", isOn: editorPrefBinding(\.keystrokeGlowEnabled))
                    .disabled(!workspace.settings.typingEffectsEnabled)
                Toggle("Active line accent glow bar", isOn: editorPrefBinding(\.activeLineGlowEnabled))
                    .disabled(!workspace.settings.typingEffectsEnabled)
                Toggle("Sonar ping ring on long cursor jumps, Go to Line & Find", isOn: editorPrefBinding(\.cursorJumpPingEnabled))
                    .disabled(!workspace.settings.typingEffectsEnabled)
                Toggle("Syntax-reactive caret tint (adapts to opcode, $reg, label & string)", isOn: editorPrefBinding(\.syntaxAdaptiveCaretEnabled))
                    .disabled(!workspace.settings.typingEffectsEnabled)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - 3. Editor Tab

    private var editorTab: some View {
        Form {
            Section("Code Intelligence & Suggestions Mode") {
                Picker("Suggestions Mode", selection: editorPrefBinding(\.suggestionMode, rerunLiveAnalysis: true)) {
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

                Toggle("Show instruction / syntax suggestion popup while typing", isOn: editorPrefBinding(\.popupInstructionGuidance))
                Stepper("Minimum prefix length: \(workspace.settings.popupPrefixLength) character(s)", value: editorPrefBinding(\.popupPrefixLength), in: 1...3)
                    .disabled(!workspace.settings.popupInstructionGuidance)
            }

            Section("Files & Editing") {
                Toggle("Auto-save saved files automatically while editing", isOn: editorPrefBinding(\.autoSaveEnabled))
                Stepper("Tab Size: \(workspace.settings.editorTabSize) spaces", value: editorPrefBinding(\.editorTabSize), in: 1...16)
                Toggle("Display line numbers in gutter", isOn: editorPrefBinding(\.showLineNumbers))
                Toggle("Highlight current line", isOn: editorPrefBinding(\.highlightCurrentLine))
                Toggle("Auto-indent on new line", isOn: editorPrefBinding(\.autoIndent))
            }

            Section("Maintenance") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Reset Settings to Defaults")
                            .font(.callout.weight(.medium))
                        Text("Restore all editor, assembler, execution, font, and scale settings to factory values.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Reset Settings to Defaults…", role: .destructive) {
                        showResetDefaultsConfirm = true
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - 4. Assembler Tab

    private var assemblerTab: some View {
        let trimmedPath = exceptionHandlerPathDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let exceptionPathMissing = workspace.settings.exceptionHandlerEnabled && trimmedPath.isEmpty
        let exceptionFileMissing = workspace.settings.exceptionHandlerEnabled && !trimmedPath.isEmpty && !FileManager.default.fileExists(atPath: trimmedPath)

        return Form {
            Section("Assembly Behavior") {
                labeledToggle(
                    "Permit extended (pseudo) instructions and formats",
                    caption: "Allows convenient MIPS pseudo-instructions like li, la, move, blt, and bgt alongside native hardware ops.",
                    isOn: backendBinding(\.extendedAssembler)
                )
                labeledToggle(
                    "Initialize Program Counter to global 'main' if defined",
                    caption: "Starts execution at .globl main instead of the first instruction in .text.",
                    isOn: backendBinding(\.startAtMain)
                )
                labeledToggle(
                    "Assembler warnings are considered errors",
                    caption: "Stops assembly whenever a warning occurs so subtle issues cannot slip into execution.",
                    isOn: backendBinding(\.warningsAreErrors)
                )
                labeledToggle(
                    "Assemble all files in directory",
                    caption: "Links and assembles every .asm/.s file in the active file's folder together for multi-file projects.",
                    isOn: backendBinding(\.assembleAll)
                )
                labeledToggle(
                    "Assemble file upon opening",
                    caption: "Automatically compiles any MIPS file immediately when you open it.",
                    isOn: backendBinding(\.assembleOnOpen)
                )
            }

            Section("Exception Handler") {
                labeledToggle(
                    "Include exception handler file in all assembly operations",
                    caption: "Prepends your custom .ktext/.kdata trap handler at 0x80000180 during every assembly.",
                    isOn: backendBinding(\.exceptionHandlerEnabled)
                )

                HStack(spacing: 8) {
                    TextField("Path to MIPS exception handler (.asm / .s)", text: $exceptionHandlerPathDraft)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .focused($exceptionPathFocused)
                        .disabled(!workspace.settings.exceptionHandlerEnabled)
                        .onSubmit {
                            commitExceptionHandlerPath()
                        }
                        .onChange(of: exceptionPathFocused) { _, focused in
                            if !focused {
                                commitExceptionHandlerPath()
                            }
                        }

                    Button("Browse…") {
                        Task { @MainActor in
                            let panel = NSOpenPanel()
                            panel.allowsMultipleSelection = false
                            panel.canChooseDirectories = false
                            panel.title = "Choose MIPS Exception Handler"
                            let asmTypes = [
                                UTType(filenameExtension: "asm"),
                                UTType(filenameExtension: "s")
                            ].compactMap { $0 }
                            if !asmTypes.isEmpty {
                                panel.allowedContentTypes = asmTypes
                                panel.allowsOtherFileTypes = true
                            }
                            if let win = NSApp.keyWindow {
                                let resp = await panel.beginSheetModal(for: win)
                                if resp == .OK, let url = panel.url {
                                    exceptionHandlerPathDraft = url.path
                                    commitExceptionHandlerPath()
                                }
                            } else {
                                let resp = await panel.begin()
                                if resp == .OK, let url = panel.url {
                                    exceptionHandlerPathDraft = url.path
                                    commitExceptionHandlerPath()
                                }
                            }
                        }
                    }
                    .disabled(!workspace.settings.exceptionHandlerEnabled)
                }

                if exceptionPathMissing {
                    Label("Select an exception handler file (.asm or .s) or disable the option above before assembling.", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else if exceptionFileMissing {
                    Label("File not found at \"\(trimmedPath)\". Verify the path or click Browse… to pick an existing file.", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func commitExceptionHandlerPath() {
        let trimmed = exceptionHandlerPathDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        exceptionHandlerPathDraft = trimmed
        if workspace.settings.exceptionHandlerPath != trimmed {
            workspace.settings.exceptionHandlerPath = trimmed
            workspace.syncBackendSettings()
        }
    }

    // MARK: - 5. Execution Tab

    private var executionTab: some View {
        Form {
            Section("Simulator Options") {
                labeledToggle(
                    "Delayed branching (simulate MIPS branch delay slot)",
                    caption: "Executes the instruction immediately after a branch or jump before transferring control, matching pipelined MIPS hardware.",
                    isOn: backendBinding(\.delayedBranching)
                )
                .disabled(workspace.executionState.running)

                labeledToggle(
                    "Self-modifying code (allow writes/branches in text segment)",
                    caption: "Permits stores into .text memory and inline machine-code edits in the Execute view.",
                    isOn: backendBinding(\.selfModifyingCode)
                )

                labeledToggle(
                    "Program arguments provided to MIPS program ($a0/$a1)",
                    caption: "Shows the Program Arguments bar in Execute view and passes argc in $a0 and argv pointer in $a1.",
                    isOn: backendBinding(\.programArguments)
                )

                labeledToggle(
                    "Popup dialog for input syscalls (5, 6, 7, 8, 12)",
                    caption: "Prompts for read_int/float/double/string/char in a modal dialog instead of inline inside the Run I/O console.",
                    isOn: backendBinding(\.popupSyscallInput)
                )
            }

            Section("Execute Display & Highlighting") {
                labeledToggle(
                    "Show Labels window (symbol table) in Execute view",
                    caption: "Displays all assembled .text and .data labels alongside their resolved addresses.",
                    isOn: backendBinding(\.labelWindowVisibility)
                )

                labeledToggle(
                    "Display memory addresses in hexadecimal",
                    caption: "Shows addresses such as 0x10010000 in hex instead of unsigned decimal.",
                    isOn: backendBinding(\.displayAddressesInHex)
                )

                labeledToggle(
                    "Display memory and register values in hexadecimal",
                    caption: "Shows register contents and data segment words in 32-bit hex instead of signed decimal.",
                    isOn: backendBinding(\.displayValuesInHex)
                )

                labeledToggle(
                    "Highlight modified cells in Data Segment",
                    caption: "Highlights and auto-scrolls to memory words modified during stepping.",
                    isOn: backendBinding(\.dataSegmentHighlighting)
                )

                labeledToggle(
                    "Highlight modified registers in Registers Inspector",
                    caption: "Marks registers whose values changed on the most recent executed instruction.",
                    isOn: backendBinding(\.registersHighlighting)
                )
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - 6. Memory Map Tab

    private var memoryConfigTab: some View {
        let activeConfig = workspace.memoryConfigurations.first(where: { $0.id == workspace.settings.memoryConfiguration })
            ?? workspace.memoryConfigurations.first

        return Form {
            Section {
                Picker("Configuration", selection: backendBinding(\.memoryConfiguration)) {
                    ForEach(workspace.memoryConfigurations) { cfg in
                        Text(cfg.name).tag(cfg.id)
                    }
                }
                .pickerStyle(.radioGroup)
                .disabled(workspace.executionState.running)

                if workspace.executionState.running {
                    Label("Stop execution before switching memory configurations.", systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Simulated MIPS Memory Configuration")
            } footer: {
                Text("Switching memory configurations updates segment base addresses and requires re-assembling your program.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let cfg = activeConfig {
                Section("Segment Base & Limit Addresses (\(cfg.name))") {
                    ForEach(cfg.items) { item in
                        HStack {
                            Text(item.name)
                                .font(.callout)
                            Spacer()
                            Text(MarsFormat.hex32(item.address))
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                                .foregroundStyle(theme.accentColor)
                                .textSelection(.enabled)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Helpers

    private func labeledToggle(_ title: String, caption: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .help(caption)
    }

    private func editorPrefBinding<T>(
        _ keyPath: WritableKeyPath<MarsSettingsModel, T>,
        rerunLiveAnalysis: Bool = false
    ) -> Binding<T> {
        Binding(
            get: { workspace.settings[keyPath: keyPath] },
            set: { newValue in
                workspace.settings[keyPath: keyPath] = newValue
                workspace.saveEditorPreferences(rerunLiveAnalysis: rerunLiveAnalysis)
                if keyPath == \MarsSettingsModel.cursorTrailStyle || keyPath == \MarsSettingsModel.cursorStyle {
                    fxPreviewTriggerKind = .longJump
                    fxPreviewTriggerToken &+= 1
                } else if keyPath == \MarsSettingsModel.keystrokeFXStyle {
                    fxPreviewTriggerKind = .typeStep
                    fxPreviewTriggerToken &+= 1
                }
            }
        )
    }

    private func backendBinding<T>(_ keyPath: WritableKeyPath<MarsSettingsModel, T>) -> Binding<T> {
        Binding(
            get: { workspace.settings[keyPath: keyPath] },
            set: { newValue in
                workspace.settings[keyPath: keyPath] = newValue
                workspace.syncBackendSettings()
            }
        )
    }
}

// MARK: - Categorized Theme Color Role Row

private struct ThemeColorRoleRow: View {
    let role: MarsThemeColorRole
    let hex: UInt32
    let onUpdate: (UInt32) -> Void

    @ViewState private var hexDraft: String
    @ViewState private var isInvalid: Bool = false
    @FocusState private var isFocused: Bool

    init(role: MarsThemeColorRole, hex: UInt32, onUpdate: @escaping (UInt32) -> Void) {
        self.role = role
        self.hex = hex
        self.onUpdate = onUpdate
        _hexDraft = ViewState(initialValue: MarsTheme.hexString(hex))
    }

    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color(hex: hex))
                .frame(width: 14, height: 14)
                .overlay(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.75)
                )

            Text(role.label)
                .font(.system(size: 12.5))
                .foregroundStyle(.primary)

            Spacer()

            ColorPicker(
                "",
                selection: Binding(
                    get: { Color(hex: hex) },
                    set: { newColor in
                        if let converted = newColor.toHexUInt32(), converted != hex {
                            hexDraft = MarsTheme.hexString(converted)
                            isInvalid = false
                            onUpdate(converted)
                        }
                    }
                ),
                supportsOpacity: false
            )
            .labelsHidden()
            .frame(width: 34)

            TextField("#000000", text: $hexDraft)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11.5, design: .monospaced))
                .frame(width: 82)
                .focused($isFocused)
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(isInvalid ? Color.red.opacity(0.85) : Color.clear, lineWidth: 1.2)
                )
                .onSubmit {
                    commitHexDraft()
                }
                .onChange(of: isFocused) { _, focused in
                    if !focused {
                        commitHexDraft()
                    }
                }
                .onChange(of: hex) { _, newHex in
                    let formatted = MarsTheme.hexString(newHex)
                    if hexDraft != formatted {
                        hexDraft = formatted
                        isInvalid = false
                    }
                }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private func commitHexDraft() {
        if let parsed = MarsTheme.parseHexColor(hexDraft) {
            isInvalid = false
            hexDraft = MarsTheme.hexString(parsed)
            if parsed != hex {
                onUpdate(parsed)
            }
        } else {
            isInvalid = true
            // Revert to valid current hex on blur if malformed
            if !isFocused {
                hexDraft = MarsTheme.hexString(hex)
                isInvalid = false
            }
        }
    }
}
