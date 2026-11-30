import SwiftUI
import AppKit

// MARK: - Proportional Vertical Split View (Editor ~74% / Console ~26% instead of 50/50!)

struct ProportionalVSplitView<Top: View, Bottom: View>: NSViewControllerRepresentable {
    let showBottom: Bool
    let initialTopFraction: CGFloat
    let top: Top
    let bottom: Bottom

    init(showBottom: Bool, initialTopFraction: CGFloat = 0.74, @ViewBuilder top: () -> Top, @ViewBuilder bottom: () -> Bottom) {
        self.showBottom = showBottom
        self.initialTopFraction = initialTopFraction
        self.top = top()
        self.bottom = bottom()
    }

    func makeNSViewController(context: Context) -> SplitController<Top, Bottom> {
        SplitController(top: top, bottom: bottom, showBottom: showBottom, initialTopFraction: initialTopFraction)
    }

    func updateNSViewController(_ vc: SplitController<Top, Bottom>, context: Context) {
        vc.update(top: top, bottom: bottom, showBottom: showBottom)
    }

    final class SplitController<T: View, B: View>: NSSplitViewController {
        private let topHost: NSHostingController<T>
        private let bottomHost: NSHostingController<B>
        private let bottomItem: NSSplitViewItem
        private let initialFraction: CGFloat
        private var didApplyInitialSplit = false

        init(top: T, bottom: B, showBottom: Bool, initialTopFraction: CGFloat) {
            self.topHost = NSHostingController(rootView: top)
            self.bottomHost = NSHostingController(rootView: bottom)
            self.bottomItem = NSSplitViewItem(viewController: bottomHost)
            self.initialFraction = initialTopFraction
            super.init(nibName: nil, bundle: nil)

            splitView.isVertical = false
            splitView.dividerStyle = .thin

            let topItem = NSSplitViewItem(viewController: topHost)
            topItem.minimumThickness = 220
            topItem.holdingPriority = .defaultLow

            bottomItem.minimumThickness = 135
            bottomItem.holdingPriority = .defaultHigh
            bottomItem.isCollapsed = !showBottom

            addSplitViewItem(topItem)
            addSplitViewItem(bottomItem)
        }

        required init?(coder: NSCoder) { fatalError() }

        override func viewDidLayout() {
            super.viewDidLayout()
            if !didApplyInitialSplit && splitView.bounds.height > 300 && !bottomItem.isCollapsed {
                didApplyInitialSplit = true
                let targetY = (splitView.bounds.height * initialFraction).rounded()
                splitView.setPosition(targetY, ofDividerAt: 0)
            }
        }

        func update(top: T, bottom: B, showBottom: Bool) {
            topHost.rootView = top
            bottomHost.rootView = bottom
            if bottomItem.isCollapsed == showBottom {
                bottomItem.isCollapsed = !showBottom
                if showBottom && splitView.bounds.height > 300 {
                    let targetY = (splitView.bounds.height * initialFraction).rounded()
                    splitView.setPosition(targetY, ofDividerAt: 0)
                }
            }
        }
    }
}

// MARK: - Main Workspace Window View

public struct MainWorkspaceView: View {
    @Bindable var workspace: MarsWorkspace
    @Environment(\.openWindow) private var openWindow
    @ViewState private var columnVisibility: NavigationSplitViewVisibility = .all

    private var theme: MarsTheme { workspace.activeTheme }
    private var s: CGFloat { workspace.uiScale }

    public var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView(workspace: workspace)
        } detail: {
            VStack(spacing: 0) {
                if let backendErr = workspace.backendError {
                    backendErrorBanner(backendErr)
                }

                ProportionalVSplitView(showBottom: workspace.showConsole, initialTopFraction: 0.74) {
                    Group {
                        if workspace.mode == .edit {
                            MipsEditorPaneView(workspace: workspace)
                        } else {
                            ExecuteWorkspaceView(workspace: workspace)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } bottom: {
                    ConsoleDrawerView(workspace: workspace)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                Divider()
                bottomStatusBar
            }
            .background(theme.canvasColor)
        }
        .inspector(isPresented: $workspace.showInspector) {
            RegistersInspectorView(workspace: workspace)
                .inspectorColumnWidth(
                    min: max(225, 240 * s),
                    ideal: max(265, 280 * s),
                    max: max(350, 410 * s)
                )
        }
        .navigationTitle(workspace.activeDocument?.displayName ?? "MARS")
        .navigationSubtitle(workspace.mode == .edit ? "\(theme.name) • \(workspace.settings.suggestionMode.shortLabel)" : "Execute • \(workspace.statusHeadline)")
        .preferredColorScheme(.dark)
        .tint(theme.accentColor)
        .overlay {
            if workspace.showOnboardingTour {
                OnboardingTourOverlay(workspace: workspace)
                    .transition(.opacity)
                    .zIndex(100)
            }
        }
        .animation(.easeOut(duration: 0.22), value: workspace.showOnboardingTour)
        .toolbar {
            // Leading: Mode Switcher (Edit / Execute)
            ToolbarItem(placement: .navigation) {
                Picker("Mode", selection: $workspace.mode) {
                    Label("Edit", systemImage: "pencil.line").tag(WorkspaceMode.edit)
                    Label("Execute", systemImage: "cpu").tag(WorkspaceMode.execute)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 148)
                .help("Switch between Edit (⌘1) and Execute (⌘2)")
            }

            ToolbarSpacer(.fixed)

            // Center / Principal: Assemble & Execution Transport Cluster (Liquid Glass!)
            ToolbarItemGroup(placement: .principal) {
                Button {
                    Task { await workspace.assembleActiveDocument() }
                } label: {
                    Label("Assemble", systemImage: "hammer.fill")
                }
                .help("Assemble Current File (F3 / ⌘B)")
                .accessibilityLabel("Assemble Program")
                .disabled(!workspace.backendReady || workspace.activeDocument == nil || workspace.executionState.running)

                Button {
                    Task { await workspace.runProgram() }
                } label: {
                    Label("Run", systemImage: "play.fill")
                }
                .help("Run Program (F5 / ⌘R)")
                .accessibilityLabel("Run Program")
                .disabled(!workspace.canRunOrStep)

                Button {
                    Task { await workspace.pauseExecution() }
                } label: {
                    Label("Pause", systemImage: "pause.fill")
                }
                .help("Pause Execution (F9)")
                .accessibilityLabel("Pause Execution")
                .disabled(!workspace.executionState.running)

                Button {
                    Task { await workspace.stepForward() }
                } label: {
                    Label("Step", systemImage: "arrow.forward.to.line")
                }
                .help("Step Forward One Instruction (F7 / ⌘')")
                .accessibilityLabel("Step Forward")
                .disabled(!workspace.canRunOrStep)

                Button {
                    Task { await workspace.stepBackward() }
                } label: {
                    Label("Backstep", systemImage: "arrow.uturn.backward")
                }
                .help("Undo Last Instruction Step (F8 / ⇧⌘')")
                .accessibilityLabel("Step Backward")
                .disabled(!workspace.executionState.assembled || workspace.executionState.running || !workspace.executionState.canBackstep)

                Button {
                    Task { await workspace.stopExecution() }
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                }
                .help("Stop Execution (F11 / ⌘.)")
                .accessibilityLabel("Stop Execution")
                .disabled(!workspace.hasPendingStop)

                Button {
                    Task { await workspace.resetSimulator() }
                } label: {
                    Label("Reset", systemImage: "arrow.counterclockwise")
                }
                .help("Reset Memory and Registers (F12 / ⇧⌘R)")
                .accessibilityLabel("Reset Simulator")
                .disabled(!workspace.executionState.assembled || workspace.executionState.running)
            }

            ToolbarSpacer(.fixed)

            // Clear UI Scale Button + Theme/Cursor/FX Quick Popover + Run Speed
            ToolbarItemGroup(placement: .automatic) {
                Button {
                    workspace.showScalePopover.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "textformat.size")
                        Text(workspace.uiScalePercentText)
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    }
                    .padding(.horizontal, 4)
                }
                .help("Scale Entire Interface & Pick Font (⌘+ / ⌘- / ⌘0)")
                .accessibilityLabel("UI Scale \(workspace.uiScalePercentText)")
                .popover(isPresented: $workspace.showScalePopover, arrowEdge: .bottom) {
                    scaleAndFontPopoverContent
                }

                Button {
                    workspace.showThemeFXPopover.toggle()
                } label: {
                    Label("Themes & Typing FX", systemImage: "paintpalette.fill")
                }
                .help("Dark Themes, Cursor Style, Typing FX, Smart IDE & Auto-Save")
                .accessibilityLabel("Themes and Typing Effects")
                .popover(isPresented: $workspace.showThemeFXPopover, arrowEdge: .bottom) {
                    themeAndFXPopoverContent
                }

                Button {
                    workspace.showSpeedPopover.toggle()
                } label: {
                    Label(MarsRunSpeed.label(for: workspace.runSpeedIndex), systemImage: "gauge.with.dots.needle.67percent")
                }
                .help("Run Speed: \(MarsRunSpeed.label(for: workspace.runSpeedIndex))")
                .accessibilityLabel("Simulation Run Speed")
                .popover(isPresented: $workspace.showSpeedPopover, arrowEdge: .bottom) {
                    runSpeedPopoverContent
                }
            }

            ToolbarSpacer(.fixed)

            // Trailing Utilities Cluster
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    Task { await workspace.prepareDumpMemory() }
                } label: {
                    Label("Dump Memory", systemImage: "square.and.arrow.down")
                }
                .help("Dump Memory to File (⌘D)")
                .accessibilityLabel("Dump Memory")
                .disabled(!workspace.executionState.assembled || workspace.executionState.running)

                Menu {
                    Section("Native Liquid Glass Tools") {
                        ForEach(NativeToolKind.allCases) { tool in
                            Button {
                                workspace.activeNativeTool = tool
                                openWindow(id: "mars-tools")
                            } label: {
                                Label(tool.rawValue, systemImage: tool.symbolName)
                            }
                        }
                    }
                    if !workspace.classicTools.isEmpty {
                        Section("Classic MARS Tools") {
                            ForEach(workspace.classicTools) { tool in
                                Button(tool.name) {
                                    workspace.launchClassicTool(tool.className)
                                }
                            }
                        }
                    }
                } label: {
                    Label("Tools", systemImage: "wrench.and.screwdriver")
                }
                .help("Open MIPS Hardware Simulators & Tools")
                .accessibilityLabel("MARS Tools")

                Button {
                    openWindow(id: "mars-help")
                } label: {
                    Label("Reference", systemImage: "book")
                }
                .help("MIPS & MARS Help Reference (F1 / ⌘?)")
                .accessibilityLabel("MIPS Help Reference")

                Button {
                    workspace.showConsole.toggle()
                } label: {
                    Label("Console", systemImage: "rectangle.bottomthird.inset.filled")
                }
                .help("Toggle Console Drawer (⇧⌘Y)")
                .accessibilityLabel("Toggle Console")

                Button {
                    workspace.showInspector.toggle()
                } label: {
                    Label("Registers", systemImage: "sidebar.right")
                }
                .help("Toggle Registers Inspector (⌥⌘I)")
                .accessibilityLabel("Toggle Registers Inspector")
            }
        }
        // MARK: Native Liquid Glass Sheets
        .sheet(isPresented: $workspace.showDumpMemorySheet) {
            DumpMemorySheetView(workspace: workspace)
                .preferredColorScheme(.dark)
                .tint(theme.accentColor)
        }
        .sheet(isPresented: $workspace.showTemplateSheet) {
            TemplateChooserSheet(workspace: workspace)
                .preferredColorScheme(.dark)
                .tint(theme.accentColor)
        }
        .sheet(isPresented: $workspace.showGoToLineSheet) {
            GoToLineSheet(workspace: workspace)
                .preferredColorScheme(.dark)
                .tint(theme.accentColor)
        }
        .sheet(isPresented: $workspace.showAboutSheet) {
            AboutMarsSheet(version: workspace.backendVersion)
                .preferredColorScheme(.dark)
                .tint(theme.accentColor)
        }
        .sheet(item: $workspace.popupInputRequest) { req in
            SyscallPopupInputSheet(request: req) { val, cancelled in
                workspace.submitInput(requestId: req.requestId, value: val, cancelled: cancelled)
            }
            .preferredColorScheme(.dark)
            .tint(theme.accentColor)
        }
        .sheet(item: $workspace.activeDialogRequest) { req in
            SyscallDialogSheet(request: req) { val, cancelled, btn in
                workspace.submitDialog(requestId: req.requestId, value: val, cancelled: cancelled, buttonIndex: btn)
            }
            .preferredColorScheme(.dark)
            .tint(theme.accentColor)
        }
    }

    // MARK: - Scale & Font Quick Popover

    private var scaleAndFontPopoverContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("UI Scale & Font", systemImage: "textformat.size")
                    .font(.headline)
                Spacer()
                Text(workspace.uiScalePercentText)
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundStyle(theme.accentColor)
            }

            HStack(spacing: 6) {
                Button { workspace.zoomOut() } label: { Image(systemName: "minus") }
                    .buttonStyle(.bordered)
                Slider(
                    value: Binding(
                        get: { workspace.settings.uiScale },
                        set: { workspace.setUIScale($0) }
                    ),
                    in: 0.85...1.50,
                    step: 0.05
                )
                Button { workspace.zoomIn() } label: { Image(systemName: "plus") }
                    .buttonStyle(.bordered)
            }

            HStack(spacing: 4) {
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
            .frame(maxWidth: .infinity)

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Code & Inspector Font")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Picker("Font Family", selection: Binding(
                    get: { workspace.settings.editorFontFamily },
                    set: { workspace.settings.editorFontFamily = $0; workspace.syncBackendSettings() }
                )) {
                    ForEach(MarsFonts.availableMonospaceFamilies, id: \.self) { fam in
                        Text(fam)
                            .font(MarsFonts.swiftUIMonoFont(family: fam, size: 12.5))
                            .tag(fam)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity)
            }

            HStack {
                Text("Base Font: \(String(format: "%.1f pt", workspace.settings.editorFontSize))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Reset 100%") { workspace.resetZoom() }
                    .controlSize(.small)
            }
        }
        .padding(16)
        .frame(width: 372)
        .preferredColorScheme(.dark)
        .tint(theme.accentColor)
    }

    // MARK: - Dark Themes, Cursor & Typing FX Quick Popover

    private var themeAndFXPopoverContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Dark Themes & Typing FX", systemImage: "paintpalette.fill")
                    .font(.headline)
                Spacer()
            }

            // 7 All-Dark Theme Swatches
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 6) {
                ForEach(MarsTheme.all) { t in
                    let sel = (workspace.settings.themeId == t.id)
                    Button {
                        workspace.settings.themeId = t.id
                        workspace.syncBackendSettings()
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(t.accentColor)
                                .frame(width: 9, height: 9)
                            Text(t.name)
                                .font(.system(size: 11.5, weight: sel ? .semibold : .regular))
                                .lineLimit(1)
                            Spacer(minLength: 2)
                            if sel {
                                Image(systemName: "checkmark")
                                    .font(.caption2.bold())
                                    .foregroundStyle(t.accentColor)
                            }
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(t.canvasColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(sel ? t.accentColor : Color.white.opacity(0.12), lineWidth: sel ? 1.5 : 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            // Cursor Style Picker (compact labels so segmented control fits cleanly!)
            VStack(alignment: .leading, spacing: 6) {
                Text("Cursor Style")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Picker("Cursor", selection: Binding(
                    get: { workspace.settings.cursorStyle },
                    set: { workspace.settings.cursorStyle = $0; workspace.syncBackendSettings() }
                )) {
                    ForEach(MarsCursorStyle.allCases) { style in
                        Text(style.shortLabel).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: .infinity)
            }

            // Individual Typing FX Toggles (aligned 2-column grid)
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Typing & Cursor Effects", isOn: settingsBinding(\.typingEffectsEnabled))
                    .font(.callout.weight(.medium))

                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), alignment: .leading),
                        GridItem(.flexible(), alignment: .leading)
                    ],
                    spacing: 6
                ) {
                    Toggle("Smooth Cursor", isOn: settingsBinding(\.smoothCursorEnabled))
                    Toggle("Comet Trail", isOn: settingsBinding(\.cursorTrailEnabled))
                    Toggle("Keystroke Glow", isOn: settingsBinding(\.keystrokeGlowEnabled))
                    Toggle("Active Line Glow", isOn: settingsBinding(\.activeLineGlowEnabled))
                }
                .font(.caption)
                .disabled(!workspace.settings.typingEffectsEnabled)
            }

            Divider()

            // Suggestions Mode & Auto-Save quick toggles
            HStack {
                Text("Suggestions")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("Suggestions", selection: Binding(
                    get: { workspace.settings.suggestionMode },
                    set: { workspace.settings.suggestionMode = $0; workspace.syncBackendSettings() }
                )) {
                    ForEach(MipsSuggestionMode.allCases) { m in
                        Text(m.shortLabel).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }

            Toggle("Auto-Save Files Automatically", isOn: settingsBinding(\.autoSaveEnabled))
                .font(.callout)
        }
        .padding(16)
        .frame(width: 364)
        .preferredColorScheme(.dark)
        .tint(theme.accentColor)
    }

    // MARK: - Run Speed Popover

    private var runSpeedPopoverContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Execution Run Speed", systemImage: "gauge.with.dots.needle.67percent")
                    .font(.headline)
                Spacer()
                Text(MarsRunSpeed.label(for: workspace.runSpeedIndex))
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.accentColor)
            }

            Slider(
                value: Binding(
                    get: { Double(workspace.runSpeedIndex) },
                    set: { workspace.updateRunSpeed(Int($0.rounded())) }
                ),
                in: 0...Double(MarsRunSpeed.maxIndex),
                step: 1
            )

            HStack {
                Text("0.05 inst/s")
                Spacer()
                Text("30 inst/s")
                Spacer()
                Text("Max (Unlimited)")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)

            Text("At 30 inst/sec or slower, registers, memory, and tools animate live on every instruction.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(width: 300)
        .preferredColorScheme(.dark)
        .tint(theme.accentColor)
    }

    private func backendErrorBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
            Text(message)
                .font(workspace.uiFont(12.5))
                .lineLimit(2)
            Spacer()
            Button("Retry Backend") {
                workspace.bootBackend()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.red.opacity(0.16))
    }

    private var bottomStatusBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Circle()
                    .fill(workspace.backendReady ? workspace.statusBadgeColor : .red)
                    .frame(width: 7, height: 7)
                Text(workspace.backendReady ? workspace.statusHeadline : "Engine Offline")
                    .font(workspace.uiFont(11.5, weight: .medium))
            }

            if workspace.settings.suggestionMode == .smart {
                let errCount = workspace.liveDiagnostics.filter { $0.severity == .error }.count
                let warnCount = workspace.liveDiagnostics.filter { $0.severity == .warning }.count
                let hintCount = workspace.liveDiagnostics.filter { $0.severity == .hint }.count
                Divider().frame(height: 12)
                HStack(spacing: 6) {
                    Label("\(errCount)", systemImage: "xmark.octagon.fill")
                        .foregroundStyle(errCount > 0 ? .red : .secondary)
                    Label("\(warnCount)", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(warnCount > 0 ? .orange : .secondary)
                    if hintCount > 0 {
                        Label("\(hintCount)", systemImage: "lightbulb.fill")
                            .foregroundStyle(.cyan)
                    }
                }
                .font(workspace.uiFont(11))
            }

            if workspace.executionState.assembled {
                Divider().frame(height: 12)
                Text("PC \(MarsFormat.hex32(workspace.executionState.pc))")
                    .font(workspace.monoFont(11))
                    .foregroundStyle(.secondary)

                Text("Executed: \(workspace.executionState.telemetry.totalInstructions)")
                    .font(workspace.monoFont(11))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if !workspace.autoSaveStatusText.isEmpty {
                Label(workspace.autoSaveStatusText, systemImage: "checkmark.icloud")
                    .font(workspace.uiFont(11))
                    .foregroundStyle(.green)
            } else if workspace.settings.autoSaveEnabled {
                Text("Auto-Save On")
                    .font(workspace.uiFont(10.5))
                    .foregroundStyle(.tertiary)
            }

            Divider().frame(height: 12)
            Text("Mem: \(workspace.executionState.memoryMap.name)")
                .font(workspace.uiFont(11))
                .foregroundStyle(.secondary)

            if let doc = workspace.activeDocument, workspace.mode == .edit {
                Divider().frame(height: 12)
                Text("Ln \(doc.cursorLine), Col \(doc.cursorColumn)")
                    .font(workspace.monoFont(11))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 5)
        .background(theme.surfaceColor)
    }

    private func settingsBinding(_ kp: WritableKeyPath<MarsSettingsModel, Bool>) -> Binding<Bool> {
        Binding(
            get: { workspace.settings[keyPath: kp] },
            set: { val in
                workspace.settings[keyPath: kp] = val
                workspace.syncBackendSettings()
            }
        )
    }
}
