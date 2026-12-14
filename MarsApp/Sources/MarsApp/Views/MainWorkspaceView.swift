import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Proportional Vertical Split View (Persistent Console Height & Zero Invalidation Storms)

struct ProportionalVSplitView<Top: View, Bottom: View>: NSViewControllerRepresentable {
    let showBottom: Bool
    let uiScale: CGFloat
    let initialTopFraction: CGFloat
    let top: () -> Top
    let bottom: () -> Bottom

    init(
        showBottom: Bool,
        uiScale: CGFloat = 1.0,
        initialTopFraction: CGFloat = 0.74,
        @ViewBuilder top: @escaping () -> Top,
        @ViewBuilder bottom: @escaping () -> Bottom
    ) {
        self.showBottom = showBottom
        self.uiScale = uiScale
        self.initialTopFraction = initialTopFraction
        self.top = top
        self.bottom = bottom
    }

    func makeNSViewController(context: Context) -> SplitController<Top, Bottom> {
        SplitController(
            top: top(),
            bottom: bottom(),
            showBottom: showBottom,
            uiScale: uiScale,
            initialTopFraction: initialTopFraction
        )
    }

    func updateNSViewController(_ vc: SplitController<Top, Bottom>, context: Context) {
        vc.update(showBottom: showBottom, uiScale: uiScale)
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        nsViewController: SplitController<Top, Bottom>,
        context: Context
    ) -> CGSize? {
        let minHeight = nsViewController.minimumRequiredHeight
        let width: CGFloat
        if let proposedW = proposal.width {
            width = proposedW.isFinite ? max(0, proposedW) : .infinity
        } else {
            width = 600
        }
        let height: CGFloat
        if let proposedH = proposal.height {
            height = proposedH.isFinite ? max(proposedH, minHeight) : .infinity
        } else {
            height = max(420, minHeight)
        }
        return CGSize(width: width, height: height)
    }

    final class SplitController<T: View, B: View>: NSSplitViewController {
        private static var savedHeightKey: String { "mars.consoleDrawerHeight" }

        private let topHost: NSHostingController<T>
        private let bottomHost: NSHostingController<B>
        private let topItem: NSSplitViewItem
        private let bottomItem: NSSplitViewItem
        private let initialFraction: CGFloat
        private var didApplyInitialSplit = false
        private var isApplyingProgrammaticSplit = false

        var minimumRequiredHeight: CGFloat {
            if bottomItem.isCollapsed {
                return topItem.minimumThickness
            }
            return topItem.minimumThickness + splitView.dividerThickness + bottomItem.minimumThickness
        }

        init(top: T, bottom: B, showBottom: Bool, uiScale: CGFloat, initialTopFraction: CGFloat) {
            self.topHost = NSHostingController(rootView: top)
            self.bottomHost = NSHostingController(rootView: bottom)
            // Prevent hosted SwiftUI views from publishing width-0 minHeight Auto Layout constraints
            // (e.g. wrapping Text with fixedSize(vertical: true)) into the outer NavigationSplitView.
            self.topHost.sizingOptions = []
            self.bottomHost.sizingOptions = []
            self.topItem = NSSplitViewItem(viewController: topHost)
            self.bottomItem = NSSplitViewItem(viewController: bottomHost)
            self.initialFraction = initialTopFraction
            super.init(nibName: nil, bundle: nil)

            splitView.isVertical = false
            splitView.dividerStyle = .thin
            splitView.delegate = self

            topItem.minimumThickness = 220
            topItem.holdingPriority = .defaultLow

            bottomItem.minimumThickness = Self.scaledBottomMinThickness(for: uiScale)
            bottomItem.holdingPriority = .defaultHigh
            bottomItem.isCollapsed = !showBottom

            addSplitViewItem(topItem)
            addSplitViewItem(bottomItem)
        }

        required init?(coder: NSCoder) { fatalError() }

        private static func scaledBottomMinThickness(for scale: CGFloat) -> CGFloat {
            min(210, max(125, (135 * scale).rounded()))
        }

        private func targetDividerPosition(totalHeight: CGFloat) -> CGFloat {
            let minBottom = bottomItem.minimumThickness
            let maxBottom = max(minBottom, totalHeight - topItem.minimumThickness)
            let saved = UserDefaults.standard.double(forKey: Self.savedHeightKey)
            let desiredBottomHeight: CGFloat
            if saved >= 80 {
                desiredBottomHeight = min(maxBottom, max(minBottom, CGFloat(saved)))
            } else {
                desiredBottomHeight = min(maxBottom, max(minBottom, totalHeight * (1.0 - initialFraction)))
            }
            return (totalHeight - desiredBottomHeight).rounded()
        }

        private func applySplitPositionIfPossible() {
            let totalH = splitView.bounds.height
            guard totalH > 300, !bottomItem.isCollapsed else { return }
            isApplyingProgrammaticSplit = true
            let targetY = targetDividerPosition(totalHeight: totalH)
            splitView.setPosition(targetY, ofDividerAt: 0)
            isApplyingProgrammaticSplit = false
        }

        override func viewDidLayout() {
            super.viewDidLayout()
            if !didApplyInitialSplit && splitView.bounds.height > 300 && !bottomItem.isCollapsed {
                didApplyInitialSplit = true
                applySplitPositionIfPossible()
            }
        }

        override func splitViewDidResizeSubviews(_ notification: Notification) {
            super.splitViewDidResizeSubviews(notification)
            guard didApplyInitialSplit,
                  !isApplyingProgrammaticSplit,
                  !bottomItem.isCollapsed,
                  splitView.bounds.height > 300,
                  splitView.arrangedSubviews.count == 2 else { return }
            let bottomHeight = splitView.arrangedSubviews[1].frame.height
            if bottomHeight >= bottomItem.minimumThickness - 1 {
                UserDefaults.standard.set(Double(bottomHeight.rounded()), forKey: Self.savedHeightKey)
            }
        }

        func update(showBottom: Bool, uiScale: CGFloat) {
            let newMin = Self.scaledBottomMinThickness(for: uiScale)
            if abs(bottomItem.minimumThickness - newMin) > 0.5 {
                bottomItem.minimumThickness = newMin
            }
            if bottomItem.isCollapsed == showBottom {
                isApplyingProgrammaticSplit = true
                bottomItem.isCollapsed = !showBottom
                isApplyingProgrammaticSplit = false
                if showBottom {
                    didApplyInitialSplit = true
                    applySplitPositionIfPossible()
                }
            }
        }
    }
}

// MARK: - Dismissible Contextual CS40A Beginner MIPS Tip Banner

private struct BeginnerTipBannerView: View {
    @Bindable var workspace: MarsWorkspace
    let tip: MarsBeginnerTip
    @Environment(\.controlActiveState) private var controlActiveState

    private var theme: MarsTheme { workspace.activeTheme }

    private var accent: Color {
        switch tip {
        case .afterProgramRun: return .green
        case .cliffTermination, .breakpointPaused: return .orange
        case .assembleError, .runtimeException: return .red
        case .editorBasics, .readyToRun: return theme.accentColor
        }
    }

    private var accentProminentForeground: Color {
        controlActiveState == .inactive ? .primary : theme.accentButtonForegroundColor
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: tip.symbol)
                .foregroundStyle(accent)
                .help("\(tip.title) • \(workspace.activeBeginnerTipShowIndex) of \(workspace.beginnerTipsMaxShows)")
                .accessibilityLabel(tip.title)
            Text(tip.message)
                .font(workspace.uiFont(12))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            quickActionButtons
            turnOffTipsButton
            dismissButton
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .marsGlassBar(theme: theme, style: workspace.settings.glassStyle,
                      accentTint: accent, accentTintOpacity: 0.045, topSpecular: false)
        .overlay(alignment: .bottom) { Divider() }
    }

    private var turnOffTipsButton: some View {
        Button("Turn Off Tips") {
            workspace.disableBeginnerTips()
        }
        .buttonStyle(.plain)
        .font(workspace.uiFont(10.5, weight: .medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .help("Hide all beginner MIPS tips (re-enable anytime under Help → Show Beginner MIPS Tips)")
    }

    private var dismissButton: some View {
        Button {
            workspace.dismissActiveBeginnerTip()
        } label: {
            Image(systemName: "xmark")
                .font(workspace.uiFont(10, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Dismiss Tip")
        .help("Dismiss this tip")
    }

    @ViewBuilder
    private var quickActionButtons: some View {
        GlassEffectContainer(spacing: 6) {
            HStack(spacing: 6) {
                switch tip {
                case .editorBasics:
                    Button {
                        Task { await workspace.assembleActiveDocument() }
                    } label: {
                        Label("Assemble", systemImage: "hammer.fill")
                            .foregroundStyle(accentProminentForeground)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(accent)
                    .controlSize(.small)
                    .disabled(!workspace.backendReady || workspace.activeDocument == nil || workspace.executionState.running || workspace.isSimulatorCommandInFlight)

                case .readyToRun:
                    Button {
                        Task { await workspace.runProgram() }
                    } label: {
                        Label("Run", systemImage: "play.fill")
                            .foregroundStyle(accentProminentForeground)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(accent)
                    .controlSize(.small)
                    .disabled(!workspace.canRunOrStep)

                case .afterProgramRun:
                    Button {
                        workspace.mode = .edit
                    } label: {
                        Label("Back to Editor", systemImage: "pencil.line")
                    }
                    .buttonStyle(.glassProminent)
                    .tint(accent)
                    .controlSize(.small)

                    Button("Reset") {
                        Task { await workspace.resetSimulator() }
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .disabled(!workspace.executionState.assembled || workspace.executionState.running || workspace.isSimulatorCommandInFlight)

                case .cliffTermination, .runtimeException:
                    Button {
                        workspace.mode = .edit
                    } label: {
                        Label("Back to Editor", systemImage: "pencil.line")
                    }
                    .buttonStyle(.glassProminent)
                    .tint(accent)
                    .controlSize(.small)

                case .breakpointPaused:
                    Button {
                        Task { await workspace.stepForward() }
                    } label: {
                        Label("Step", systemImage: "arrow.forward.to.line")
                    }
                    .buttonStyle(.glassProminent)
                    .tint(accent)
                    .controlSize(.small)
                    .disabled(!workspace.canRunOrStep)

                    Button("Editor") {
                        workspace.mode = .edit
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)

                case .assembleError:
                    EmptyView()
                }
            }
        }
    }
}

// MARK: - Dedicated Center Pane (Keeps Code Editor Mounted Across Edit ↔ Execute)

private struct WorkspaceCenterPane: View {
    @Bindable var workspace: MarsWorkspace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                MipsEditorPaneView(workspace: workspace)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .opacity(workspace.mode == .edit ? 1 : 0)
                    .allowsHitTesting(workspace.mode == .edit)
                    .accessibilityHidden(workspace.mode != .edit)

                if workspace.mode == .execute {
                    ExecuteWorkspaceView(workspace: workspace)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }

            if let tip = workspace.activeBeginnerTip, !workspace.showOnboardingTour {
                BeginnerTipBannerView(workspace: workspace, tip: tip)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: workspace.activeBeginnerTip)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: workspace.mode) { _, newMode in
            if newMode != .edit,
               let win = NSApp.keyWindow,
               win.firstResponder is NSTextView {
                win.makeFirstResponder(nil)
            }
        }
    }
}

// MARK: - Interactive Status Bar Chip

private struct StatusBarChipButton<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    @ViewState private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            label()
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(isHovered ? Color.white.opacity(0.09) : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

// MARK: - Isolated Status Bar (Avoids Invalidating MainWorkspaceView on Cursor/PC Ticks)

private struct WorkspaceStatusBarView: View {
    @Bindable var workspace: MarsWorkspace
    @Environment(\.openSettings) private var openSettings
    @ViewState private var showProblemsPopover: Bool = false
    @ViewState private var compact = false

    private var theme: MarsTheme { workspace.activeTheme }
    private var isSpeedThrottled: Bool { workspace.runSpeedIndex <= MarsRunSpeed.interactionLimit }

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                MarsStatusPulseDot(
                    color: workspace.backendReady ? workspace.statusBadgeColor : .red,
                    size: 7,
                    isPulsing: workspace.backendReady && workspace.executionState.running
                )
                Text(workspace.backendReady ? workspace.statusHeadline : "Engine Offline")
                    .font(workspace.uiFont(11.5, weight: .medium))
                    .lineLimit(1)
            }
            .layoutPriority(3)

            if workspace.mode == .edit && workspace.settings.suggestionMode == .smart {
                let counts = workspace.liveDiagnosticCounts
                Divider().frame(height: 11).opacity(0.65)
                StatusBarChipButton {
                    showProblemsPopover.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Label("\(counts.errors)", systemImage: "xmark.octagon.fill")
                            .foregroundStyle(counts.errors > 0 ? .red : .secondary)
                        Label("\(counts.warnings)", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(counts.warnings > 0 ? .orange : .secondary)
                        if counts.hints > 0 {
                            Label("\(counts.hints)", systemImage: "lightbulb.fill")
                                .foregroundStyle(.cyan)
                        }
                    }
                    .font(workspace.uiFont(11))
                }
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(2)
                .help("Click to view live Smart IDE diagnostics & Quick Fixes")
                .accessibilityLabel("\(counts.errors) errors, \(counts.warnings) warnings, \(counts.hints) hints")
                .popover(isPresented: $showProblemsPopover, arrowEdge: .top) {
                    MarsLiveProblemsPopoverView(workspace: workspace) {
                        showProblemsPopover = false
                    }
                }
            }

            if workspace.executionState.assembled && (workspace.mode == .execute || (!compact && workspace.activeDocumentId == workspace.assembledDocumentId)) {
                Divider().frame(height: 11).opacity(0.65)
                StatusBarChipButton {
                    workspace.mode = .execute
                    workspace.scrollToTextAddress(workspace.executionState.pc)
                } label: {
                    Text("PC \(MarsFormat.hex32(workspace.executionState.pc))")
                        .font(workspace.monoFont(11, weight: .medium))
                        .foregroundStyle(workspace.mode == .execute ? theme.accentColor : .secondary)
                }
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(2)
                .help("Jump to Program Counter in Execute view")
            }

            if workspace.mode == .execute {
                if workspace.executionState.assembled {
                    Text("Inst \(workspace.executionState.telemetry.totalInstructions)")
                        .font(workspace.monoFont(11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .layoutPriority(1)
                }
                Divider().frame(height: 11).opacity(0.65)
                StatusBarChipButton {
                    workspace.showSpeedPopover.toggle()
                } label: {
                    Label(MarsRunSpeed.label(for: workspace.runSpeedIndex), systemImage: "gauge.with.dots.needle.67percent")
                        .font(workspace.monoFont(10.5, weight: isSpeedThrottled ? .semibold : .regular))
                        .foregroundStyle(isSpeedThrottled ? theme.accentColor : .secondary)
                }
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
                .help("Click to adjust simulation run speed")
            }

            Spacer(minLength: 8)

            if !workspace.formatStatusText.isEmpty {
                Label(workspace.formatStatusText, systemImage: workspace.recentlyFormatted ? "checkmark.circle.fill" : "wand.and.stars")
                    .font(workspace.uiFont(11, weight: .medium))
                    .foregroundStyle(workspace.recentlyFormatted ? Color.green : theme.accentColor)
                    .lineLimit(1)
                    .layoutPriority(2)
            } else if !workspace.autoSaveStatusText.isEmpty {
                Label(workspace.autoSaveStatusText, systemImage: "checkmark.icloud")
                    .font(workspace.uiFont(11))
                    .foregroundStyle(.green)
                    .lineLimit(1)
                    .layoutPriority(2)
            } else if workspace.mode == .edit {
                StatusBarChipButton {
                    workspace.settings.autoSaveEnabled.toggle()
                    workspace.syncBackendSettings()
                } label: {
                    Label("Auto-Save", systemImage: workspace.settings.autoSaveEnabled ? "checkmark.circle" : "circle")
                        .font(workspace.uiFont(11))
                        .foregroundStyle(theme.mutedTextColor)
                }
                .lineLimit(1)
                .accessibilityValue(workspace.settings.autoSaveEnabled ? "On" : "Off")
                .help("Turn Auto-Save \(workspace.settings.autoSaveEnabled ? "off" : "on")")
            }

            if !compact && workspace.mode == .edit && workspace.activeDocument != nil {
                Divider().frame(height: 11).opacity(0.65)
                StatusBarChipButton {
                    workspace.requestedSettingsTab = "editor"
                    openSettings()
                } label: {
                    Text("Spaces: \(workspace.settings.editorTabSize)")
                        .font(workspace.uiFont(10.5))
                        .foregroundStyle(theme.mutedTextColor)
                }
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(0)
                .help("Tab indentation width — click to edit in Settings")
            }

            if !compact {
                Divider().frame(height: 11).opacity(0.65)
                StatusBarChipButton {
                    workspace.requestedSettingsTab = "memory"
                    openSettings()
                } label: {
                    Text(workspace.executionState.memoryMap.name)
                        .font(workspace.uiFont(11))
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .truncationMode(.tail)
                .layoutPriority(1)
                .help("Active MIPS memory configuration — click to inspect in Settings")
            }

            if let doc = workspace.activeDocument, workspace.mode == .edit {
                Divider().frame(height: 11).opacity(0.65)
                StatusBarChipButton {
                    workspace.showGoToLineSheet = true
                } label: {
                    HStack(spacing: 5) {
                        Text("Ln \(doc.cursorLine), Col \(doc.cursorColumn)")
                        if doc.selectionLength > 0 {
                            Text(
                                doc.selectedLineCount > 1
                                    ? "(\(doc.selectedLineCount) ln, \(doc.selectionLength) sel)"
                                    : "(\(doc.selectionLength) sel)"
                            )
                            .foregroundStyle(theme.accentColor)
                        }
                    }
                    .font(workspace.monoFont(11))
                    .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(3)
                .help("Go to Line… (⌘L)")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .onGeometryChange(for: Bool.self) { [scale = workspace.uiScale] in $0.size.width < 720 * scale } action: { compact = $0 }
        .marsGlassBar(theme: theme, style: workspace.settings.glassStyle, topSpecular: false)
    }
}

// MARK: - Redesigned Theme & FX Toolbar Popover

private enum ThemeFXPopoverTab: String, CaseIterable, Identifiable {
    case themes = "Themes"
    case cursorFX = "Cursor & FX"
    var id: String { rawValue }
}

private struct ThemeMiniPreviewCard: View {
    let candidate: MarsTheme
    let isSelected: Bool
    let badgeText: String?
    let onSelect: () -> Void
    @ViewState private var isHovered: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 0) {
                // Top accent specular bar
                LinearGradient(
                    colors: [candidate.accentColor, candidate.labelColor.opacity(0.85)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(height: 2.5)

                // Miniature code editor preview
                HStack(spacing: 0) {
                    // Gutter strip
                    VStack(alignment: .trailing, spacing: 3) {
                        Text("1")
                        Text("2")
                            .foregroundStyle(candidate.accentColor)
                        Text("3")
                    }
                    .font(.system(size: 7.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(candidate.mutedTextColor.opacity(0.7))
                    .frame(width: 17, alignment: .trailing)
                    .padding(.trailing, 4)
                    .padding(.vertical, 6)
                    .background(candidate.gutterColor)

                    // 3 crisp syntax-colored code lines + mini glowing caret
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            Text(".text")
                                .foregroundStyle(candidate.directiveColor)
                            Text("main:")
                                .foregroundStyle(candidate.labelColor)
                        }
                        HStack(spacing: 2.5) {
                            Text("addi")
                                .foregroundStyle(candidate.opcodeColor)
                            Text("$t0,")
                                .foregroundStyle(candidate.registerColor)
                            Text("42")
                                .foregroundStyle(candidate.numberColor)
                            Capsule()
                                .fill(candidate.caretColor)
                                .frame(width: 1.8, height: 8.5)
                                .shadow(color: candidate.caretColor.opacity(0.85), radius: 2.5)
                        }
                        Text("# mips code")
                            .foregroundStyle(candidate.commentColor)
                    }
                    .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                    .lineLimit(1)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(candidate.canvasColor)

                // Footer: Theme name + Custom/Modified pill + checkmark
                HStack(spacing: 5) {
                    Text(candidate.name)
                        .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(candidate.textColor)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 2)

                    if let badgeText {
                        Text(badgeText)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(candidate.accentColor)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(candidate.accentColor.opacity(0.16), in: Capsule())
                    }

                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(candidate.accentColor)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(candidate.surfaceColor)
            }
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        isSelected
                            ? candidate.accentColor
                            : (isHovered ? candidate.accentColor.opacity(0.55) : Color.white.opacity(0.14)),
                        lineWidth: isSelected ? 1.75 : 1
                    )
            )
            .shadow(
                color: isSelected
                    ? candidate.accentColor.opacity(0.28)
                    : (isHovered ? candidate.accentColor.opacity(0.14) : .clear),
                radius: isSelected ? 7 : 4,
                y: 1
            )
            .scaleEffect(isHovered && !reduceMotion ? 1.014 : 1.0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .accessibilityLabel("\(candidate.name) theme\(isSelected ? ", selected" : "")")
        .help(candidate.tagline)
    }
}

private struct ThemeAndFXPopoverView: View {
    @Bindable var workspace: MarsWorkspace
    @Environment(\.openSettings) private var openSettings
    @Environment(\.controlActiveState) private var controlActiveState
    @ViewState private var selectedTab: ThemeFXPopoverTab = .themes
    private var theme: MarsTheme { workspace.activeTheme }

    private let gridColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Label("Appearance & FX", systemImage: "paintpalette.fill")
                    .font(.headline)
                Spacer()
                Picker("Section", selection: $selectedTab) {
                    ForEach(ThemeFXPopoverTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 184)
            }

            if selectedTab == .themes {
                themesTabContent
            } else {
                ScrollView {
                    CursorPreferencesView(workspace: workspace)
                        .padding(.horizontal, 2)
                        .padding(.vertical, 4)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: 540)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(width: 432)
        .preferredColorScheme(.dark)
        .tint(theme.accentColor)
    }

    private var themesTabContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if !workspace.customThemes.isEmpty {
                        VStack(alignment: .leading, spacing: 7) {
                            Text("My Custom Themes")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            LazyVGrid(columns: gridColumns, spacing: 10) {
                                ForEach(workspace.customThemes) { t in
                                    ThemeMiniPreviewCard(
                                        candidate: t,
                                        isSelected: workspace.settings.themeId == t.id,
                                        badgeText: "Custom"
                                    ) {
                                        workspace.selectTheme(id: t.id)
                                    }
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 7) {
                        Text("Built-In Themes")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        LazyVGrid(columns: gridColumns, spacing: 10) {
                            ForEach(workspace.builtInThemes) { t in
                                let modified = workspace.isBuiltInThemeModified(t.id)
                                ThemeMiniPreviewCard(
                                    candidate: t,
                                    isSelected: workspace.settings.themeId == t.id,
                                    badgeText: modified ? "Modified" : nil
                                ) {
                                    workspace.selectTheme(id: t.id)
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 2)
                .padding(.horizontal, 2)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .frame(maxHeight: 332)

            Divider()

            HStack(spacing: 10) {
                Label("Liquid Glass", systemImage: "drop.halffull")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("Liquid Glass", selection: Binding(
                    get: { workspace.settings.glassStyle },
                    set: {
                        workspace.settings.glassStyle = $0
                        workspace.saveEditorPreferences()
                    }
                )) {
                    ForEach(MarsGlassStyle.allCases) { gs in
                        Text(gs.displayName).tag(gs)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 214)
            }

            Button {
                workspace.requestedSettingsTab = "themes"
                workspace.showThemeFXPopover = false
                openSettings()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "slider.horizontal.3")
                    Text("Customize in Theme Studio…")
                        .fontWeight(.semibold)
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(theme.prominentForeground(for: controlActiveState))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 2)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .help("Open Theme Studio in Settings to edit colors, duplicate, or import/export JSON themes")
        }
    }

}

// MARK: - Main Workspace Window View

public struct MainWorkspaceView: View {
    @Bindable var workspace: MarsWorkspace
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @SceneStorage("mars.sidebarVisible") private var sidebarVisible = false

    private var columnVisibility: Binding<NavigationSplitViewVisibility> {
        Binding(get: { sidebarVisible ? .all : .detailOnly },
                set: { sidebarVisible = $0 != .detailOnly })
    }
    @ViewState private var pendingPopupInputId: Int? = nil
    @ViewState private var pendingDialogId: Int? = nil

    private var theme: MarsTheme { workspace.activeTheme }
    private var s: CGFloat { workspace.uiScale }

    // Note: MainWindowConfigurator in MarsAppMain.swift installs MainWindowCloseGuard
    // via MarsWindowRegistry.shared.attach(to:) to guard dirty tabs on close without double-installing.

    public var body: some View {
        NavigationSplitView(columnVisibility: columnVisibility) {
            SidebarView(workspace: workspace)
        } detail: {
            VStack(spacing: 0) {
                if let backendErr = workspace.backendError {
                    backendErrorBanner(backendErr)
                }

                ProportionalVSplitView(
                    showBottom: workspace.showConsole,
                    uiScale: s,
                    initialTopFraction: 0.74
                ) {
                    WorkspaceCenterPane(workspace: workspace)
                } bottom: {
                    ConsoleDrawerView(workspace: workspace)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                Divider()
                WorkspaceStatusBarView(workspace: workspace)
            }
            .background {
                MarsAmbientAuraBackground(theme: theme, glassStyle: workspace.settings.glassStyle)
                    .backgroundExtensionEffect()
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty else { return false }
            workspace.handleDroppedURLs(urls)
            return true
        }
        .inspector(isPresented: $workspace.showInspector) {
            RegistersInspectorView(workspace: workspace)
                .inspectorColumnWidth(
                    min: min(320, max(250, 255 * s)),
                    ideal: min(380, max(285, 290 * s)),
                    max: max(400, 460 * s)
                )
        }
        .navigationTitle(workspace.activeDocument?.displayName ?? "Untitled")
        .onChange(of: workspace.folderRevealRequest, initial: true) { _, request in
            // A folder passed at launch is opened before the window is mounted.
            if request > 0 { sidebarVisible = true }
        }
        .preferredColorScheme(.dark)
        .tint(theme.accentColor)
        .overlay {
            if workspace.showOnboardingTour {
                OnboardingTourOverlay(workspace: workspace)
                    .transition(.opacity)
                    .zIndex(100)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: workspace.showOnboardingTour)
        .toolbar {
            // Leading: Mode Switcher (Edit / Execute)
            ToolbarItem(placement: .navigation) {
                Picker("Mode", selection: $workspace.mode) {
                    Text("Edit").tag(WorkspaceMode.edit)
                    Text("Execute").tag(WorkspaceMode.execute)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 148)
                .help("Switch between Edit (⌘1) and Execute (⌘2)")
            }

            ToolbarSpacer(.fixed)

            // Center / Principal: Assemble & Execution Transport Cluster
            ToolbarItemGroup(placement: .principal) {
                let showReassemble = !workspace.showOnboardingTour && workspace.isAssembledSourceStale
                Button {
                    workspace.perform(.assemble)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "hammer.fill")
                        Text(showReassemble ? "Reassemble" : "Assemble")
                            .font(.system(size: 12, weight: .semibold))
                    }
                }
                .tint(showReassemble && !workspace.executionState.running ? Color.orange : nil)
                .help(showReassemble ? "Source Modified — Click to Reassemble (F3 / ⌘B)" : "Assemble Current File (F3 / ⌘B)")
                .accessibilityLabel(showReassemble ? "Reassemble Modified Program" : "Assemble Program")
                .disabled(!workspace.canPerform(.assemble))

                Button {
                    workspace.perform(.run)
                } label: {
                    Label("Run", systemImage: "play.fill")
                        .foregroundStyle(workspace.canPerform(.run) ? Color.green : Color.primary.opacity(0.32))
                }
                .help("Run Program (F5 / ⌘R)")
                .accessibilityLabel("Run Program")
                .disabled(!workspace.canPerform(.run))

                Button {
                    Task { await workspace.pauseExecution() }
                } label: {
                    Label("Pause", systemImage: "pause.fill")
                }
                .tint(workspace.executionState.running ? Color.orange : nil)
                .help("Pause Execution (F9)")
                .accessibilityLabel("Pause Execution")
                .disabled(!workspace.executionState.running)

                Button {
                    workspace.perform(.step)
                } label: {
                    Label("Step", systemImage: "arrow.forward.to.line")
                }
                .help("Step Forward One Instruction (F7 / ⌘')")
                .accessibilityLabel("Step Forward")
                .disabled(!workspace.canPerform(.step))

                Button {
                    workspace.perform(.backstep)
                } label: {
                    Label("Backstep", systemImage: "arrow.uturn.backward")
                }
                .help("Undo Last Instruction Step (F8 / ⇧⌘')")
                .accessibilityLabel("Step Backward")
                .disabled(!workspace.canPerform(.backstep))

                Button {
                    Task { await workspace.stopExecution() }
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                }
                .tint(workspace.hasPendingStop ? Color.red : nil)
                .help("Stop Execution (F11 / ⌘.)")
                .accessibilityLabel("Stop Execution")
                .disabled(!workspace.hasPendingStop)

                Button {
                    workspace.perform(.reset)
                } label: {
                    Label("Reset", systemImage: "arrow.counterclockwise")
                }
                .help("Reset Memory and Registers (F12 / ⇧⌘R)")
                .accessibilityLabel("Reset Simulator")
                .disabled(!workspace.canPerform(.reset))
            }

            ToolbarSpacer(.fixed)

            ToolbarItem(placement: .automatic) {
                Button {
                    workspace.showScalePopover.toggle()
                } label: {
                    Label("Scale and Font", systemImage: "textformat.size")
                }
                .help("Scale Entire Interface & Pick Font — Current: \(workspace.uiScalePercentText) (⌘+ / ⌘- / ⌘0)")
                .accessibilityLabel("UI Scale \(workspace.uiScalePercentText)")
                .popover(isPresented: $workspace.showScalePopover, arrowEdge: .bottom) {
                    scaleAndFontPopoverContent
                }
            }

            // Icon-only Appearance & Run Speed Cluster
            ToolbarItemGroup(placement: .automatic) {
                Button {
                    workspace.showThemeFXPopover.toggle()
                } label: {
                    Label("Themes & Typing FX", systemImage: "paintpalette.fill")
                }
                .help("Dark Themes, Theme Studio, Cursor Style & Typing FX")
                .accessibilityLabel("Themes and Typing Effects")
                .popover(isPresented: $workspace.showThemeFXPopover, arrowEdge: .bottom) {
                    ThemeAndFXPopoverView(workspace: workspace)
                }

                Button {
                    workspace.showSpeedPopover.toggle()
                } label: {
                    Label(MarsRunSpeed.label(for: workspace.runSpeedIndex), systemImage: "gauge.with.dots.needle.67percent")
                }
                .tint(workspace.runSpeedIndex <= MarsRunSpeed.interactionLimit ? theme.accentColor : nil)
                .help("Run Speed: \(MarsRunSpeed.label(for: workspace.runSpeedIndex))")
                .accessibilityLabel("Simulation Run Speed")
                .popover(isPresented: $workspace.showSpeedPopover, arrowEdge: .bottom) {
                    runSpeedPopoverContent
                }
            }

            ToolbarSpacer(.fixed)

            // Trailing Utilities Cluster
            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    Button {
                        Task { await workspace.prepareDumpMemory() }
                    } label: {
                        Label("Dump Memory…", systemImage: "square.and.arrow.down")
                    }
                    .disabled(!workspace.executionState.assembled || workspace.executionState.running)

                    Section("Hardware & Tools") {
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
                .tint(workspace.showConsole ? theme.accentColor : nil)
                .help("Toggle Console Drawer (⇧⌘Y)")
                .accessibilityLabel("Toggle Console")

                Button {
                    workspace.showInspector.toggle()
                } label: {
                    Label("Registers", systemImage: "sidebar.right")
                }
                .tint(workspace.showInspector ? theme.accentColor : nil)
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
        .sheet(item: $workspace.popupInputRequest, onDismiss: {
            if let reqId = pendingPopupInputId {
                pendingPopupInputId = nil
                workspace.submitInput(requestId: reqId, value: nil, cancelled: true)
            }
        }) { req in
            SyscallPopupInputSheet(
                request: req,
                onSubmit: { val, cancelled in
                    pendingPopupInputId = nil
                    workspace.submitInput(requestId: req.requestId, value: val, cancelled: cancelled)
                },
                onStop: {
                    pendingPopupInputId = nil
                    Task { await workspace.stopExecution() }
                }
            )
            .onAppear {
                pendingPopupInputId = req.requestId
            }
            .preferredColorScheme(.dark)
            .tint(theme.accentColor)
        }
        .sheet(item: $workspace.activeDialogRequest, onDismiss: {
            if let reqId = pendingDialogId {
                pendingDialogId = nil
                workspace.submitDialog(requestId: reqId, value: nil, cancelled: true, buttonIndex: 2)
            }
        }) { req in
            SyscallDialogSheet(
                request: req,
                onReply: { val, cancelled, btn in
                    pendingDialogId = nil
                    workspace.submitDialog(requestId: req.requestId, value: val, cancelled: cancelled, buttonIndex: btn)
                },
                onStop: {
                    pendingDialogId = nil
                    Task { await workspace.stopExecution() }
                }
            )
            .onAppear {
                pendingDialogId = req.requestId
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
                    .accessibilityLabel("Decrease UI Scale")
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
                    .accessibilityLabel("Increase UI Scale")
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
                    set: {
                        workspace.settings.editorFontFamily = $0
                        workspace.saveEditorPreferences()
                    }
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

            HStack(spacing: 4) {
                ForEach([(label: "1/s", idx: 6), (label: "5/s", idx: 10), (label: "15/s", idx: 20), (label: "30/s", idx: 35), (label: "Max", idx: MarsRunSpeed.maxIndex)], id: \.idx) { preset in
                    let isCur = workspace.runSpeedIndex == preset.idx
                    Button(preset.label) {
                        workspace.updateRunSpeed(preset.idx)
                    }
                    .buttonStyle(.bordered)
                    .tint(isCur ? theme.accentColor : .secondary)
                    .controlSize(.small)
                }
            }
            .frame(maxWidth: .infinity)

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
        .frame(width: 320)
        .preferredColorScheme(.dark)
        .tint(theme.accentColor)
    }

    private func backendErrorBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            MarsGlassIconBadge(systemName: "exclamationmark.triangle.fill", tint: .red, size: 24, iconSize: 12, cornerRadius: 6)
            Text(message)
                .font(workspace.uiFont(12.5))
                .lineLimit(2)
            Spacer()
            Button {
                workspace.bootBackend()
            } label: {
                Text("Retry Backend")
                    .foregroundStyle(theme.accentButtonForegroundColor)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .marsGlassBar(theme: theme, style: workspace.settings.glassStyle, accentTint: .red, accentTintOpacity: 0.16, topSpecular: false)
    }
}
