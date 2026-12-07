import SwiftUI
import AppKit
import QuartzCore

// MARK: - Inline Autocomplete Controller (Shared between AppKit NSTextView & SwiftUI Dropdown)

@MainActor
@Observable
final class MipsCompletionController {
    var items: [MipsCompletionItem] = []
    var selectedIndex: Int = 0
    var userNavigatedList: Bool = false
    var dismissedForPrefix: String? = nil
    var anchorRectInEditor: CGRect = .zero

    @ObservationIgnored private var lastEvaluatedPrefix: String = ""
    @ObservationIgnored var lastEvaluatedConfigKey: String = ""
    @ObservationIgnored private var lastEvaluatedDocId: UUID? = nil
    @ObservationIgnored var onAcceptItem: ((MipsCompletionItem) -> Void)?

    var isVisible: Bool {
        !items.isEmpty && anchorRectInEditor.height > 0
    }

    var selectedItem: MipsCompletionItem? {
        guard items.indices.contains(selectedIndex) else { return items.first }
        return items[selectedIndex]
    }

    func update(
        beforeCaret: String,
        source: String,
        documentId: UUID,
        settings: MarsSettingsModel,
        instructions: [InstructionDoc],
        directives: [DirectiveDoc]
    ) {
        guard settings.popupInstructionGuidance else {
            clear()
            return
        }

        let configKey = "\(settings.suggestionMode.rawValue)|\(settings.popupPrefixLength)|\(settings.extendedAssembler)|\(instructions.count)|\(directives.count)"

        if lastEvaluatedDocId == documentId,
           lastEvaluatedPrefix == beforeCaret,
           lastEvaluatedConfigKey == configKey {
            return
        }

        lastEvaluatedDocId = documentId
        lastEvaluatedPrefix = beforeCaret
        lastEvaluatedConfigKey = configKey

        if let dismissed = dismissedForPrefix {
            if dismissed == beforeCaret {
                if !items.isEmpty { items = [] }
                return
            } else {
                dismissedForPrefix = nil
            }
        }

        let computed = MipsStaticAnalyzer.completions(
            beforeCaretOnLine: beforeCaret,
            mode: settings.suggestionMode,
            prefixLength: settings.popupPrefixLength,
            instructions: instructions,
            directives: directives,
            source: source
        )

        if computed != items {
            items = computed
            selectedIndex = 0
            userNavigatedList = false
        } else if selectedIndex >= items.count {
            selectedIndex = 0
        }
    }

    func moveSelection(delta: Int) {
        guard !items.isEmpty else { return }
        let count = items.count
        selectedIndex = ((selectedIndex + delta) % count + count) % count
        userNavigatedList = true
    }

    func acceptSelected() {
        guard let item = selectedItem else { return }
        onAcceptItem?(item)
    }

    func accept(item: MipsCompletionItem) {
        onAcceptItem?(item)
    }

    func dismiss(forPrefix prefix: String?) {
        dismissedForPrefix = prefix
        items = []
        selectedIndex = 0
        userNavigatedList = false
    }

    func dismissAfterAccept(newBeforeCaret: String) {
        dismissedForPrefix = newBeforeCaret
        lastEvaluatedPrefix = newBeforeCaret
        items = []
        selectedIndex = 0
        userNavigatedList = false
    }

    func clear() {
        items = []
        selectedIndex = 0
        userNavigatedList = false
        dismissedForPrefix = nil
        anchorRectInEditor = .zero
        lastEvaluatedPrefix = ""
        lastEvaluatedConfigKey = ""
        lastEvaluatedDocId = nil
    }
}

// MARK: - Per-Document Editor View Pool (Preserves Undo/Redo, Scroll Position & Caret Across Tabs & Mode Switches)

@MainActor
final class MipsEditorViewPool {
    static let shared = MipsEditorViewPool()

    @MainActor
    final class PooledSession {
        let documentId: UUID
        let scrollView: NSScrollView
        let textView: MipsNSTextView
        let rulerView: LineNumberRulerView

        var lastContentSnapshot: String
        var lastStyleKey: String = ""
        var lastAppearanceKey: String = ""
        var lastDiagnosticsSignature: Int = 0
        var lastBreakpointsSignature: Int = 0
        var lastJumpToken: Int = 0
        var lastQuickFixToken: Int = 0

        init(document: MarsDocument, theme: MarsTheme, settings: MarsSettingsModel) {
            self.documentId = document.id
            self.lastContentSnapshot = document.content
            self.lastJumpToken = 0

            let sv = NSScrollView()
            sv.hasVerticalScroller = true
            sv.hasHorizontalScroller = true
            sv.autohidesScrollers = true
            sv.borderType = .noBorder
            sv.drawsBackground = true
            sv.automaticallyAdjustsContentInsets = false
            sv.contentInsets = NSEdgeInsetsZero
            sv.scrollerInsets = NSEdgeInsetsZero
            sv.backgroundColor = theme.canvasNSColor

            let tv = MipsNSTextView(frame: .zero)
            tv.isEditable = true
            tv.isSelectable = true
            tv.allowsUndo = true
            tv.isRichText = false
            tv.importsGraphics = false
            tv.isAutomaticQuoteSubstitutionEnabled = false
            tv.isAutomaticDashSubstitutionEnabled = false
            tv.isAutomaticTextReplacementEnabled = false
            tv.isAutomaticSpellingCorrectionEnabled = false
            tv.isContinuousSpellCheckingEnabled = false
            tv.usesFindBar = false
            tv.drawsBackground = true
            tv.textContainer?.lineFragmentPadding = 2
            tv.textContainerInset = NSSize(width: 5, height: 10)
            tv.minSize = NSSize(width: 0, height: 400)
            tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            tv.isVerticallyResizable = true
            tv.isHorizontallyResizable = true
            tv.autoresizingMask = [.width, .height]
            tv.textContainer?.widthTracksTextView = false
            tv.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)

            tv.applyAppearance(theme: theme, settings: settings)
            tv.string = document.content
            tv.invalidateLineOffsetsCache()
            tv.setSelectedRange(NSRange(location: 0, length: 0))

            sv.documentView = tv

            let ruler = LineNumberRulerView(textView: tv)
            ruler.applyAppearance(theme: theme, settings: settings)
            sv.verticalRulerView = ruler
            sv.hasVerticalRuler = true
            sv.rulersVisible = settings.showLineNumbers
            sv.contentView.postsBoundsChangedNotifications = true

            self.scrollView = sv
            self.textView = tv
            self.rulerView = ruler
        }

        func tearDown() {
            textView.delegate = nil
            textView.textStorage?.delegate = nil
            textView.completionController = nil
            textView.tearDown()
            rulerView.onToggleBreakpoint = nil
            scrollView.removeFromSuperview()
        }
    }

    private var sessions: [UUID: PooledSession] = [:]

    func session(for document: MarsDocument, theme: MarsTheme, settings: MarsSettingsModel) -> PooledSession {
        if let existing = sessions[document.id] {
            return existing
        }
        let created = PooledSession(document: document, theme: theme, settings: settings)
        sessions[document.id] = created
        return created
    }

    func existingSession(for documentId: UUID?) -> PooledSession? {
        guard let id = documentId else { return nil }
        return sessions[id]
    }

    func prune(keeping validIds: Set<UUID>) {
        let staleIds = sessions.keys.filter { !validIds.contains($0) }
        for id in staleIds {
            sessions[id]?.tearDown()
            sessions.removeValue(forKey: id)
        }
    }

    func activeSingleLineSelection(for documentId: UUID?) -> String? {
        guard let tv = existingSession(for: documentId)?.textView else { return nil }
        let sel = tv.selectedRange()
        guard sel.length > 0 else { return nil }
        let ns = tv.string as NSString
        guard NSMaxRange(sel) <= ns.length else { return nil }
        let selected = ns.substring(with: sel)
        guard !selected.isEmpty, !selected.contains("\n"), !selected.contains("\r") else { return nil }
        return selected
    }

    func focusEditor(for documentId: UUID?) {
        guard let tv = existingSession(for: documentId)?.textView else { return }
        tv.window?.makeFirstResponder(tv)
    }
}

// MARK: - Flipped Host NSView for Swapping Pooled NSScrollViews Cleanly

final class MipsEditorHostView: NSView {
    weak var currentScrollView: NSScrollView?

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        self.clipsToBounds = true
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        self.clipsToBounds = true
    }

    func attach(_ scrollView: NSScrollView) {
        if currentScrollView === scrollView && scrollView.superview === self {
            scrollView.frame = bounds
            return
        }
        currentScrollView?.removeFromSuperview()
        if scrollView.superview != nil && scrollView.superview !== self {
            scrollView.removeFromSuperview()
        }
        scrollView.frame = bounds
        scrollView.autoresizingMask = [.width, .height]
        addSubview(scrollView)
        currentScrollView = scrollView
    }

    func detachCurrent() {
        currentScrollView?.removeFromSuperview()
        currentScrollView = nil
    }

    override func layout() {
        super.layout()
        currentScrollView?.frame = bounds
    }
}

// MARK: - MIPS Editor Container (Tabs + External Change Banner + Find Bar + Code Editor + Inline Autocomplete + Smart Diagnostics)

public struct MipsEditorPaneView: View {
    private enum FindField: Hashable {
        case find
        case replace
    }

    @Bindable var workspace: MarsWorkspace
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ViewState private var completionController = MipsCompletionController()
    @ViewState private var showAllProblemsPopover: Bool = false
    @ViewState private var findMatchCount: Int = 0
    @ViewState private var findCurrentMatchIndex: Int = 0
    @ViewState private var hoveredCompletionId: String? = nil
    @ViewState private var hoveredTabId: UUID? = nil
    @ViewState private var measuredCompletionFooterKey: String = ""
    @ViewState private var measuredCompletionFooterHeight: CGFloat = 0
    @FocusState private var focusedFindField: FindField?

    private var theme: MarsTheme { workspace.activeTheme }
    private var glassStyle: MarsGlassStyle { workspace.settings.glassStyle }
    private var s: CGFloat { workspace.uiScale }

    private var activeLineDiagnostic: MipsLiveDiagnostic? {
        guard workspace.settings.suggestionMode == .smart, let doc = workspace.activeDocument else { return nil }
        return workspace.liveDiagnostics.first(where: { $0.line == doc.cursorLine })
            ?? workspace.liveDiagnostics.first(where: { $0.severity == .error })
            ?? workspace.liveDiagnostics.first
    }

    public var body: some View {
        VStack(spacing: 0) {
            if !workspace.documents.isEmpty {
                documentTabStrip
                Divider()
            }

            if let doc = workspace.activeDocument, doc.externalModificationDetected {
                externalModificationBanner(for: doc)
                Divider()
            }

            if workspace.showFindBar {
                findAndReplaceBar
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                Divider()
            }

            if let doc = workspace.activeDocument {
                let matchingErrors = workspace.errors.filter { err in
                    err.line > 0 && workspace.documentMatchesError(doc, error: err)
                }
                let bpLines = workspace.sourceBreakpointLines(for: doc)
                let pcLine = workspace.activePCSourceLine(for: doc)

                GeometryReader { geo in
                    ZStack(alignment: .topLeading) {
                        MipsTextViewRepresentable(
                            document: doc,
                            isEditorActive: workspace.mode == .edit,
                            settings: workspace.settings,
                            theme: theme,
                            themeRevision: workspace.activeThemeRevision,
                            errors: matchingErrors,
                            liveDiagnostics: workspace.settings.suggestionMode == .smart ? workspace.liveDiagnostics : [],
                            breakpointLines: bpLines,
                            breakpointsEnabled: workspace.breakpointsEnabled,
                            activePCLine: pcLine,
                            showFindBar: workspace.showFindBar,
                            findQuery: workspace.findQuery,
                            replaceQuery: workspace.replaceQuery,
                            findCaseSensitive: workspace.findCaseSensitive,
                            findTriggerToken: workspace.findTriggerToken,
                            findForward: workspace.findDirectionForward,
                            replaceTriggerToken: workspace.replaceTriggerToken,
                            replaceAllTriggerToken: workspace.replaceAllTriggerToken,
                            formatTriggerToken: workspace.formatTriggerToken,
                            pendingQuickFix: workspace.pendingQuickFix,
                            instructions: workspace.settings.extendedAssembler ? workspace.allInstructions : workspace.basicInstructions,
                            directives: workspace.directives,
                            completionController: completionController,
                            onUserEdited: {
                                workspace.notifyActiveDocumentEdited()
                            },
                            onToggleBreakpoint: { line in
                                workspace.toggleBreakpointAtSourceLine(line)
                            },
                            onFindMatchesChanged: { current, total in
                                if findCurrentMatchIndex != current {
                                    findCurrentMatchIndex = current
                                }
                                if findMatchCount != total {
                                    findMatchCount = total
                                }
                            },
                            onRequestFormat: {
                                workspace.requestFormatActiveDocument()
                            },
                            onFormatRemapBreakpoints: { formatResult, undoManager in
                                workspace.remapSourceBreakpoints(for: doc, using: formatResult, undoManager: undoManager)
                            },
                            onFormatCompleted: { didChange in
                                workspace.recordFormatFeedback(didChange: didChange)
                            }
                        )

                        if completionController.isVisible {
                            inlineAutocompleteDropdown(editorSize: geo.size)
                                .zIndex(20)
                        }
                    }
                }

                // VS Code-style Smart Diagnostic Banner + Undo-Safe Quick Fix
                if workspace.settings.suggestionMode == .smart, let diag = activeLineDiagnostic {
                    Divider()
                    smartDiagnosticBar(diag)
                }
            } else {
                emptyEditorState
            }
        }
        .background(Color.clear)
        .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.88), value: workspace.showFindBar)
        .onChange(of: workspace.documents.map(\.id)) { _, ids in
            MipsEditorViewPool.shared.prune(keeping: Set(ids))
        }
        .onChange(of: workspace.activeDocumentId) { _, _ in
            completionController.clear()
            hoveredCompletionId = nil
        }
        .onChange(of: workspace.mode) { _, newMode in
            if newMode != .edit {
                completionController.clear()
                hoveredCompletionId = nil
            }
        }
        .onChange(of: workspace.liveDiagnostics.isEmpty) { _, isEmpty in
            if isEmpty && showAllProblemsPopover {
                showAllProblemsPopover = false
            }
        }
        .onChange(of: workspace.showFindBar) { _, isShown in
            if isShown {
                completionController.clear()
                seedFindQueryFromSelectionIfAvailable()
                DispatchQueue.main.async {
                    focusedFindField = .find
                }
            } else {
                findMatchCount = 0
                findCurrentMatchIndex = 0
            }
        }
        .onChange(of: workspace.findFocusToken) { _, _ in
            if workspace.showFindBar {
                completionController.clear()
                seedFindQueryFromSelectionIfAvailable()
                DispatchQueue.main.async {
                    focusedFindField = .find
                }
            }
        }
    }

    private func seedFindQueryFromSelectionIfAvailable() {
        if let sel = MipsEditorViewPool.shared.activeSingleLineSelection(for: workspace.activeDocumentId) {
            workspace.findQuery = sel
        }
    }

    private func dismissFindBar() {
        workspace.showFindBar = false
        focusedFindField = nil
        MipsEditorViewPool.shared.focusEditor(for: workspace.activeDocumentId)
    }

    // MARK: - External File Modification Banner

    private func externalModificationBanner(for doc: MarsDocument) -> some View {
        HStack(spacing: 10) {
            MarsGlassIconBadge(systemName: "exclamationmark.triangle.fill", tint: .orange, size: 24, iconSize: 11.5, cornerRadius: 6)
            Text("This file was modified on disk outside MARS.")
                .font(workspace.uiFont(11.5, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Spacer(minLength: 8)
            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    Button("Reload from Disk") {
                        workspace.reloadDocumentFromDisk(doc)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(.orange)
                    .controlSize(.small)
                    .disabled(workspace.executionState.running)

                    Button("Keep Mine") {
                        workspace.keepLocalChangesForExternalConflict(doc)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .marsGlassBar(theme: theme, style: glassStyle, accentTint: .orange, accentTintOpacity: 0.12, topSpecular: false)
        .overlay(alignment: .leading) {
            Rectangle().fill(Color.orange.opacity(0.85)).frame(width: 2.5)
        }
    }

    // MARK: - Document Tab Strip + Smart/Original Switcher + Auto-Save Toggle

    private var documentTabStrip: some View {
        HStack(spacing: 8) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(workspace.documents) { doc in
                            tabItemView(for: doc)
                                .id(doc.id)
                        }
                    }
                    .padding(.leading, 10)
                    .padding(.vertical, 5)
                }
                .onChange(of: workspace.activeDocumentId) { _, newId in
                    if let newId {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                            proxy.scrollTo(newId, anchor: .center)
                        }
                    }
                }
            }

            // Always-visible New File / Template (+) button pinned right next to tabs
            Menu {
                Button("Blank MIPS File") { workspace.newDocument() }
                Divider()
                ForEach(MipsTemplate.all) { tpl in
                    Button(tpl.name) { workspace.newDocument(from: tpl) }
                }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11 * s, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24 * s, height: 22 * s)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.09), lineWidth: 0.75)
                    )
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("New MIPS File or Template (⌘N / ⇧⌘N)")

            // Right side of tab bar: 1-Click Format, Smart IDE / Original MARS & Auto-Save pills (responsive via ViewThatFits)
            ViewThatFits(in: .horizontal) {
                tabBarModeControls(compact: false)
                tabBarModeControls(compact: true)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.trailing, 10)
        }
        .marsGlassBar(theme: theme, style: glassStyle, topSpecular: false)
    }

    private func tabItemView(for doc: MarsDocument) -> some View {
        let isSelected = (doc.id == workspace.activeDocumentId)
        let isHovered = (hoveredTabId == doc.id)
        let isRunning = workspace.executionState.running
        let hasError = workspace.errors.contains { !$0.isWarning && workspace.documentMatchesError(doc, error: $0) }
        let showCloseButton = isSelected || isHovered

        return HStack(spacing: 5) {
            Image(systemName: isSelected ? "doc.text.fill" : "doc.text")
                .font(workspace.uiFont(11))
                .foregroundStyle(hasError ? Color.red : (isSelected ? theme.accentColor : Color.secondary))
            Text(doc.displayName)
                .font(workspace.uiFont(12, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(hasError ? Color.red.opacity(0.95) : (isSelected ? Color.primary : Color.primary.opacity(isHovered ? 0.92 : 0.78)))
                .lineLimit(1)

            if isSelected && doc.isDirty {
                Circle()
                    .fill(theme.accentColor)
                    .frame(width: 5.5, height: 5.5)
                    .help("Unsaved changes")
                    .accessibilityLabel("Unsaved changes")
            }

            ZStack {
                if showCloseButton {
                    Button {
                        workspace.closeDocument(doc)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 8.5 * s, weight: .bold))
                            .foregroundStyle(isRunning ? Color.secondary.opacity(0.30) : Color.secondary)
                            .frame(width: 17, height: 17)
                            .background(
                                Circle()
                                    .fill(isHovered && !isRunning ? Color.white.opacity(0.10) : Color.clear)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isRunning)
                    .help(isRunning ? "Stop execution before closing tabs" : "Close \(doc.displayName) (⌘W)")
                    .accessibilityLabel("Close \(doc.displayName)")
                } else if doc.isDirty {
                    Circle()
                        .fill(theme.accentColor)
                        .frame(width: 6, height: 6)
                        .help("Unsaved changes")
                        .accessibilityLabel("Unsaved changes")
                }
            }
            .frame(width: 18, height: 18)
        }
        .padding(.leading, 10 * s)
        .padding(.trailing, 5 * s)
        .padding(.vertical, 3.5 * s)
        .background {
            let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
            if isSelected {
                shape.fill(
                    LinearGradient(
                        colors: [
                            theme.accentColor.opacity(0.22),
                            theme.accentColor.opacity(0.11)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            } else if isHovered {
                shape.fill(Color.white.opacity(0.065))
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    isSelected
                        ? theme.accentColor.opacity(0.45)
                        : (isHovered ? Color.white.opacity(0.12) : Color.clear),
                    lineWidth: 0.9
                )
        )
        .overlay(alignment: .bottom) {
            if isSelected {
                Capsule()
                    .fill(hasError ? Color.red : theme.accentColor)
                    .frame(height: 2)
                    .padding(.horizontal, 12)
                    .offset(y: -0.5)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering {
                hoveredTabId = doc.id
            } else if hoveredTabId == doc.id {
                hoveredTabId = nil
            }
        }
        .onTapGesture {
            workspace.selectDocument(doc.id)
        }
        .contextMenu {
            Button("Close Tab") {
                workspace.closeDocument(doc)
            }
            .disabled(isRunning)

            Button("Close Other Tabs") {
                workspace.closeOtherDocuments(keeping: doc.id)
            }
            .disabled(workspace.documents.count <= 1 || isRunning)

            Button("Close All Tabs") {
                workspace.closeAllDocuments()
            }
            .disabled(isRunning)

            Divider()

            Button("Save") {
                workspace.saveDocument(doc)
            }
            .disabled(isRunning)

            if let url = doc.fileURL {
                Divider()

                Button("Reveal in Finder") {
                    workspace.revealInFinder(url)
                }

                Button("Copy Path") {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(url.path, forType: .string)
                }
            }
        }
    }

    private func tabBarModeControls(compact: Bool) -> some View {
        let canFormat = workspace.activeDocument != nil && !workspace.executionState.running

        return HStack(spacing: 6) {
            Button {
                workspace.requestFormatActiveDocument()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: workspace.recentlyFormatted ? "checkmark" : "wand.and.stars")
                    if !compact {
                        Text("Format")
                            .lineLimit(1)
                    }
                }
                .font(workspace.uiFont(10.5, weight: .semibold))
                .padding(.horizontal, compact ? 6 : 8)
                .padding(.vertical, 3.5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(workspace.recentlyFormatted ? Color.green.opacity(0.18) : Color.white.opacity(0.08))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(
                            workspace.recentlyFormatted ? Color.green.opacity(0.35) : Color.white.opacity(0.10),
                            lineWidth: 0.75
                        )
                )
                .foregroundStyle(workspace.recentlyFormatted ? Color.green : Color.primary)
            }
            .buttonStyle(.plain)
            .disabled(!canFormat)
            .opacity(canFormat ? 1 : 0.45)
            .accessibilityLabel("Format MIPS Code")
            .help("Format & align MIPS code for readability without changing instructions (⇧⌘F)")

            Divider()
                .frame(height: 12)
                .opacity(0.6)

            Button {
                workspace.settings.suggestionMode = (workspace.settings.suggestionMode == .smart) ? .original : .smart
                workspace.syncBackendSettings()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: workspace.settings.suggestionMode.symbolName)
                    if !compact {
                        Text(workspace.settings.suggestionMode == .smart ? "Smart IDE" : "Original MARS")
                            .lineLimit(1)
                    }
                }
                .font(workspace.uiFont(10.5, weight: .semibold))
                .padding(.horizontal, compact ? 6 : 8)
                .padding(.vertical, 3.5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(workspace.settings.suggestionMode == .smart ? theme.accentColor.opacity(0.18) : Color.white.opacity(0.08))
                )
                .foregroundStyle(workspace.settings.suggestionMode == .smart ? theme.accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .help("Toggle between Smart IDE (VS Code-style live bug checks & quick fixes) and Original MARS syntax suggestions")

            Button {
                workspace.settings.autoSaveEnabled.toggle()
                workspace.syncBackendSettings()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: workspace.settings.autoSaveEnabled ? "checkmark.circle.fill" : "circle.dashed")
                    if !compact {
                        Text("Auto-Save")
                            .lineLimit(1)
                    }
                }
                .font(workspace.uiFont(10.5, weight: .medium))
                .padding(.horizontal, compact ? 6 : 7)
                .padding(.vertical, 3.5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(workspace.settings.autoSaveEnabled ? Color.green.opacity(0.15) : Color.white.opacity(0.06))
                )
                .foregroundStyle(workspace.settings.autoSaveEnabled ? Color.green : .secondary)
            }
            .buttonStyle(.plain)
            .help("Toggle automatic saving of opened files while typing")
        }
    }

    // MARK: - VS Code-Style Smart Diagnostic Banner

    private func smartDiagnosticBar(_ diag: MipsLiveDiagnostic) -> some View {
        HStack(spacing: 10) {
            Image(systemName: diag.severity.symbolName)
                .foregroundStyle(diag.severity.color)
                .font(workspace.uiFont(12.5))

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text("Ln \(diag.line)")
                        .font(workspace.monoFont(10.5, weight: .bold))
                        .foregroundStyle(diag.severity.color)
                    Text(diag.message)
                        .font(workspace.uiFont(11.5, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
                if let tip = diag.suggestion {
                    Text(tip)
                        .font(workspace.uiFont(10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            if let fix = diag.replacementToken {
                Button {
                    workspace.requestQuickFix(diag)
                } label: {
                    Label("Quick Fix: \(fix)", systemImage: "wand.and.stars")
                        .font(workspace.uiFont(11, weight: .semibold))
                        .foregroundStyle(theme.prominentForeground(for: controlActiveState))
                }
                .buttonStyle(.glassProminent)
                .controlSize(.small)
            }

            if workspace.liveDiagnostics.count > 1 {
                Button {
                    showAllProblemsPopover.toggle()
                } label: {
                    Text("\(workspace.liveDiagnostics.count) Problems")
                        .font(workspace.uiFont(11, weight: .medium))
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .popover(isPresented: $showAllProblemsPopover, arrowEdge: .top) {
                    MarsLiveProblemsPopoverView(workspace: workspace) {
                        showAllProblemsPopover = false
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .marsGlassBar(theme: theme, style: glassStyle, accentTint: diag.severity.color, accentTintOpacity: 0.11, topSpecular: true)
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(diag.severity.color.opacity(0.9))
                .frame(width: 2.5)
        }
    }

    // MARK: - Find & Replace Bar (Auto-Focus, Match Counter, Persistent Highlights, Pinned Close)

    private var findMatchCounterLabel: String {
        guard !workspace.findQuery.isEmpty else { return "" }
        if findMatchCount == 0 {
            return "No matches"
        }
        if findCurrentMatchIndex > 0 {
            return "\(findCurrentMatchIndex) of \(findMatchCount)"
        }
        return "\(findMatchCount) \(findMatchCount == 1 ? "match" : "matches")"
    }

    private var findAndReplaceBar: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                            .font(workspace.uiFont(11.5))
                        TextField("Find in file…", text: $workspace.findQuery)
                            .textFieldStyle(.plain)
                            .font(workspace.uiFont(12.5))
                            .frame(minWidth: 130 * s, maxWidth: 210 * s)
                            .focused($focusedFindField, equals: .find)
                            .onSubmit {
                                workspace.findDirectionForward = true
                                workspace.findTriggerToken &+= 1
                            }

                        if !workspace.findQuery.isEmpty {
                            Text(findMatchCounterLabel)
                                .font(workspace.monoFont(10.5, weight: .medium))
                                .foregroundStyle(findMatchCount == 0 ? Color.orange : Color.secondary)
                                .fixedSize()

                            Button {
                                workspace.findQuery = ""
                                focusedFindField = .find
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(workspace.uiFont(11))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Clear search query")
                            .accessibilityLabel("Clear search query")
                        }

                        Toggle("Aa", isOn: $workspace.findCaseSensitive)
                            .toggleStyle(.button)
                            .controlSize(.mini)
                            .help("Match Case")
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.11), lineWidth: 0.75)
                    )

                    HStack(spacing: 2) {
                        Button {
                            workspace.findDirectionForward = false
                            workspace.findTriggerToken &+= 1
                        } label: { Image(systemName: "chevron.up") }
                        .disabled(workspace.findQuery.isEmpty)
                        .help("Previous Match (⇧⌘G)")

                        Button {
                            workspace.findDirectionForward = true
                            workspace.findTriggerToken &+= 1
                        } label: { Image(systemName: "chevron.down") }
                        .disabled(workspace.findQuery.isEmpty)
                        .help("Next Match (⌘G)")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Divider().frame(height: 18)

                    TextField("Replace with…", text: $workspace.replaceQuery)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .font(workspace.uiFont(12))
                        .frame(minWidth: 105 * s, maxWidth: 175 * s)
                        .focused($focusedFindField, equals: .replace)
                        .onSubmit {
                            workspace.replaceTriggerToken &+= 1
                        }

                    Button("Replace") { workspace.replaceTriggerToken &+= 1 }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(workspace.findQuery.isEmpty)

                    Button("All") { workspace.replaceAllTriggerToken &+= 1 }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(workspace.findQuery.isEmpty)
                }
            }

            Button {
                dismissFindBar()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(workspace.uiFont(14))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Close Find Bar (Esc)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .marsFloatingGlass(theme: theme, style: glassStyle, cornerRadius: 12, shadowRadius: 8, shadowY: 2)
        .onAppear {
            seedFindQueryFromSelectionIfAvailable()
            DispatchQueue.main.async {
                focusedFindField = .find
            }
        }
        .onExitCommand {
            dismissFindBar()
        }
    }

    // MARK: - Classic Inline IDE Autocomplete Dropdown (Caret-Anchored, Tab to Accept Easiest First)

    private func inlineAutocompleteDropdown(editorSize: CGSize) -> some View {
        let items = completionController.items
        let anchor = completionController.anchorRectInEditor
        let popupWidth = min(max(340, min(520, 440 * s)), max(240, editorSize.width - 16))
        let rowHeight: CGFloat = max(23, 24 * s)
        let visibleCount = min(7, items.count)
        let listHeight = CGFloat(visibleCount) * rowHeight + 6

        let detailText = (completionController.selectedItem?.detail ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let legendText = "↑↓  ⇥ Accept  Esc"
        let footerHorizontalPadding: CGFloat = 9
        let footerContentWidth = max(120, popupWidth - footerHorizontalPadding * 2)

        let detailFont = NSFont.systemFont(ofSize: 10.5 * s)
        let legendFont = NSFont.systemFont(ofSize: 9.5 * s, weight: .medium)
        let legendSize = (legendText as NSString).size(withAttributes: [.font: legendFont])
        let singleLineDetailWidth = detailText.isEmpty
            ? 0
            : (detailText as NSString).size(withAttributes: [.font: detailFont]).width
        let fitsSingleLine = detailText.isEmpty
            || (ceil(singleLineDetailWidth) + 18 + ceil(legendSize.width) <= footerContentWidth)

        let compactFooterHeight: CGFloat = max(23, 24 * s)
        let estimatedFooterHeight: CGFloat
        if fitsSingleLine {
            estimatedFooterHeight = compactFooterHeight
        } else {
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byWordWrapping
            paragraph.lineSpacing = 1.5
            let wrappedBounds = (detailText as NSString).boundingRect(
                with: CGSize(width: max(120, footerContentWidth - 2), height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: detailFont, .paragraphStyle: paragraph]
            )
            estimatedFooterHeight = ceil(wrappedBounds.height) + 4 + ceil(legendSize.height) + 12
        }

        let footerMeasureKey = "\(detailText)|\(Int(popupWidth.rounded()))|\(Int((s * 100).rounded()))"
        let resolvedFooterHeight = (measuredCompletionFooterKey == footerMeasureKey && measuredCompletionFooterHeight > 0)
            ? measuredCompletionFooterHeight
            : estimatedFooterHeight

        let maxPopupHeight = max(80, editorSize.height - 8)
        let maxListHeight = max(rowHeight + 6, maxPopupHeight - 1 - resolvedFooterHeight)
        let clampedListHeight = min(listHeight, maxListHeight)
        let totalHeight = clampedListHeight + 1 + resolvedFooterHeight

        let spaceBelow = editorSize.height - anchor.maxY - 6
        let spaceAbove = anchor.minY - 6
        let placeAbove = (spaceBelow < totalHeight && spaceAbove > spaceBelow)

        let rawY = placeAbove ? (anchor.minY - totalHeight - 3) : (anchor.maxY + 3)
        let clampedY = max(4, min(rawY, max(4, editorSize.height - totalHeight - 4)))
        let clampedX = max(6, min(anchor.minX, max(6, editorSize.width - popupWidth - 6)))

        return VStack(spacing: 0) {
            ScrollViewReader { scrollProxy in
                ScrollView(.vertical, showsIndicators: items.count > 7 || clampedListHeight < listHeight) {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                            autocompleteRow(item: item, index: idx, rowHeight: rowHeight)
                                .id(item.id)
                        }
                    }
                    .padding(.vertical, 3)
                    .padding(.horizontal, 3)
                }
                .frame(height: clampedListHeight)
                .onChange(of: completionController.selectedIndex) { _, newIdx in
                    if items.indices.contains(newIdx) {
                        scrollProxy.scrollTo(items[newIdx].id, anchor: .center)
                    }
                }
            }

            Rectangle()
                .fill(Color.white.opacity(0.10))
                .frame(height: 1)

            // Full wrapped description + keyboard legend footer (single-line when compact)
            Group {
                if fitsSingleLine {
                    HStack(spacing: 8) {
                        Text(detailText)
                            .font(workspace.uiFont(10.5))
                            .foregroundStyle(theme.mutedTextColor)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        Text(legendText)
                            .font(workspace.uiFont(9.5, weight: .medium))
                            .foregroundStyle(theme.mutedTextColor.opacity(0.75))
                            .fixedSize()
                    }
                    .padding(.horizontal, footerHorizontalPadding)
                    .padding(.vertical, 4)
                    .frame(minHeight: compactFooterHeight)
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(detailText)
                            .font(workspace.uiFont(10.5))
                            .foregroundStyle(theme.mutedTextColor)
                            .lineSpacing(1.5)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        HStack {
                            Spacer(minLength: 0)
                            Text(legendText)
                                .font(workspace.uiFont(9.5, weight: .medium))
                                .foregroundStyle(theme.mutedTextColor.opacity(0.75))
                                .fixedSize()
                        }
                    }
                    .padding(.horizontal, footerHorizontalPadding)
                    .padding(.vertical, 6)
                }
            }
            .background(theme.surfaceColor.opacity(reduceTransparency ? 0.94 : 0.48))
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { newHeight in
                guard newHeight > 0 else { return }
                if measuredCompletionFooterKey != footerMeasureKey
                    || abs(measuredCompletionFooterHeight - newHeight) > 0.5 {
                    measuredCompletionFooterKey = footerMeasureKey
                    measuredCompletionFooterHeight = newHeight
                }
            }
        }
        .frame(width: popupWidth)
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .marsFloatingGlass(
            theme: theme,
            style: glassStyle,
            cornerRadius: 11,
            tintOpacityOverride: min(0.84, glassStyle.floatingTintOpacity + 0.14),
            shadowRadius: 18,
            shadowY: 8
        )
        .offset(x: clampedX, y: clampedY)
    }

    private func autocompleteRow(item: MipsCompletionItem, index: Int, rowHeight: CGFloat) -> some View {
        let isSelected = (index == completionController.selectedIndex)
        let isHovered = (hoveredCompletionId == item.id)
        let kindColor = badgeColor(item.kind)
        let displayParts = splitCompletionDisplay(item)

        return HStack(spacing: 7) {
            Text(shortKindBadge(item.kind))
                .font(workspace.monoFont(9.0, weight: .bold))
                .foregroundStyle(kindColor)
                .frame(width: 24 * s, alignment: .center)
                .padding(.vertical, 1.5)
                .background(kindColor.opacity(0.18), in: RoundedRectangle(cornerRadius: 3.5, style: .continuous))

            Text(displayParts.primary)
                .font(workspace.monoFont(12.0, weight: .semibold))
                .foregroundStyle(isSelected ? Color.white : theme.textColor)
                .lineLimit(1)

            if let hint = displayParts.operandHint {
                Text(hint)
                    .font(workspace.monoFont(11.0, weight: .regular))
                    .foregroundStyle(isSelected ? Color.white.opacity(0.78) : theme.mutedTextColor)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer(minLength: 4)

            if isSelected {
                Text("⇥")
                    .font(.system(size: 10 * s, weight: .semibold, design: .rounded))
                    .foregroundStyle(theme.accentColor)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(theme.accentColor.opacity(0.20))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(theme.accentColor.opacity(0.45), lineWidth: 0.75)
                    )
            }
        }
        .padding(.horizontal, 6)
        .frame(height: rowHeight)
        .background(
            RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                .fill(
                    isSelected
                        ? theme.accentColor.opacity(0.28)
                        : (isHovered ? Color.white.opacity(0.08) : Color.clear)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                .strokeBorder(isSelected ? theme.accentColor.opacity(0.46) : Color.clear, lineWidth: 0.75)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering {
                hoveredCompletionId = item.id
            } else if hoveredCompletionId == item.id {
                hoveredCompletionId = nil
            }
        }
        .onTapGesture {
            completionController.accept(item: item)
        }
    }

    private func splitCompletionDisplay(_ item: MipsCompletionItem) -> (primary: String, operandHint: String?) {
        let title = item.title
        let token = item.insertText
        if title.count > token.count && title.lowercased().hasPrefix(token.lowercased()) {
            let rest = String(title.dropFirst(token.count)).trimmingCharacters(in: .whitespaces)
            return (token, rest.isEmpty ? nil : rest)
        }
        if let firstSpace = token.firstIndex(where: { $0.isWhitespace }) {
            let primary = String(token[..<firstSpace])
            let rest = String(token[firstSpace...]).trimmingCharacters(in: .whitespaces)
            return (primary, rest.isEmpty ? nil : rest)
        }
        return (token, nil)
    }

    private func shortKindBadge(_ kind: MipsCompletionItem.Kind) -> String {
        switch kind {
        case .basicInstruction: return "op"
        case .pseudoInstruction: return "ext"
        case .directive: return "dir"
        case .register: return "reg"
        case .label: return "lbl"
        }
    }

    private func badgeColor(_ kind: MipsCompletionItem.Kind) -> Color {
        switch kind {
        case .basicInstruction: return Color(hex: theme.opcodeHex)
        case .pseudoInstruction: return theme.accentColor
        case .directive: return Color(hex: theme.directiveHex)
        case .register: return Color(hex: theme.registerHex)
        case .label: return Color(hex: theme.labelHex)
        }
    }

    private var emptyEditorState: some View {
        ZStack {
            MarsAmbientAuraBackground(theme: theme, glassStyle: glassStyle)

            VStack(spacing: 16) {
                MarsGlassIconBadge(
                    systemName: "cpu",
                    tint: theme.accentColor,
                    size: 58 * s,
                    iconSize: 26 * s,
                    cornerRadius: 16
                )

                VStack(spacing: 6) {
                    Text("No MIPS File Open")
                        .font(workspace.uiFont(18, weight: .semibold))
                    Text("Create a new assembly program, pick a starter template, or open an existing .asm / .s file.")
                        .font(workspace.uiFont(12.5))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 360 * s)
                }

                GlassEffectContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        Button {
                            workspace.newDocument()
                        } label: {
                            Label("New File", systemImage: "doc.badge.plus")
                                .foregroundStyle(theme.prominentForeground(for: controlActiveState))
                        }
                        .buttonStyle(.glassProminent)

                        Button("Open File…") { workspace.openFilePanel() }
                            .buttonStyle(.glass)

                        Button("Templates…") { workspace.showTemplateSheet = true }
                            .buttonStyle(.glass)
                    }
                }

                HStack(spacing: 14) {
                    Text("⌘N New")
                    Text("•")
                    Text("⌘O Open")
                    Text("•")
                    Text("⇧⌘N Templates")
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

// MARK: - AppKit NSTextView Bridge (Pooled Sessions, Incremental NSTextStorageDelegate Highlighting, Inline Completions)

struct MipsTextViewRepresentable: NSViewRepresentable {
    @Bindable var document: MarsDocument
    let isEditorActive: Bool
    let settings: MarsSettingsModel
    let theme: MarsTheme
    let themeRevision: Int
    let errors: [AssemblerErrorItem]
    let liveDiagnostics: [MipsLiveDiagnostic]
    let breakpointLines: Set<Int>
    let breakpointsEnabled: Bool
    let activePCLine: Int?
    let showFindBar: Bool
    let findQuery: String
    let replaceQuery: String
    let findCaseSensitive: Bool
    let findTriggerToken: Int
    let findForward: Bool
    let replaceTriggerToken: Int
    let replaceAllTriggerToken: Int
    let formatTriggerToken: Int
    let pendingQuickFix: PendingQuickFixRequest?
    let instructions: [InstructionDoc]
    let directives: [DirectiveDoc]
    let completionController: MipsCompletionController
    let onUserEdited: () -> Void
    let onToggleBreakpoint: (Int) -> Void
    let onFindMatchesChanged: (Int, Int) -> Void
    let onRequestFormat: () -> Void
    let onFormatRemapBreakpoints: (MipsFormatResult, UndoManager?) -> Void
    let onFormatCompleted: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> MipsEditorHostView {
        let hostView = MipsEditorHostView(frame: .zero)
        context.coordinator.hostView = hostView
        context.coordinator.attachSession(for: document, in: hostView)
        return hostView
    }

    func updateNSView(_ hostView: MipsEditorHostView, context: Context) {
        let coord = context.coordinator
        coord.parent = self
        coord.hostView = hostView

        if coord.activeDocumentId != document.id {
            coord.attachSession(for: document, in: hostView)
        }

        guard let session = coord.currentSession else { return }
        let textView = session.textView
        let scrollView = session.scrollView
        let rulerView = session.rulerView

        if textView.isEditable != isEditorActive {
            textView.isEditable = isEditorActive
        }
        if !isEditorActive {
            completionController.clear()
            if textView.window?.firstResponder === textView {
                textView.window?.makeFirstResponder(nil)
            }
            textView.suspendCursorAnimations()
        }

        let appearanceKey = "\(theme.id)|\(themeRevision)|\(settings.glassStyle.rawValue)|\(settings.editorFontFamily)|\(settings.editorFontSize)|\(settings.uiScale)|\(settings.editorTabSize)|\(settings.autoIndent)|\(settings.highlightCurrentLine)|\(settings.showLineNumbers)|\(settings.cursorStyle.rawValue)|\(settings.cursorBlinkMode.rawValue)|\(settings.cursorTrailStyle.rawValue)|\(settings.keystrokeFXStyle.rawValue)|\(settings.cursorGlowIntensity.rawValue)|\(settings.typingEffectsEnabled)|\(settings.smoothCursorEnabled)|\(settings.cursorTrailEnabled)|\(settings.keystrokeGlowEnabled)|\(settings.activeLineGlowEnabled)|\(settings.cursorJumpPingEnabled)|\(settings.syntaxAdaptiveCaretEnabled)"
        if session.lastAppearanceKey != appearanceKey {
            session.lastAppearanceKey = appearanceKey
            scrollView.backgroundColor = theme.canvasNSColor
            scrollView.rulersVisible = settings.showLineNumbers
            textView.applyAppearance(theme: theme, settings: settings)
            rulerView.applyAppearance(theme: theme, settings: settings)
            rulerView.updateRuleThicknessIfNeeded()
        }

        if !coord.isUpdatingFromTextView && textView.string != document.content {
            let savedRange = textView.selectedRange()
            textView.string = document.content
            textView.undoManager?.removeAllActions()
            textView.invalidateLineOffsetsCache()
            session.lastContentSnapshot = document.content
            coord.applySyntaxHighlighting(in: nil)
            let clamped = NSRange(location: min(savedRange.location, (document.content as NSString).length), length: 0)
            textView.setSelectedRange(clamped)
            textView.updateMatchedParens()
            textView.invalidateSelectionVisuals()
            textView.refreshCursorTarget(immediate: true)
            coord.recomputeSearchMatches(notifyAsync: true)
            rulerView.updateRuleThicknessIfNeeded()
            rulerView.needsDisplay = true
        }

        let styleKey = "\(theme.id)|\(themeRevision)|\(settings.editorFontFamily)|\(settings.editorFontSize)|\(settings.uiScale)"
        if session.lastStyleKey != styleKey {
            session.lastStyleKey = styleKey
            coord.applySyntaxHighlighting(in: nil)
            textView.refreshCursorTarget(immediate: true)
            rulerView.updateRuleThicknessIfNeeded()
            rulerView.needsDisplay = true
        }

        coord.updateDiagnostics(errors: errors, live: liveDiagnostics)
        coord.updateBreakpoints(lines: breakpointLines, enabled: breakpointsEnabled)
        if rulerView.activePCLine != activePCLine {
            rulerView.activePCLine = activePCLine
            rulerView.needsDisplay = true
        }
        coord.syncSearchHighlightsIfNeeded(notifyAsync: true)

        if !settings.popupInstructionGuidance || !isEditorActive {
            if completionController.isVisible || !completionController.items.isEmpty {
                completionController.clear()
            }
        } else if completionController.isVisible {
            let cfgKey = "\(settings.suggestionMode.rawValue)|\(settings.popupPrefixLength)|\(settings.extendedAssembler)|\(instructions.count)|\(directives.count)"
            if completionController.lastEvaluatedConfigKey != cfgKey {
                coord.refreshCompletionsIfActive()
            }
        }

        if session.lastJumpToken != document.pendingJumpToken, let line = document.pendingJumpLine {
            session.lastJumpToken = document.pendingJumpToken
            coord.jumpToLine(line)
        }

        if let qf = pendingQuickFix, coord.lastHandledQuickFixToken != qf.token {
            coord.lastHandledQuickFixToken = qf.token
            session.lastQuickFixToken = qf.token
            coord.applyUndoSafeQuickFix(qf.diagnostic)
        }

        if coord.lastFindToken != findTriggerToken {
            coord.lastFindToken = findTriggerToken
            coord.performFind(forward: findForward)
        }
        if coord.lastReplaceToken != replaceTriggerToken {
            coord.lastReplaceToken = replaceTriggerToken
            coord.performReplaceCurrent()
        }
        if coord.lastReplaceAllToken != replaceAllTriggerToken {
            coord.lastReplaceAllToken = replaceAllTriggerToken
            coord.performReplaceAll()
        }
        if coord.lastFormatToken != formatTriggerToken {
            coord.lastFormatToken = formatTriggerToken
            let targetDocId = document.id
            DispatchQueue.main.async {
                guard coord.activeDocumentId == targetDocId else { return }
                coord.performFormatDocument()
            }
        }
    }

    static func dismantleNSView(_ hostView: MipsEditorHostView, coordinator: Coordinator) {
        coordinator.detachFromHost()
        hostView.detachCurrent()
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate, NSTextStorageDelegate {
        var parent: MipsTextViewRepresentable
        weak var hostView: MipsEditorHostView?
        var currentSession: MipsEditorViewPool.PooledSession?
        var activeDocumentId: UUID?

        var isUpdatingFromTextView = false
        var isApplyingSyntaxAttributes = false
        var lastFindToken: Int = 0
        var lastReplaceToken: Int = 0
        var lastReplaceAllToken: Int = 0
        var lastFormatToken: Int = 0
        var lastHandledQuickFixToken: Int = 0
        var lastSearchQueryKey: String = ""

        nonisolated(unsafe) private var observedClipView: NSClipView?

        private static let sharedParagraphStyle: NSParagraphStyle = {
            let p = NSMutableParagraphStyle()
            p.lineHeightMultiple = 1.24
            return p
        }()

        var textView: MipsNSTextView? { currentSession?.textView }
        var rulerView: LineNumberRulerView? { currentSession?.rulerView }
        var scrollView: NSScrollView? { currentSession?.scrollView }

        init(_ parent: MipsTextViewRepresentable) {
            self.parent = parent
            self.lastFindToken = parent.findTriggerToken
            self.lastReplaceToken = parent.replaceTriggerToken
            self.lastReplaceAllToken = parent.replaceAllTriggerToken
            self.lastFormatToken = parent.formatTriggerToken
            self.lastHandledQuickFixToken = parent.pendingQuickFix?.token ?? 0
            super.init()
        }

        deinit {
            if let clip = observedClipView {
                NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: clip)
            }
            NotificationCenter.default.removeObserver(self)
        }

        func detachFromHost() {
            if let clip = observedClipView {
                NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: clip)
                observedClipView = nil
            }
            if let session = currentSession {
                if session.textView.delegate === self {
                    session.textView.delegate = nil
                }
                if session.textView.textStorage?.delegate === self {
                    session.textView.textStorage?.delegate = nil
                }
                if session.textView.completionController === parent.completionController {
                    session.textView.completionController = nil
                }
                session.rulerView.onToggleBreakpoint = nil
                session.textView.onRequestFormat = nil
                session.textView.suspendCursorAnimations()
            }
            parent.completionController.onAcceptItem = nil
            currentSession = nil
            activeDocumentId = nil
        }

        func attachSession(for doc: MarsDocument, in hostView: MipsEditorHostView) {
            // Detach previous session cleanly without destroying its undo stack or scroll state
            if let oldClip = observedClipView {
                NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: oldClip)
                observedClipView = nil
            }
            if let prev = currentSession {
                if prev.textView.delegate === self { prev.textView.delegate = nil }
                if prev.textView.textStorage?.delegate === self { prev.textView.textStorage?.delegate = nil }
                prev.textView.completionController = nil
                prev.rulerView.onToggleBreakpoint = nil
                prev.textView.onRequestFormat = nil
                prev.textView.suspendCursorAnimations()
            }

            let session = MipsEditorViewPool.shared.session(for: doc, theme: parent.theme, settings: parent.settings)
            currentSession = session
            activeDocumentId = doc.id

            let tv = session.textView
            let sv = session.scrollView
            let ruler = session.rulerView

            tv.delegate = self
            tv.textStorage?.delegate = self
            tv.completionController = parent.completionController
            tv.onFocusLost = { [weak self] in
                guard let self else { return }
                if self.parent.completionController.isVisible {
                    self.parent.completionController.dismiss(forPrefix: nil)
                }
            }
            tv.onRequestFormat = { [weak self] in
                self?.parent.onRequestFormat()
            }
            ruler.onToggleBreakpoint = { [weak self] line in
                self?.parent.onToggleBreakpoint(line)
            }
            parent.completionController.onAcceptItem = { [weak self] item in
                self?.acceptCompletion(item)
            }

            hostView.attach(sv)

            let clipView = sv.contentView
            clipView.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(boundsDidChange(_:)),
                name: NSView.boundsDidChangeNotification,
                object: clipView
            )
            observedClipView = clipView

            // First-time highlight if this session was freshly created
            let styleKey = "\(parent.theme.id)|\(parent.themeRevision)|\(parent.settings.editorFontFamily)|\(parent.settings.editorFontSize)|\(parent.settings.uiScale)"
            if session.lastStyleKey.isEmpty {
                session.lastStyleKey = styleKey
                applySyntaxHighlighting(in: nil)
            }

            ruler.updateRuleThicknessIfNeeded()
            tv.updateMatchedParens()
            tv.updateSymbolOccurrences(suppressed: parent.showFindBar && !parent.findQuery.isEmpty)
            tv.invalidateSelectionVisuals()
            tv.refreshCursorTarget(immediate: true)
            lastSearchQueryKey = ""
            syncSearchHighlightsIfNeeded(notifyAsync: true)
            updateCursorLocation(asyncIfNeeded: true)
        }

        @objc func boundsDidChange(_ notification: Notification) {
            rulerView?.needsDisplay = true
            currentSession?.textView.invalidateStaleLineHighlightsIfVisible()
            if parent.completionController.isVisible {
                updateCompletionAnchorRect()
            }
        }

        // MARK: - NSTextStorageDelegate (Incremental Syntax Highlighting on Typing, Paste, Delete, Replace & Undo/Redo)

        nonisolated func textStorage(
            _ textStorage: NSTextStorage,
            didProcessEditing editedMask: NSTextStorageEditActions,
            range editedRange: NSRange,
            changeInLength delta: Int
        ) {
            guard editedMask.contains(.editedCharacters) else { return }
            MainActor.assumeIsolated {
                guard !self.isApplyingSyntaxAttributes,
                      let storage = self.textView?.textStorage else { return }
                let text = storage.string
                let ns = text as NSString
                let totalLen = ns.length
                guard totalLen > 0 else { return }

                let safeLoc = max(0, min(editedRange.location, totalLen))
                let safeLen = max(0, min(editedRange.length, totalLen - safeLoc))
                let lineRange = ns.lineRange(for: NSRange(location: safeLoc, length: safeLen))

                self.isApplyingSyntaxAttributes = true
                defer { self.isApplyingSyntaxAttributes = false }
                self.applySyntaxAttributesDirect(to: storage, text: text, targetRange: lineRange)
            }
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = textView, let session = currentSession else { return }
            tv.invalidateLineOffsetsCache()
            let currentText = tv.string
            if currentText != session.lastContentSnapshot {
                session.lastContentSnapshot = currentText
                isUpdatingFromTextView = true
                parent.document.content = currentText
                parent.document.isDirty = true
                isUpdatingFromTextView = false
                parent.onUserEdited()
            }

            updateCursorLocation(asyncIfNeeded: false)
            tv.updateMatchedParens()
            tv.updateSymbolOccurrences(suppressed: parent.showFindBar && !parent.findQuery.isEmpty)
            tv.invalidateSelectionVisuals()
            tv.refreshCursorTarget(immediate: false)
            rulerView?.updateRuleThicknessIfNeeded()
            rulerView?.needsDisplay = true
            recomputeSearchMatches(notifyAsync: false)
            updateCompletionsAndAnchor()
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let tv = textView else { return }
            let previousLine = parent.document.cursorLine
            updateCursorLocation(asyncIfNeeded: false)
            tv.updateMatchedParens()
            tv.updateSymbolOccurrences(suppressed: parent.showFindBar && !parent.findQuery.isEmpty)
            tv.invalidateSelectionVisuals()
            tv.refreshCursorTarget(immediate: false)
            if parent.document.cursorLine != previousLine {
                rulerView?.needsDisplay = true
            }
            if parent.showFindBar && !parent.findQuery.isEmpty {
                updateCurrentMatchIndexOnly(notifyAsync: false)
            }
            updateCompletionsAndAnchor()
        }

        // MARK: - Inline Completions & Caret Anchor Tracking

        func refreshCompletionsIfActive() {
            updateCompletionsAndAnchor()
        }

        private func updateCompletionsAndAnchor() {
            guard let tv = textView else { return }
            guard tv.selectedRange().length == 0 else {
                if parent.completionController.isVisible || !parent.completionController.items.isEmpty {
                    parent.completionController.dismiss(forPrefix: nil)
                }
                return
            }
            guard tv.window?.firstResponder === tv else {
                if parent.completionController.isVisible {
                    parent.completionController.dismiss(forPrefix: nil)
                }
                return
            }

            let beforeCaret = tv.currentLineBeforeCaret()
            parent.completionController.update(
                beforeCaret: beforeCaret,
                source: tv.string,
                documentId: parent.document.id,
                settings: parent.settings,
                instructions: parent.instructions,
                directives: parent.directives
            )

            if !parent.completionController.items.isEmpty {
                updateCompletionAnchorRect()
            } else if parent.completionController.anchorRectInEditor != .zero {
                parent.completionController.anchorRectInEditor = .zero
            }
        }

        func updateCompletionAnchorRect() {
            guard let tv = textView, let host = hostView, let sv = scrollView else {
                parent.completionController.anchorRectInEditor = .zero
                return
            }
            let tokenRectInTV = tv.computeCurrentTokenAnchorRect()
            guard tokenRectInTV.height > 0 else {
                parent.completionController.anchorRectInEditor = .zero
                return
            }
            // Hide if the token line is scrolled out of the visible viewport
            let visibleInTV = tv.visibleRect
            guard visibleInTV.intersects(tokenRectInTV) else {
                parent.completionController.anchorRectInEditor = .zero
                return
            }
            let rectInHost = host.convert(tokenRectInTV, from: tv)
            let rulerWidth = sv.rulersVisible ? (sv.verticalRulerView?.frame.width ?? 0) : 0
            let clippedX = max(rulerWidth, rectInHost.minX)
            let clamped = CGRect(x: clippedX, y: rectInHost.minY, width: rectInHost.width, height: rectInHost.height)
            if parent.completionController.anchorRectInEditor != clamped {
                parent.completionController.anchorRectInEditor = clamped
            }
        }

        func acceptCompletion(_ item: MipsCompletionItem) {
            guard let tv = textView else { return }
            let ns = tv.string as NSString
            let loc = min(tv.selectedRange().location, ns.length)
            var start = loc
            while start > 0 {
                let c = ns.character(at: start - 1)
                if let scalar = UnicodeScalar(c),
                   CharacterSet.alphanumerics.contains(scalar) || scalar == "." || scalar == "_" || scalar == "$" {
                    start -= 1
                } else {
                    break
                }
            }
            let replaceRange = NSRange(location: start, length: loc - start)
            var insertion = item.insertText
            if item.expectsOperandSpace {
                let nextIdx = NSMaxRange(replaceRange)
                let nextIsSpace: Bool
                if nextIdx < ns.length {
                    let nextChar = ns.character(at: nextIdx)
                    nextIsSpace = (nextChar == 32 || nextChar == 9) // ' ' or '\t'
                } else {
                    nextIsSpace = false
                }
                if !nextIsSpace {
                    insertion += " "
                }
            }

            if tv.shouldChangeText(in: replaceRange, replacementString: insertion) {
                tv.replaceCharacters(in: replaceRange, with: insertion)
                tv.undoManager?.setActionName("Autocomplete")
                tv.didChangeText()
                tv.spawnAutocompleteFX()
                let newPrefix = tv.currentLineBeforeCaret()
                parent.completionController.dismissAfterAccept(newBeforeCaret: newPrefix)
                tv.window?.makeFirstResponder(tv)
            }
        }

        // MARK: - Diagnostics & Breakpoints

        func updateDiagnostics(errors: [AssemblerErrorItem], live: [MipsLiveDiagnostic]) {
            guard let session = currentSession else { return }
            var hasher = Hasher()
            hasher.combine(errors.count)
            for e in errors {
                hasher.combine(e.line)
                hasher.combine(e.isWarning)
                hasher.combine(e.message)
            }
            hasher.combine(live.count)
            for d in live {
                hasher.combine(d.line)
                hasher.combine(d.column)
                hasher.combine(d.length)
                hasher.combine(d.code)
                hasher.combine(d.message)
            }
            let sig = hasher.finalize()
            guard sig != session.lastDiagnosticsSignature else { return }
            session.lastDiagnosticsSignature = sig

            var errLines = Set<Int>()
            var warnLines = Set<Int>()
            var hintLines = Set<Int>()
            var messagesByLine: [Int: [String]] = [:]

            func addMsg(_ msg: String, line: Int) {
                var list = messagesByLine[line] ?? []
                if !list.contains(msg) {
                    list.append(msg)
                    messagesByLine[line] = list
                }
            }

            for e in errors where e.line > 0 {
                if e.isWarning { warnLines.insert(e.line) } else { errLines.insert(e.line) }
                addMsg(e.message, line: e.line)
            }
            for d in live {
                switch d.severity {
                case .error: errLines.insert(d.line)
                case .warning: warnLines.insert(d.line)
                case .hint: hintLines.insert(d.line)
                }
                let detail = d.suggestion.map { "\(d.message) (\($0))" } ?? d.message
                addMsg("[\(d.code)] \(detail)", line: d.line)
            }

            session.rulerView.errorLines = errLines
            session.rulerView.warningLines = warnLines
            session.rulerView.hintLines = hintLines
            session.rulerView.diagnosticMessagesByLine = messagesByLine.mapValues { $0.joined(separator: "\n") }
            session.rulerView.needsDisplay = true

            session.textView.liveDiagnostics = live
            session.textView.needsDisplay = true
        }

        func updateBreakpoints(lines: Set<Int>, enabled: Bool) {
            guard let session = currentSession else { return }
            var hasher = Hasher()
            hasher.combine(enabled)
            for l in lines.sorted() {
                hasher.combine(l)
            }
            let sig = hasher.finalize()
            guard sig != session.lastBreakpointsSignature else { return }
            session.lastBreakpointsSignature = sig

            session.rulerView.breakpointLines = lines
            session.rulerView.breakpointsEnabled = enabled
            session.rulerView.needsDisplay = true
        }

        // MARK: - Cursor Location (O(log N) via Cached Line Offsets)

        private func updateCursorLocation(asyncIfNeeded: Bool) {
            guard let tv = textView else { return }
            let ns = tv.string as NSString
            let sel = tv.selectedRange()
            let loc = min(sel.location, ns.length)
            let line = tv.lineNumber(forUTF16Offset: loc)
            let lineStart = tv.lineStartUTF16Offset(forLine: line)
            let col = max(1, (loc - lineStart) + 1)
            let selLen = max(0, min(sel.length, ns.length - loc))
            let selLines: Int
            if selLen > 0 {
                let endOffset = max(loc, min(ns.length, loc + selLen - 1))
                let endLine = tv.lineNumber(forUTF16Offset: endOffset)
                selLines = max(1, endLine - line + 1)
            } else {
                selLines = 0
            }
            let doc = parent.document

            if doc.cursorLine != line || doc.cursorColumn != col || doc.selectionLength != selLen || doc.selectedLineCount != selLines {
                if asyncIfNeeded {
                    DispatchQueue.main.async {
                        if doc.cursorLine != line { doc.cursorLine = line }
                        if doc.cursorColumn != col { doc.cursorColumn = col }
                        if doc.selectionLength != selLen { doc.selectionLength = selLen }
                        if doc.selectedLineCount != selLines { doc.selectedLineCount = selLines }
                    }
                } else {
                    if doc.cursorLine != line { doc.cursorLine = line }
                    if doc.cursorColumn != col { doc.cursorColumn = col }
                    if doc.selectionLength != selLen { doc.selectionLength = selLen }
                    if doc.selectedLineCount != selLines { doc.selectedLineCount = selLines }
                }
            }
        }

        // MARK: - Undo-Safe Quick Fix

        func applyUndoSafeQuickFix(_ diag: MipsLiveDiagnostic) {
            guard let tv = textView, let replacement = diag.replacementToken else { return }
            let ns = tv.string as NSString
            guard diag.line >= 1 else { return }
            let lineStart = tv.lineStartUTF16Offset(forLine: diag.line)
            guard lineStart <= ns.length else { return }
            let lineRange = ns.lineRange(for: NSRange(location: min(lineStart, max(0, ns.length - 1)), length: 0))
            // Exclude trailing line breaks from line bounds
            var lineEnd = NSMaxRange(lineRange)
            while lineEnd > lineStart {
                let c = ns.character(at: lineEnd - 1)
                if c == 10 || c == 13 { lineEnd -= 1 } else { break }
            }
            let start = max(lineStart, min(lineEnd, lineStart + max(0, diag.column - 1)))
            let len = max(0, min(lineEnd - start, diag.length))
            guard len > 0 else { return }
            let replaceRange = NSRange(location: start, length: len)

            if let expected = diag.expectedToken, !expected.isEmpty {
                let currentSlice = ns.substring(with: replaceRange)
                guard currentSlice == expected else { return }
            }

            if tv.shouldChangeText(in: replaceRange, replacementString: replacement) {
                tv.replaceCharacters(in: replaceRange, with: replacement)
                tv.undoManager?.setActionName("Quick Fix")
                tv.didChangeText()
                let newCaret = NSRange(location: start + (replacement as NSString).length, length: 0)
                tv.setSelectedRange(newCaret)
                tv.scrollRangeToVisible(newCaret)
                tv.refreshCursorTarget(immediate: false)
                tv.spawnAutocompleteFX()
                tv.window?.makeFirstResponder(tv)
            }
        }

        // MARK: - Jump to Line (Zero-Length Caret + Brief Line Flash)

        func jumpToLine(_ lineNumber: Int) {
            guard let tv = textView else { return }
            let ns = tv.string as NSString
            let targetLine = max(1, min(lineNumber, tv.lineCount()))
            let start = min(tv.lineStartUTF16Offset(forLine: targetLine), ns.length)
            let lineRange: NSRange
            if ns.length == 0 {
                lineRange = NSRange(location: 0, length: 0)
            } else if start >= ns.length {
                lineRange = NSRange(location: ns.length, length: 0)
            } else {
                lineRange = ns.lineRange(for: NSRange(location: start, length: 0))
            }

            var lineEnd = NSMaxRange(lineRange)
            while lineEnd > lineRange.location {
                let ch = ns.character(at: lineEnd - 1)
                if ch == 10 || ch == 13 { lineEnd -= 1 } else { break }
            }

            var firstNonWS = lineRange.location
            while firstNonWS < lineEnd {
                let ch = ns.character(at: firstNonWS)
                if ch == 32 || ch == 9 {
                    firstNonWS += 1
                } else {
                    break
                }
            }
            if firstNonWS >= lineEnd {
                firstNonWS = lineRange.location
            }

            let caretRange = NSRange(location: min(firstNonWS, ns.length), length: 0)
            tv.setSelectedRange(caretRange)
            tv.scrollRangeToVisible(lineRange)
            let contentRange = NSRange(location: lineRange.location, length: max(0, lineEnd - lineRange.location))
            if contentRange.length > 0 {
                tv.showFindIndicator(for: contentRange)
            }
            tv.refreshCursorTarget(immediate: false)
            tv.spawnJumpPing()
            tv.window?.makeFirstResponder(tv)
        }

        // MARK: - Find & Replace + Persistent Search Match Highlights

        func syncSearchHighlightsIfNeeded(notifyAsync: Bool) {
            let key = "\(parent.showFindBar)|\(parent.findCaseSensitive)|\(parent.findQuery)"
            guard key != lastSearchQueryKey else { return }
            lastSearchQueryKey = key
            recomputeSearchMatches(notifyAsync: notifyAsync)
            textView?.updateSymbolOccurrences(suppressed: parent.showFindBar && !parent.findQuery.isEmpty)
            textView?.invalidateSelectionVisuals()
        }

        func recomputeSearchMatches(notifyAsync: Bool) {
            guard let tv = textView else { return }
            guard parent.showFindBar && !parent.findQuery.isEmpty else {
                if !tv.searchMatchRanges.isEmpty {
                    tv.searchMatchRanges = []
                    tv.needsDisplay = true
                }
                reportFindMatchStats(current: 0, total: 0, async: notifyAsync)
                return
            }

            let ns = tv.string as NSString
            let options: NSString.CompareOptions = parent.findCaseSensitive ? [] : [.caseInsensitive]
            var matches: [NSRange] = []
            var searchStart = 0
            while searchStart < ns.length {
                let found = ns.range(of: parent.findQuery, options: options, range: NSRange(location: searchStart, length: ns.length - searchStart))
                if found.location == NSNotFound || found.length == 0 {
                    break
                }
                matches.append(found)
                searchStart = NSMaxRange(found)
                if matches.count >= 5_000 { break }
            }

            if tv.searchMatchRanges != matches {
                tv.searchMatchRanges = matches
                tv.needsDisplay = true
            }
            updateCurrentMatchIndexOnly(notifyAsync: notifyAsync)
        }

        private func updateCurrentMatchIndexOnly(notifyAsync: Bool) {
            guard let tv = textView else { return }
            let matches = tv.searchMatchRanges
            guard !matches.isEmpty else {
                reportFindMatchStats(current: 0, total: 0, async: notifyAsync)
                return
            }
            let sel = tv.selectedRange()
            let idx = matches.firstIndex(where: { NSEqualRanges($0, sel) })
                ?? matches.firstIndex(where: { sel.location >= $0.location && sel.location <= NSMaxRange($0) })
            let oneBased = idx.map { $0 + 1 } ?? 0
            reportFindMatchStats(current: oneBased, total: matches.count, async: notifyAsync)
        }

        private func reportFindMatchStats(current: Int, total: Int, async: Bool) {
            let callback = parent.onFindMatchesChanged
            if async {
                DispatchQueue.main.async {
                    callback(current, total)
                }
            } else {
                callback(current, total)
            }
        }

        func performFind(forward: Bool) {
            guard let tv = textView, !parent.findQuery.isEmpty else { return }
            recomputeSearchMatches(notifyAsync: true)
            let ns = tv.string as NSString
            guard ns.length > 0 else { return }
            let options: NSString.CompareOptions = parent.findCaseSensitive ? [] : [.caseInsensitive]
            let sel = tv.selectedRange()

            var found = NSRange(location: NSNotFound, length: 0)
            if forward {
                let start = min(NSMaxRange(sel), ns.length)
                found = ns.range(of: parent.findQuery, options: options, range: NSRange(location: start, length: ns.length - start))
                if found.location == NSNotFound {
                    found = ns.range(of: parent.findQuery, options: options, range: NSRange(location: 0, length: ns.length))
                }
            } else {
                let revOpts = options.union(.backwards)
                found = ns.range(of: parent.findQuery, options: revOpts, range: NSRange(location: 0, length: sel.location))
                if found.location == NSNotFound {
                    found = ns.range(of: parent.findQuery, options: revOpts, range: NSRange(location: 0, length: ns.length))
                }
            }
            if found.location != NSNotFound {
                tv.setSelectedRange(found)
                tv.scrollRangeToVisible(found)
                tv.showFindIndicator(for: found)
                tv.needsDisplay = true
                updateCurrentMatchIndexOnly(notifyAsync: true)
            }
        }

        func performReplaceCurrent() {
            guard let tv = textView, !parent.findQuery.isEmpty else { return }
            let sel = tv.selectedRange()
            let ns = tv.string as NSString
            if sel.length > 0 && NSMaxRange(sel) <= ns.length {
                let selectedText = ns.substring(with: sel)
                let match = parent.findCaseSensitive
                    ? (selectedText == parent.findQuery)
                    : (selectedText.caseInsensitiveCompare(parent.findQuery) == .orderedSame)
                if match {
                    if tv.shouldChangeText(in: sel, replacementString: parent.replaceQuery) {
                        tv.replaceCharacters(in: sel, with: parent.replaceQuery)
                        tv.undoManager?.setActionName("Replace")
                        tv.didChangeText()
                    }
                    performFind(forward: true)
                    return
                }
            }
            performFind(forward: true)
        }

        func performReplaceAll() {
            guard let tv = textView, !parent.findQuery.isEmpty else { return }
            let options: String.CompareOptions = parent.findCaseSensitive ? [] : [.caseInsensitive]
            let original = tv.string
            let replaced = original.replacingOccurrences(of: parent.findQuery, with: parent.replaceQuery, options: options)
            // Guard against no-op undo entries when nothing matched!
            guard replaced != original else { return }

            let savedOrigin = scrollView?.contentView.bounds.origin
            let savedCaret = tv.selectedRange().location
            let fullRange = NSRange(location: 0, length: (original as NSString).length)
            if tv.shouldChangeText(in: fullRange, replacementString: replaced) {
                tv.replaceCharacters(in: fullRange, with: replaced)
                tv.undoManager?.setActionName("Replace All")
                tv.didChangeText()

                let newLen = (tv.string as NSString).length
                let clampedLoc = max(0, min(savedCaret, newLen))
                tv.setSelectedRange(NSRange(location: clampedLoc, length: 0))
                if let origin = savedOrigin, let clip = scrollView?.contentView {
                    let maxY = max(0, tv.bounds.height - clip.bounds.height)
                    let maxX = max(0, tv.bounds.width - clip.bounds.width)
                    let clampedOrigin = NSPoint(x: max(0, min(origin.x, maxX)), y: max(0, min(origin.y, maxY)))
                    clip.scroll(to: clampedOrigin)
                    scrollView?.reflectScrolledClipView(clip)
                }
                tv.refreshCursorTarget(immediate: true)
            }
        }

        // MARK: - Undo-Safe MIPS Code Formatting

        func performFormatDocument() {
            guard let tv = textView, tv.isEditable, parent.isEditorActive else { return }
            let original = tv.string
            let options = MipsFormatOptions(indentWidth: parent.settings.editorTabSize)
            let result = MipsFormatter.formatWithMetadata(original, options: options)

            guard result.didChange else {
                parent.onFormatCompleted(false)
                return
            }

            if parent.completionController.isVisible || !parent.completionController.items.isEmpty {
                parent.completionController.dismiss(forPrefix: nil)
            }

            let origNS = original as NSString
            let oldSel = tv.selectedRange()
            let oldCaretLoc = max(0, min(oldSel.location, origNS.length))
            let origLine = tv.lineNumber(forUTF16Offset: oldCaretLoc)
            let origLineStart = tv.lineStartUTF16Offset(forLine: origLine)
            let origLineRange: NSRange = origNS.length > 0
                ? origNS.lineRange(for: NSRange(location: min(origLineStart, origNS.length - 1), length: 0))
                : NSRange(location: 0, length: 0)
            var origLineEnd = NSMaxRange(origLineRange)
            while origLineEnd > origLineRange.location {
                let ch = origNS.character(at: origLineEnd - 1)
                if ch == 10 || ch == 13 { origLineEnd -= 1 } else { break }
            }
            let prefixBeforeCaretLen = max(0, min(oldCaretLoc - origLineRange.location, origLineEnd - origLineRange.location))
            let prefixBeforeCaret = prefixBeforeCaretLen > 0
                ? origNS.substring(with: NSRange(location: origLineRange.location, length: prefixBeforeCaretLen))
                : ""
            let wasAtEndOfLine = (oldCaretLoc >= origLineEnd && origLineEnd > origLineRange.location)
            let wasInLeadingWhitespace = prefixBeforeCaret.allSatisfy { $0 == " " || $0 == "\t" }
            // On a split `label: instr` line, keep cursor on the label line if caret was on or before `:`.
            let preferFirstSplitLine = !prefixBeforeCaret.contains(":")

            let savedOrigin = scrollView?.contentView.bounds.origin
            let clipBounds = scrollView?.contentView.bounds ?? .zero
            var caretViewportDeltaY: CGFloat? = nil
            if let lm = tv.layoutManager, let tc = tv.textContainer {
                let safeCharIdx = min(oldCaretLoc, max(0, origNS.length - 1))
                let glyphRange = lm.glyphRange(forCharacterRange: NSRange(location: safeCharIdx, length: 0), actualCharacterRange: nil)
                let lineRect = lm.boundingRect(forGlyphRange: glyphRange, in: tc).offsetBy(
                    dx: tv.textContainerOrigin.x,
                    dy: tv.textContainerOrigin.y
                )
                if !clipBounds.isEmpty && lineRect.maxY >= clipBounds.minY && lineRect.minY <= clipBounds.maxY {
                    caretViewportDeltaY = lineRect.minY - clipBounds.minY
                }
            }

            let fullRange = NSRange(location: 0, length: origNS.length)
            let undoMgr = tv.undoManager
            undoMgr?.beginUndoGrouping()
            var applied = false
            if tv.shouldChangeText(in: fullRange, replacementString: result.formatted) {
                tv.replaceCharacters(in: fullRange, with: result.formatted)
                tv.didChangeText()
                parent.onFormatRemapBreakpoints(result, undoMgr)
                undoMgr?.setActionName("Format Code")
                applied = true
            }
            undoMgr?.endUndoGrouping()
            guard applied else { return }

            let newNS = tv.string as NSString
            let targetLine = max(1, min(result.mappedLine(for: origLine, preferFirst: preferFirstSplitLine), tv.lineCount()))
            let newLineStart = min(tv.lineStartUTF16Offset(forLine: targetLine), newNS.length)
            let newLineRange: NSRange
            if newNS.length == 0 {
                newLineRange = NSRange(location: 0, length: 0)
            } else if newLineStart >= newNS.length {
                newLineRange = NSRange(location: newNS.length, length: 0)
            } else {
                newLineRange = newNS.lineRange(for: NSRange(location: newLineStart, length: 0))
            }
            var newLineEnd = NSMaxRange(newLineRange)
            while newLineEnd > newLineRange.location {
                let ch = newNS.character(at: newLineEnd - 1)
                if ch == 10 || ch == 13 { newLineEnd -= 1 } else { break }
            }
            var firstNonWS = newLineRange.location
            while firstNonWS < newLineEnd {
                let ch = newNS.character(at: firstNonWS)
                if ch == 32 || ch == 9 { firstNonWS += 1 } else { break }
            }

            let newCaretLoc: Int
            if wasAtEndOfLine {
                newCaretLoc = newLineEnd
            } else if wasInLeadingWhitespace {
                newCaretLoc = firstNonWS
            } else {
                let origTrimmedLen = max(1, origLineEnd - origLineRange.location)
                let newLineLen = newLineEnd - newLineRange.location
                let fraction = Double(prefixBeforeCaretLen) / Double(origTrimmedLen)
                let scaled = Int((fraction * Double(newLineLen)).rounded())
                newCaretLoc = max(firstNonWS, min(newLineEnd, newLineRange.location + scaled))
            }

            let newCaret = NSRange(location: max(0, min(newCaretLoc, newNS.length)), length: 0)
            tv.setSelectedRange(newCaret)

            if let clip = scrollView?.contentView {
                if let deltaY = caretViewportDeltaY, let lm = tv.layoutManager, let tc = tv.textContainer {
                    lm.ensureLayout(forCharacterRange: NSRange(location: 0, length: min(newNS.length, newCaret.location + 1)))
                    let safeIdx = min(newCaret.location, max(0, newNS.length - 1))
                    let glyphRange = lm.glyphRange(forCharacterRange: NSRange(location: safeIdx, length: 0), actualCharacterRange: nil)
                    let newLineRect = lm.boundingRect(forGlyphRange: glyphRange, in: tc).offsetBy(
                        dx: tv.textContainerOrigin.x,
                        dy: tv.textContainerOrigin.y
                    )
                    let maxY = max(0, tv.bounds.height - clip.bounds.height)
                    let maxX = max(0, tv.bounds.width - clip.bounds.width)
                    let desiredY = max(0, min(newLineRect.minY - deltaY, maxY))
                    let desiredX = max(0, min(savedOrigin?.x ?? 0, maxX))
                    clip.scroll(to: NSPoint(x: desiredX, y: desiredY))
                    scrollView?.reflectScrolledClipView(clip)
                } else if let origin = savedOrigin {
                    let maxY = max(0, tv.bounds.height - clip.bounds.height)
                    let maxX = max(0, tv.bounds.width - clip.bounds.width)
                    clip.scroll(to: NSPoint(x: max(0, min(origin.x, maxX)), y: max(0, min(origin.y, maxY))))
                    scrollView?.reflectScrolledClipView(clip)
                }
            }

            // Dismiss any autocomplete re-triggered by selection/text change during formatting
            if parent.completionController.isVisible || !parent.completionController.items.isEmpty {
                parent.completionController.dismiss(forPrefix: nil)
            }
            tv.refreshCursorTarget(immediate: true)
            parent.onFormatCompleted(true)
        }

        // MARK: - Syntax Highlighting

        func applySyntaxHighlighting(in range: NSRange? = nil) {
            guard let tv = textView, let storage = tv.textStorage else { return }
            let text = tv.string
            let totalLen = (text as NSString).length
            let targetRange: NSRange
            if let r = range {
                let loc = max(0, min(r.location, totalLen))
                let len = max(0, min(r.length, totalLen - loc))
                targetRange = NSRange(location: loc, length: len)
            } else {
                targetRange = NSRange(location: 0, length: totalLen)
            }

            let scaledSize = CGFloat(parent.settings.editorFontSize * parent.settings.uiScale)
            let font = MarsFonts.nsMonoFont(family: parent.settings.editorFontFamily, size: scaledSize, weight: .regular)
            let para = Self.sharedParagraphStyle

            if targetRange.length > 0 {
                isApplyingSyntaxAttributes = true
                defer { isApplyingSyntaxAttributes = false }
                storage.beginEditing()
                applySyntaxAttributesDirect(to: storage, text: text, targetRange: targetRange)
                storage.endEditing()
            }

            tv.typingAttributes = [
                .font: font,
                .foregroundColor: parent.theme.textNSColor,
                .paragraphStyle: para
            ]
        }

        private func applySyntaxAttributesDirect(to storage: NSTextStorage, text: String, targetRange: NSRange) {
            guard targetRange.length > 0 else { return }
            let scaledSize = CGFloat(parent.settings.editorFontSize * parent.settings.uiScale)
            let font = MarsFonts.nsMonoFont(family: parent.settings.editorFontFamily, size: scaledSize, weight: .regular)
            let boldFont = MarsFonts.nsMonoFont(family: parent.settings.editorFontFamily, size: scaledSize, weight: .semibold)
            let theme = parent.theme
            let para = Self.sharedParagraphStyle

            storage.setAttributes([
                .font: font,
                .foregroundColor: theme.textNSColor,
                .paragraphStyle: para
            ], range: targetRange)

            MipsSyntaxHighlighter.apply(
                to: storage,
                text: text,
                range: targetRange,
                font: font,
                boldFont: boldFont,
                commentColor: theme.commentNSColor,
                directiveColor: theme.directiveNSColor,
                opcodeColor: theme.opcodeNSColor,
                registerColor: theme.registerNSColor,
                labelColor: theme.labelNSColor,
                stringColor: theme.stringNSColor,
                numberColor: theme.numberNSColor
            )
        }
    }
}

// MARK: - Syntax Highlighter (Column-0 & 1-Letter Opcodes, Scientific Numbers, Unclosed Strings, Font-Safe Comments)

enum MipsSyntaxHighlighter {
    private static let labelRegex = try! NSRegularExpression(pattern: #"(?m)^[ \t]*([A-Za-z_][A-Za-z0-9_.$]*):"#, options: [])
    private static let directiveRegex = try! NSRegularExpression(pattern: #"(?<![A-Za-z0-9_])\.[A-Za-z_][A-Za-z0-9_]*"#, options: [])
    private static let registerRegex = try! NSRegularExpression(pattern: #"\$(?:zero|at|v[01]|a[0-3]|t[0-9]|s[0-7]|k[01]|gp|sp|fp|ra|f(?:3[01]|[12]?[0-9])|3[01]|[12]?[0-9])\b"#, options: [])
    private static let numberRegex = try! NSRegularExpression(pattern: #"(?<![A-Za-z0-9_$.])(?:-?0[xX][0-9a-fA-F]+|-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)\b"#, options: [])
    private static let opcodeRegex = try! NSRegularExpression(pattern: #"(?m)^(?:[ \t]*[A-Za-z_][A-Za-z0-9_.$]*:[ \t]*|[ \t]*)([A-Za-z][A-Za-z0-9_.]{0,12})\b(?!:)"#, options: [])
    private static let stringOrCommentRegex = try! NSRegularExpression(pattern: #"("(?:\\.|[^"\\\n])*"?|'(?:\\.|[^'\\\n])*'|#[^\n]*)"#, options: [])

    static func apply(
        to storage: NSTextStorage,
        text: String,
        range: NSRange,
        font: NSFont,
        boldFont: NSFont,
        commentColor: NSColor,
        directiveColor: NSColor,
        opcodeColor: NSColor,
        registerColor: NSColor,
        labelColor: NSColor,
        stringColor: NSColor,
        numberColor: NSColor
    ) {
        let ns = text as NSString
        guard range.length > 0 && NSMaxRange(range) <= ns.length else { return }

        opcodeRegex.enumerateMatches(in: text, range: range) { m, _, _ in
            if let m { storage.addAttributes([.foregroundColor: opcodeColor, .font: boldFont], range: m.range(at: 1)) }
        }
        directiveRegex.enumerateMatches(in: text, range: range) { m, _, _ in
            if let m { storage.addAttributes([.foregroundColor: directiveColor, .font: boldFont], range: m.range) }
        }
        labelRegex.enumerateMatches(in: text, range: range) { m, _, _ in
            if let m { storage.addAttributes([.foregroundColor: labelColor, .font: boldFont], range: m.range(at: 1)) }
        }
        numberRegex.enumerateMatches(in: text, range: range) { m, _, _ in
            if let m { storage.addAttribute(.foregroundColor, value: numberColor, range: m.range) }
        }
        registerRegex.enumerateMatches(in: text, range: range) { m, _, _ in
            if let m { storage.addAttribute(.foregroundColor, value: registerColor, range: m.range) }
        }
        // Single-pass left-to-right scan for strings (including unclosed EOL strings) & comments;
        // reset BOTH .foregroundColor AND .font so bold never leaks into comments or strings!
        stringOrCommentRegex.enumerateMatches(in: text, range: range) { m, _, _ in
            guard let m else { return }
            let firstChar = ns.character(at: m.range.location)
            let color = (firstChar == 35) ? commentColor : stringColor // '#' == 35
            storage.addAttributes([.foregroundColor: color, .font: font], range: m.range)
        }
    }
}

// MARK: - Zero-Idle-CPU GPU Caret & Transient ProMotion FX Overlay

final class CursorEffectsOverlayView: NSView {
    enum KeystrokeKind {
        case insert
        case delete
        case newline
        case autocomplete
    }

    private enum ParticleGlyph {
        case spark
        case prism(rotation: CGFloat, spin: CGFloat)
        case bitZero
        case bitOne
    }

    private struct SparkParticle {
        var x: CGFloat
        var y: CGFloat
        var vx: CGFloat
        var vy: CGFloat
        var gravity: CGFloat
        var life: CGFloat
        var maxLife: CGFloat
        var size: CGFloat
        var color: NSColor
        var glyph: ParticleGlyph
    }

    private struct KeyGlowRipple {
        var center: CGPoint
        var life: CGFloat
        var maxLife: CGFloat
        var maxRadius: CGFloat
        var strokedOnly: Bool
        var lineWidth: CGFloat
        var color: NSColor
    }

    private struct TrailSample {
        var rect: CGRect
        var age: CGFloat
        var maxAge: CGFloat
    }

    private struct GhostEcho {
        var rect: CGRect
        var age: CGFloat
        var maxAge: CGFloat
        var color: NSColor
    }

    private struct BeamSegment {
        var start: CGPoint
        var end: CGPoint
        var thickness: CGFloat
        var age: CGFloat
        var maxAge: CGFloat
        var color: NSColor
    }

    private struct LineSweepFlash {
        var origin: CGPoint
        var width: CGFloat
        var height: CGFloat
        var age: CGFloat
        var maxAge: CGFloat
        var color: NSColor
    }

    private struct JumpPing {
        var center: CGPoint
        var age: CGFloat
        var maxAge: CGFloat
        var maxRadius: CGFloat
        var color: NSColor
    }

    var cursorStyle: MarsCursorStyle = .bar {
        didSet { if oldValue != cursorStyle { updateCaretLayerAppearance() } }
    }
    var blinkMode: MarsCursorBlinkMode = .smoothPulse {
        didSet { if oldValue != blinkMode { updateIdleBlinkState() } }
    }
    var trailStyle: MarsCursorTrailStyle = .comet {
        didSet {
            if oldValue != trailStyle {
                trailSamples.removeAll(keepingCapacity: true)
                ghostEchoes.removeAll(keepingCapacity: true)
                beams.removeAll(keepingCapacity: true)
                invalidateFXDirtyRect()
            }
        }
    }
    var keystrokeFXStyle: MarsKeystrokeFXStyle = .ember
    var glowIntensity: MarsCursorGlowIntensity = .balanced {
        didSet { if oldValue != glowIntensity { updateCaretLayerAppearance() } }
    }
    var effectsMasterEnabled: Bool = true {
        didSet {
            if !effectsMasterEnabled { clearTransientFX() }
            updateCaretLayerAppearance()
            updateIdleBlinkState()
        }
    }
    var smoothCursorEnabled: Bool = true
    var cursorTrailEnabled: Bool = true
    var keystrokeGlowEnabled: Bool = true
    var jumpPingEnabled: Bool = true
    var isPreviewMode: Bool = false

    var accentColor: NSColor = NSColor(hex: 0xFF6B47) {
        didSet {
            if oldValue != accentColor {
                updateCaretLayerAppearance()
            }
        }
    }
    var secondaryAccentColor: NSColor = NSColor(hex: 0xFF5A36)
    var syntaxPalette: [NSColor] = [
        NSColor(hex: 0xFF7B54),
        NSColor(hex: 0xFFC56C),
        NSColor(hex: 0x5CE1E6),
        NSColor(hex: 0xD685FF)
    ]

    var isFocused: Bool = false {
        didSet {
            if oldValue != isFocused {
                handleActivityStateChanged()
            }
        }
    }

    override var isHidden: Bool {
        didSet {
            if isHidden {
                suspendAllAnimations()
            } else {
                handleActivityStateChanged()
            }
        }
    }

    private let cursorLayer = CALayer()
    private let coreHighlightLayer = CALayer()
    private var currentRect: CGRect = .zero
    private var previousRect: CGRect = .zero
    private var trailingTopRect: CGRect = .zero
    private var trailingBottomRect: CGRect = .zero
    private var targetRect: CGRect = .zero
    private var glideVelocity: CGPoint = .zero
    private var lastDrawnFXDirtyRect: CGRect = .null
    private var hasInitializedRect = false
    private var trailAlpha: CGFloat = 0
    private var trailSamples: [TrailSample] = []
    private var ghostEchoes: [GhostEcho] = []
    private var beams: [BeamSegment] = []
    private var lineSweeps: [LineSweepFlash] = []
    private var jumpPings: [JumpPing] = []
    private var particles: [SparkParticle] = []
    private var ripples: [KeyGlowRipple] = []

    nonisolated(unsafe) private var displayLinkObj: CADisplayLink?
    nonisolated(unsafe) private var classicBlinkTimer: Timer?
    nonisolated(unsafe) private var windowObservers: [NSObjectProtocol] = []
    nonisolated(unsafe) private var appObservers: [NSObjectProtocol] = []
    nonisolated(unsafe) private var workspaceObservers: [NSObjectProtocol] = []
    private var lastFrameTimestamp: CFTimeInterval = 0
    private var classicBlinkVisible: Bool = true

    private static let pulseAnimationKey = "marsSmoothPulse"
    private static let sharedColorSpace = CGColorSpaceCreateDeviceRGB()

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private var canAnimateAndShowCaret: Bool {
        guard hasInitializedRect, !isHidden else { return false }
        guard let win = window, win.occlusionState.contains(.visible) else { return false }
        if isPreviewMode {
            return NSApp.isActive && win.isVisible
        }
        return isFocused && NSApp.isActive && win.isKeyWindow
    }

    private var hasTransientMotion: Bool {
        guard !reduceMotion else { return false }
        if hasInitializedRect && currentRect != targetRect { return true }
        if trailAlpha > 0.01 { return true }
        if !trailSamples.isEmpty || !ghostEchoes.isEmpty || !beams.isEmpty { return true }
        if !lineSweeps.isEmpty || !jumpPings.isEmpty { return true }
        if !ripples.isEmpty || !particles.isEmpty { return true }
        if abs(glideVelocity.x) > 4 || abs(glideVelocity.y) > 4 { return true }
        return false
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        commonInit()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    deinit {
        displayLinkObj?.invalidate()
        displayLinkObj = nil
        classicBlinkTimer?.invalidate()
        classicBlinkTimer = nil
        for obs in windowObservers { NotificationCenter.default.removeObserver(obs) }
        for obs in appObservers { NotificationCenter.default.removeObserver(obs) }
        for obs in workspaceObservers { NSWorkspace.shared.notificationCenter.removeObserver(obs) }
    }

    private func commonInit() {
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layer?.masksToBounds = false

        cursorLayer.zPosition = 10
        cursorLayer.isHidden = true
        coreHighlightLayer.backgroundColor = NSColor.white.cgColor
        coreHighlightLayer.isHidden = true
        cursorLayer.addSublayer(coreHighlightLayer)
        layer?.addSublayer(cursorLayer)

        installAppObservers()
    }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        removeWindowObservers()
        if newWindow == nil {
            suspendAllAnimations()
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let win = window {
            installWindowObservers(for: win)
            handleActivityStateChanged()
        } else {
            suspendAllAnimations()
        }
    }

    func tearDown() {
        suspendAllAnimations()
        removeWindowObservers()
        for obs in appObservers { NotificationCenter.default.removeObserver(obs) }
        appObservers.removeAll()
        for obs in workspaceObservers { NSWorkspace.shared.notificationCenter.removeObserver(obs) }
        workspaceObservers.removeAll()
    }

    private func installAppObservers() {
        guard appObservers.isEmpty else { return }
        let nc = NotificationCenter.default
        let activeObs = nc.addObserver(forName: NSApplication.didBecomeActiveNotification, object: NSApp, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleActivityStateChanged() }
        }
        let inactiveObs = nc.addObserver(forName: NSApplication.didResignActiveNotification, object: NSApp, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleActivityStateChanged() }
        }
        appObservers = [activeObs, inactiveObs]

        let motionObs = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.reduceMotion {
                    self.clearTransientFX()
                    self.currentRect = self.targetRect
                    self.trailingTopRect = self.targetRect
                    self.trailingBottomRect = self.targetRect
                    self.glideVelocity = .zero
                    self.stopDisplayLink()
                }
                self.updateCaretLayerAppearance()
                self.updateIdleBlinkState()
            }
        }
        workspaceObservers = [motionObs]
    }

    private func installWindowObservers(for win: NSWindow) {
        removeWindowObservers()
        let nc = NotificationCenter.default
        let keyObs = nc.addObserver(forName: NSWindow.didBecomeKeyNotification, object: win, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleActivityStateChanged() }
        }
        let resignObs = nc.addObserver(forName: NSWindow.didResignKeyNotification, object: win, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleActivityStateChanged() }
        }
        let occObs = nc.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: win, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleActivityStateChanged() }
        }
        windowObservers = [keyObs, resignObs, occObs]
    }

    private func removeWindowObservers() {
        for obs in windowObservers {
            NotificationCenter.default.removeObserver(obs)
        }
        windowObservers.removeAll()
    }

    private func handleActivityStateChanged() {
        if !canAnimateAndShowCaret {
            stopDisplayLink()
            stopClassicBlinkTimer()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            cursorLayer.removeAnimation(forKey: Self.pulseAnimationKey)
            cursorLayer.isHidden = true
            CATransaction.commit()
            return
        }

        updateCaretLayerAppearance()
        if hasTransientMotion {
            ensureDisplayLinkRunning()
        } else {
            updateIdleBlinkState()
        }
    }

    func suspendAllAnimations() {
        stopDisplayLink()
        stopClassicBlinkTimer()
        clearTransientFX()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cursorLayer.removeAnimation(forKey: Self.pulseAnimationKey)
        cursorLayer.isHidden = true
        CATransaction.commit()
    }

    private func clearTransientFX() {
        let hadFX = trailAlpha > 0.01
            || !trailSamples.isEmpty
            || !ghostEchoes.isEmpty
            || !beams.isEmpty
            || !lineSweeps.isEmpty
            || !jumpPings.isEmpty
            || !ripples.isEmpty
            || !particles.isEmpty
        trailAlpha = 0
        glideVelocity = .zero
        trailSamples.removeAll()
        ghostEchoes.removeAll()
        beams.removeAll()
        lineSweeps.removeAll()
        jumpPings.removeAll()
        ripples.removeAll()
        particles.removeAll()
        if hadFX {
            invalidateFXDirtyRect()
        }
    }

    func updateTargetRect(_ rect: CGRect, immediate: Bool, allowAutoPing: Bool = true) {
        guard rect.height > 0 else { return }
        let allowGlide = effectsMasterEnabled && smoothCursorEnabled && !reduceMotion && canAnimateAndShowCaret

        if !hasInitializedRect || immediate || !allowGlide {
            let oldRect = currentRect
            let wasInit = hasInitializedRect
            previousRect = rect
            currentRect = rect
            trailingTopRect = rect
            trailingBottomRect = rect
            targetRect = rect
            glideVelocity = .zero
            trailAlpha = 0
            hasInitializedRect = true
            if wasInit && allowAutoPing && effectsMasterEnabled && jumpPingEnabled && !reduceMotion && canAnimateAndShowCaret {
                let dist = hypot(rect.midX - oldRect.midX, rect.midY - oldRect.midY)
                if dist > max(72, rect.height * 3.6) {
                    spawnJumpPing(at: rect)
                }
            }
            updateCaretLayerAppearance()
            if hasTransientMotion && canAnimateAndShowCaret {
                ensureDisplayLinkRunning()
            } else {
                stopDisplayLink()
                updateIdleBlinkState()
            }
        } else {
            let dx = rect.midX - currentRect.midX
            let dy = rect.midY - currentRect.midY
            let dist = hypot(dx, dy)
            if dist > 2.0 {
                previousRect = currentRect
                if cursorTrailEnabled {
                    trailAlpha = min(0.86, max(0.32, dist / 68.0))
                    switch trailStyle {
                    case .comet:
                        let shaped = shapedRect(from: currentRect)
                        trailSamples.append(TrailSample(rect: shaped, age: 0, maxAge: min(0.22, max(0.11, dist / 950.0))))
                        if trailSamples.count > 12 {
                            trailSamples.removeFirst(trailSamples.count - 12)
                        }
                    case .elastic:
                        break
                    case .ghosts:
                        let count = min(5, max(1, Int(dist / max(12, rect.width * 1.4))))
                        for step in 0..<count {
                            let t = CGFloat(step) / CGFloat(max(1, count))
                            let interp = CGRect(
                                x: currentRect.origin.x + (rect.origin.x - currentRect.origin.x) * t,
                                y: currentRect.origin.y + (rect.origin.y - currentRect.origin.y) * t,
                                width: currentRect.width,
                                height: currentRect.height
                            )
                            ghostEchoes.append(GhostEcho(
                                rect: shapedRect(from: interp),
                                age: t * 0.03,
                                maxAge: 0.19 + (1.0 - t) * 0.06,
                                color: accentColor
                            ))
                        }
                        if ghostEchoes.count > 10 {
                            ghostEchoes.removeFirst(ghostEchoes.count - 10)
                        }
                    case .laser:
                        if dist > 6.0 {
                            let fromS = shapedRect(from: currentRect)
                            let toS = shapedRect(from: rect)
                            beams.append(BeamSegment(
                                start: CGPoint(x: fromS.midX, y: fromS.midY),
                                end: CGPoint(x: toS.midX, y: toS.midY),
                                thickness: min(max(3.2, fromS.height * 0.34), 6.5),
                                age: 0,
                                maxAge: min(0.24, max(0.13, dist / 1400.0)),
                                color: accentColor
                            ))
                            if beams.count > 6 {
                                beams.removeFirst(beams.count - 6)
                            }
                        }
                    }
                } else {
                    trailAlpha = 0
                }

                // Auto sonar ping when jumping across several lines or far along a long line
                if allowAutoPing && jumpPingEnabled && (abs(dy) > rect.height * 3.2 || dist > 260) {
                    spawnJumpPing(at: rect)
                }
            }
            targetRect = rect
            if hasTransientMotion {
                pauseIdleBlinkDuringMotion()
                updateCaretLayerAppearance()
                ensureDisplayLinkRunning()
                invalidateFXDirtyRect()
            } else {
                updateCaretLayerAppearance()
                updateIdleBlinkState()
            }
        }
    }

    func spawnJumpPing(at rect: CGRect) {
        guard effectsMasterEnabled && jumpPingEnabled && !reduceMotion && canAnimateAndShowCaret && rect.height > 0 else { return }
        let shaped = shapedRect(from: rect)
        let center = CGPoint(x: shaped.midX, y: shaped.midY)
        jumpPings.append(JumpPing(
            center: center,
            age: 0,
            maxAge: 0.38,
            maxRadius: max(22, rect.height * 1.45),
            color: accentColor
        ))
        if jumpPings.count > 3 {
            jumpPings.removeFirst(jumpPings.count - 3)
        }
        ensureDisplayLinkRunning()
        invalidateFXDirtyRect()
    }

    func spawnKeystrokeFX(at rect: CGRect, kind: KeystrokeKind = .insert) {
        guard effectsMasterEnabled && keystrokeGlowEnabled && !reduceMotion && canAnimateAndShowCaret && rect.height > 0 else { return }
        let shaped = shapedRect(from: rect)
        let c = CGPoint(x: shaped.midX, y: shaped.midY)

        if kind == .newline {
            lineSweeps.append(LineSweepFlash(
                origin: CGPoint(x: rect.minX, y: rect.minY + 1),
                width: max(95, rect.height * 7.5),
                height: max(10, rect.height - 2),
                age: 0,
                maxAge: 0.24,
                color: accentColor
            ))
            if lineSweeps.count > 3 { lineSweeps.removeFirst(lineSweeps.count - 3) }
            ripples.append(KeyGlowRipple(
                center: c,
                life: 0,
                maxLife: 0.24,
                maxRadius: max(13, rect.height * 0.90),
                strokedOnly: true,
                lineWidth: 1.35,
                color: accentColor
            ))
            ensureDisplayLinkRunning()
            invalidateFXDirtyRect()
            return
        }

        if kind == .delete {
            // Subtle inward-contracting sparks on backspace/delete
            for _ in 0..<3 {
                let angle = CGFloat.random(in: 0..<(2 * .pi))
                let dist = CGFloat.random(in: 8...15)
                let sx = c.x + cos(angle) * dist
                let sy = c.y + sin(angle) * dist
                let speed = dist / 0.17
                particles.append(SparkParticle(
                    x: sx, y: sy,
                    vx: -cos(angle) * speed,
                    vy: -sin(angle) * speed,
                    gravity: 0,
                    life: 0,
                    maxLife: 0.17,
                    size: CGFloat.random(in: 1.6...2.4),
                    color: secondaryAccentColor.blended(withFraction: 0.25, of: .white) ?? secondaryAccentColor,
                    glyph: .spark
                ))
            }
            if particles.count > 56 { particles.removeFirst(particles.count - 56) }
            ensureDisplayLinkRunning()
            invalidateFXDirtyRect()
            return
        }

        let isAuto = (kind == .autocomplete)
        switch keystrokeFXStyle {
        case .ember:
            ripples.append(KeyGlowRipple(
                center: c,
                life: 0,
                maxLife: isAuto ? 0.30 : 0.22,
                maxRadius: max(12, rect.height * (isAuto ? 1.25 : 0.88)),
                strokedOnly: false,
                lineWidth: 0,
                color: accentColor
            ))
            let sparkCount = isAuto ? 8 : 5
            for i in 0..<sparkCount {
                let angle = CGFloat.random(in: 0..<(2 * .pi))
                let speed = CGFloat.random(in: isAuto ? 28...76 : 18...56)
                let col = (i % 3 == 0)
                    ? (accentColor.blended(withFraction: 0.45, of: .white) ?? accentColor)
                    : (i % 2 == 0 ? accentColor : secondaryAccentColor)
                particles.append(SparkParticle(
                    x: c.x, y: c.y,
                    vx: cos(angle) * speed,
                    vy: sin(angle) * speed - 14,
                    gravity: 58,
                    life: 0,
                    maxLife: CGFloat.random(in: 0.20...0.36),
                    size: CGFloat.random(in: 1.8...3.1),
                    color: col,
                    glyph: .spark
                ))
            }

        case .ripple:
            ripples.append(KeyGlowRipple(
                center: c,
                life: 0,
                maxLife: isAuto ? 0.34 : 0.26,
                maxRadius: max(14, rect.height * (isAuto ? 1.35 : 0.98)),
                strokedOnly: true,
                lineWidth: isAuto ? 1.7 : 1.35,
                color: accentColor
            ))
            if isAuto {
                ripples.append(KeyGlowRipple(
                    center: c,
                    life: -0.05,
                    maxLife: 0.32,
                    maxRadius: max(18, rect.height * 1.65),
                    strokedOnly: true,
                    lineWidth: 1.0,
                    color: secondaryAccentColor
                ))
            }

        case .prism:
            ripples.append(KeyGlowRipple(
                center: c,
                life: 0,
                maxLife: 0.22,
                maxRadius: max(11, rect.height * 0.78),
                strokedOnly: true,
                lineWidth: 1.1,
                color: accentColor
            ))
            let shardCount = isAuto ? 9 : 5
            let palette = syntaxPalette.isEmpty ? [accentColor] : syntaxPalette
            for i in 0..<shardCount {
                let angle = CGFloat.random(in: 0..<(2 * .pi))
                let speed = CGFloat.random(in: isAuto ? 32...82 : 20...58)
                let col = palette[(i + Int.random(in: 0..<palette.count)) % palette.count]
                particles.append(SparkParticle(
                    x: c.x, y: c.y,
                    vx: cos(angle) * speed,
                    vy: sin(angle) * speed - 10,
                    gravity: 34,
                    life: 0,
                    maxLife: CGFloat.random(in: 0.24...0.40),
                    size: CGFloat.random(in: 2.6...4.0),
                    color: col,
                    glyph: .prism(
                        rotation: CGFloat.random(in: 0..<CGFloat.pi),
                        spin: CGFloat.random(in: -8...8)
                    )
                ))
            }

        case .binary:
            let bitCount = isAuto ? 6 : 3
            for i in 0..<bitCount {
                let spreadX = CGFloat.random(in: -22...22)
                let speedY = CGFloat.random(in: -48 ... -22)
                let isOne = Bool.random()
                let col = (i == 0) ? accentColor : secondaryAccentColor
                particles.append(SparkParticle(
                    x: c.x + CGFloat.random(in: -4...4),
                    y: c.y + CGFloat.random(in: -4...2),
                    vx: spreadX,
                    vy: speedY,
                    gravity: -6,
                    life: 0,
                    maxLife: CGFloat.random(in: 0.30...0.46),
                    size: CGFloat.random(in: 4.4...5.6),
                    color: col,
                    glyph: isOne ? .bitOne : .bitZero
                ))
            }
        }

        if ripples.count > 12 { ripples.removeFirst(ripples.count - 12) }
        if particles.count > 56 { particles.removeFirst(particles.count - 56) }
        ensureDisplayLinkRunning()
        invalidateFXDirtyRect()
    }

    private func updateCaretLayerAppearance() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        guard canAnimateAndShowCaret else {
            cursorLayer.isHidden = true
            return
        }

        var drawRect = shapedRect(from: currentRect)

        // Subtle kinetic velocity stretch while gliding smoothly
        if effectsMasterEnabled && smoothCursorEnabled && !reduceMotion {
            let speedX = min(1.0, abs(glideVelocity.x) / 680.0)
            let speedY = min(1.0, abs(glideVelocity.y) / 680.0)
            switch cursorStyle {
            case .bar, .thickBar:
                let extraW = speedX * 2.2
                let extraH = speedY * 2.6 - speedX * 1.1
                drawRect = CGRect(
                    x: drawRect.minX - (glideVelocity.x > 0 ? extraW * 0.65 : extraW * 0.35),
                    y: drawRect.minY - extraH * 0.5,
                    width: max(1.8, drawRect.width + extraW),
                    height: max(8, drawRect.height + extraH)
                )
            case .underline:
                let extraW = speedX * 3.5
                drawRect = CGRect(
                    x: drawRect.minX - (glideVelocity.x > 0 ? extraW * 0.6 : extraW * 0.4),
                    y: drawRect.minY,
                    width: drawRect.width + extraW,
                    height: drawRect.height
                )
            case .block, .hollowBlock:
                break
            }
        }

        cursorLayer.isHidden = false
        cursorLayer.frame = drawRect

        let showInnerCore = effectsMasterEnabled && !reduceMotion && glowIntensity != .off
        let coreOpacity = Float(glowIntensity.innerCoreOpacity)

        switch cursorStyle {
        case .bar:
            cursorLayer.backgroundColor = accentColor.cgColor
            cursorLayer.borderWidth = 0
            cursorLayer.borderColor = nil
            cursorLayer.cornerRadius = min(drawRect.width, drawRect.height) / 2.0
            coreHighlightLayer.isHidden = !showInnerCore
            if showInnerCore {
                let insetX = max(0.55, (drawRect.width - 0.85) * 0.5)
                coreHighlightLayer.frame = CGRect(
                    x: insetX,
                    y: 2.0,
                    width: max(0.7, drawRect.width - insetX * 2),
                    height: max(2, drawRect.height - 4.0)
                )
                coreHighlightLayer.cornerRadius = coreHighlightLayer.frame.width * 0.5
                coreHighlightLayer.opacity = coreOpacity * 0.85
            }

        case .thickBar:
            cursorLayer.backgroundColor = accentColor.cgColor
            cursorLayer.borderWidth = 0
            cursorLayer.borderColor = nil
            cursorLayer.cornerRadius = min(drawRect.width, drawRect.height) / 2.0
            coreHighlightLayer.isHidden = !showInnerCore
            if showInnerCore {
                coreHighlightLayer.frame = CGRect(
                    x: drawRect.width * 0.30,
                    y: 2.2,
                    width: max(1.0, drawRect.width * 0.40),
                    height: max(2, drawRect.height - 4.4)
                )
                coreHighlightLayer.cornerRadius = coreHighlightLayer.frame.width * 0.5
                coreHighlightLayer.opacity = coreOpacity * 0.72
            }

        case .underline:
            cursorLayer.backgroundColor = accentColor.cgColor
            cursorLayer.borderWidth = 0
            cursorLayer.borderColor = nil
            cursorLayer.cornerRadius = min(drawRect.width, drawRect.height) / 2.0
            coreHighlightLayer.isHidden = !showInnerCore
            if showInnerCore {
                coreHighlightLayer.frame = CGRect(
                    x: 1.5,
                    y: max(0.5, drawRect.height * 0.25),
                    width: max(2, drawRect.width - 3.0),
                    height: max(0.8, drawRect.height * 0.42)
                )
                coreHighlightLayer.cornerRadius = coreHighlightLayer.frame.height * 0.5
                coreHighlightLayer.opacity = coreOpacity * 0.8
            }

        case .block:
            cursorLayer.backgroundColor = accentColor.withAlphaComponent(0.30).cgColor
            cursorLayer.borderColor = accentColor.withAlphaComponent(0.95).cgColor
            cursorLayer.borderWidth = 1.5
            cursorLayer.cornerRadius = 3.5
            coreHighlightLayer.isHidden = !showInnerCore
            if showInnerCore {
                coreHighlightLayer.frame = CGRect(x: 2.0, y: 1.5, width: max(2, drawRect.width - 4.0), height: 1.0)
                coreHighlightLayer.cornerRadius = 0.5
                coreHighlightLayer.opacity = coreOpacity * 0.55
            }

        case .hollowBlock:
            cursorLayer.backgroundColor = accentColor.withAlphaComponent(0.06).cgColor
            cursorLayer.borderColor = accentColor.withAlphaComponent(0.98).cgColor
            cursorLayer.borderWidth = 1.75
            cursorLayer.cornerRadius = 3.5
            coreHighlightLayer.isHidden = true
        }

        if effectsMasterEnabled && !reduceMotion && glowIntensity != .off {
            cursorLayer.shadowColor = accentColor.withAlphaComponent(glowIntensity.shadowAlpha).cgColor
            cursorLayer.shadowRadius = glowIntensity.shadowRadius
            cursorLayer.shadowOpacity = 1.0
            cursorLayer.shadowOffset = .zero
        } else {
            cursorLayer.shadowOpacity = 0
        }
    }

    private func pauseIdleBlinkDuringMotion() {
        stopClassicBlinkTimer()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cursorLayer.removeAnimation(forKey: Self.pulseAnimationKey)
        cursorLayer.opacity = 1.0
        CATransaction.commit()
    }

    private func updateIdleBlinkState() {
        stopClassicBlinkTimer()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cursorLayer.removeAnimation(forKey: Self.pulseAnimationKey)

        guard canAnimateAndShowCaret else {
            cursorLayer.isHidden = true
            CATransaction.commit()
            return
        }

        cursorLayer.isHidden = false
        cursorLayer.opacity = 1.0

        let effectiveBlink: MarsCursorBlinkMode = reduceMotion && blinkMode == .smoothPulse ? .solid : blinkMode
        switch effectiveBlink {
        case .solid:
            CATransaction.commit()

        case .smoothPulse:
            // Pure GPU-composited Core Animation pulse -> ~0% idle CPU!
            let pulse = CABasicAnimation(keyPath: "opacity")
            pulse.fromValue = 1.0
            pulse.toValue = 0.24
            pulse.duration = 0.68
            pulse.autoreverses = true
            pulse.repeatCount = .infinity
            pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            cursorLayer.add(pulse, forKey: Self.pulseAnimationKey)
            CATransaction.commit()

        case .classicBlink:
            CATransaction.commit()
            classicBlinkVisible = true
            let timer = Timer.scheduledTimer(withTimeInterval: 0.53, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    guard self.canAnimateAndShowCaret, !self.hasTransientMotion else {
                        self.stopClassicBlinkTimer()
                        return
                    }
                    self.classicBlinkVisible.toggle()
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    self.cursorLayer.opacity = self.classicBlinkVisible ? 1.0 : 0.0
                    CATransaction.commit()
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            classicBlinkTimer = timer
        }
    }

    private func stopClassicBlinkTimer() {
        classicBlinkTimer?.invalidate()
        classicBlinkTimer = nil
    }

    private func ensureDisplayLinkRunning() {
        guard displayLinkObj == nil, canAnimateAndShowCaret, hasTransientMotion else { return }
        let dl = self.displayLink(target: self, selector: #selector(onDisplayLink(_:)))
        dl.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 120, preferred: 120)
        dl.add(to: .main, forMode: .common)
        lastFrameTimestamp = CACurrentMediaTime()
        displayLinkObj = dl
    }

    func stopDisplayLink() {
        displayLinkObj?.invalidate()
        displayLinkObj = nil
    }

    @objc private func onDisplayLink(_ link: CADisplayLink) {
        guard canAnimateAndShowCaret else {
            stopDisplayLink()
            return
        }
        let now = link.timestamp > 0 ? link.timestamp : CACurrentMediaTime()
        let rawDt = lastFrameTimestamp > 0 ? (now - lastFrameTimestamp) : (1.0 / 120.0)
        lastFrameTimestamp = now
        let dt = CGFloat(max(1.0 / 240.0, min(0.05, rawDt)))
        tick(dt: dt)
    }

    private func computeCurrentFXDirtyBounds() -> CGRect {
        var box = CGRect.null
        func include(_ r: CGRect) {
            guard !r.isNull && !r.isEmpty else { return }
            box = box.isNull ? r : box.union(r)
        }

        if trailAlpha > 0.01 && hasInitializedRect {
            include(shapedRect(from: currentRect))
            include(shapedRect(from: previousRect))
            include(shapedRect(from: trailingTopRect))
            include(shapedRect(from: trailingBottomRect))
        }
        for s in trailSamples {
            include(s.rect)
        }
        for g in ghostEchoes {
            include(g.rect)
        }
        for b in beams {
            let minX = min(b.start.x, b.end.x) - b.thickness * 2
            let minY = min(b.start.y, b.end.y) - b.thickness * 2
            let maxX = max(b.start.x, b.end.x) + b.thickness * 2
            let maxY = max(b.start.y, b.end.y) + b.thickness * 2
            include(CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY))
        }
        for sw in lineSweeps {
            include(CGRect(x: sw.origin.x - 4, y: sw.origin.y - 2, width: sw.width + 8, height: sw.height + 4))
        }
        for jp in jumpPings {
            let rad = jp.maxRadius + 4
            include(CGRect(x: jp.center.x - rad, y: jp.center.y - rad, width: rad * 2, height: rad * 2))
        }
        for r in ripples {
            let rad = r.maxRadius + 3
            include(CGRect(x: r.center.x - rad, y: r.center.y - rad, width: rad * 2, height: rad * 2))
        }
        for pt in particles {
            let sz = pt.size + 4
            include(CGRect(x: pt.x - sz, y: pt.y - sz, width: sz * 2, height: sz * 2))
        }
        return box.isNull ? .null : box.insetBy(dx: -10, dy: -10)
    }

    private func invalidateFXDirtyRect() {
        let currentBox = computeCurrentFXDirtyBounds()
        let dirty: CGRect
        if lastDrawnFXDirtyRect.isNull {
            dirty = currentBox
        } else if currentBox.isNull {
            dirty = lastDrawnFXDirtyRect
        } else {
            dirty = lastDrawnFXDirtyRect.union(currentBox)
        }
        lastDrawnFXDirtyRect = currentBox
        if !dirty.isNull && !dirty.isEmpty {
            setNeedsDisplay(dirty)
        }
    }

    private func tick(dt: CGFloat) {
        var caretMoved = false
        var fxNeedsRedraw = false

        if hasInitializedRect && currentRect != targetRect {
            let oldOrigin = currentRect.origin
            let dx = targetRect.origin.x - currentRect.origin.x
            let dy = targetRect.origin.y - currentRect.origin.y
            let dw = targetRect.width - currentRect.width
            let dh = targetRect.height - currentRect.height
            if abs(dx) > 0.18 || abs(dy) > 0.18 || abs(dw) > 0.18 || abs(dh) > 0.18 {
                let factor: CGFloat = (effectsMasterEnabled && smoothCursorEnabled && !reduceMotion)
                    ? (1.0 - exp(-32.0 * dt))
                    : 1.0
                currentRect.origin.x += dx * factor
                currentRect.origin.y += dy * factor
                currentRect.size.width += dw * factor
                currentRect.size.height += dh * factor
                glideVelocity = CGPoint(
                    x: (currentRect.origin.x - oldOrigin.x) / dt,
                    y: (currentRect.origin.y - oldOrigin.y) / dt
                )
                caretMoved = true

                if effectsMasterEnabled && cursorTrailEnabled && trailStyle == .comet {
                    let shaped = shapedRect(from: currentRect)
                    let shouldAppend: Bool
                    if let last = trailSamples.last {
                        shouldAppend = hypot(shaped.midX - last.rect.midX, shaped.midY - last.rect.midY) > 2.5
                    } else {
                        shouldAppend = true
                    }
                    if shouldAppend {
                        trailSamples.append(TrailSample(rect: shaped, age: 0, maxAge: 0.14))
                        if trailSamples.count > 12 { trailSamples.removeFirst(trailSamples.count - 12) }
                        fxNeedsRedraw = true
                    }
                }
            } else {
                currentRect = targetRect
                glideVelocity = .zero
                caretMoved = true
            }
        } else if abs(glideVelocity.x) > 0.5 || abs(glideVelocity.y) > 0.5 {
            let decay = exp(-28.0 * dt)
            glideVelocity.x *= decay
            glideVelocity.y *= decay
            if abs(glideVelocity.x) <= 4 && abs(glideVelocity.y) <= 4 {
                glideVelocity = .zero
            }
            caretMoved = true
        }

        if trailAlpha > 0.01 {
            trailAlpha *= exp(-16.5 * dt)
            let catchup = 1.0 - exp(-22.0 * dt)
            previousRect.origin.x += (currentRect.origin.x - previousRect.origin.x) * catchup
            previousRect.origin.y += (currentRect.origin.y - previousRect.origin.y) * catchup
            previousRect.size = currentRect.size

            // Asymmetric corner catchup for Neovide-style elastic ribbon
            let movingUp = targetRect.midY < trailingTopRect.midY - 1
            let topRate: CGFloat = movingUp ? 25.0 : 14.5
            let bottomRate: CGFloat = movingUp ? 14.5 : 25.0
            let tf = 1.0 - exp(-topRate * dt)
            let bf = 1.0 - exp(-bottomRate * dt)
            trailingTopRect.origin.x += (currentRect.origin.x - trailingTopRect.origin.x) * tf
            trailingTopRect.origin.y += (currentRect.origin.y - trailingTopRect.origin.y) * tf
            trailingTopRect.size = currentRect.size
            trailingBottomRect.origin.x += (currentRect.origin.x - trailingBottomRect.origin.x) * bf
            trailingBottomRect.origin.y += (currentRect.origin.y - trailingBottomRect.origin.y) * bf
            trailingBottomRect.size = currentRect.size

            if trailAlpha <= 0.01 {
                trailAlpha = 0
                trailingTopRect = currentRect
                trailingBottomRect = currentRect
            }
            fxNeedsRedraw = true
        } else if trailingTopRect != currentRect || trailingBottomRect != currentRect {
            trailingTopRect = currentRect
            trailingBottomRect = currentRect
        }

        if !trailSamples.isEmpty {
            for i in trailSamples.indices { trailSamples[i].age += dt }
            trailSamples.removeAll { $0.age >= $0.maxAge }
            fxNeedsRedraw = true
        }

        if !ghostEchoes.isEmpty {
            for i in ghostEchoes.indices { ghostEchoes[i].age += dt }
            ghostEchoes.removeAll { $0.age >= $0.maxAge }
            fxNeedsRedraw = true
        }

        if !beams.isEmpty {
            for i in beams.indices { beams[i].age += dt }
            beams.removeAll { $0.age >= $0.maxAge }
            fxNeedsRedraw = true
        }

        if !lineSweeps.isEmpty {
            for i in lineSweeps.indices { lineSweeps[i].age += dt }
            lineSweeps.removeAll { $0.age >= $0.maxAge }
            fxNeedsRedraw = true
        }

        if !jumpPings.isEmpty {
            for i in jumpPings.indices { jumpPings[i].age += dt }
            jumpPings.removeAll { $0.age >= $0.maxAge }
            fxNeedsRedraw = true
        }

        if !ripples.isEmpty {
            for i in ripples.indices { ripples[i].life += dt }
            ripples.removeAll { $0.life >= $0.maxLife }
            fxNeedsRedraw = true
        }

        if !particles.isEmpty {
            let drag = exp(-4.8 * dt)
            for i in particles.indices {
                particles[i].life += dt
                particles[i].x += particles[i].vx * dt
                particles[i].y += particles[i].vy * dt
                particles[i].vy += particles[i].gravity * dt
                particles[i].vx *= drag
                particles[i].vy *= drag
                if case .prism(let rot, let spin) = particles[i].glyph {
                    particles[i].glyph = .prism(rotation: rot + spin * dt, spin: spin * drag)
                }
            }
            particles.removeAll { $0.life >= $0.maxLife }
            fxNeedsRedraw = true
        }

        if caretMoved {
            updateCaretLayerAppearance()
        }
        if fxNeedsRedraw || !lastDrawnFXDirtyRect.isNull {
            invalidateFXDirtyRect()
        }

        // Stop CADisplayLink immediately once all transient motion has settled -> 0.0% idle CPU!
        if !hasTransientMotion {
            stopDisplayLink()
            updateIdleBlinkState()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        // Only transient motion trails, pings, ripples & particles draw here.
        // The caret itself is rendered exclusively by the GPU-composited `cursorLayer`!
        guard hasInitializedRect, !reduceMotion, effectsMasterEnabled,
              let ctx = NSGraphicsContext.current?.cgContext else { return }

        // 1. Newline horizontal sweep flash
        for sw in lineSweeps {
            let p = max(0, min(1, sw.age / sw.maxAge))
            let eased = 1.0 - pow(1.0 - p, 3.0)
            let curW = sw.width * (0.25 + 0.75 * eased)
            let alpha = (1.0 - p) * (1.0 - p) * 0.24
            let rect = CGRect(x: sw.origin.x, y: sw.origin.y, width: curW, height: sw.height)
            guard let grad = CGGradient(
                colorsSpace: Self.sharedColorSpace,
                colors: [
                    sw.color.withAlphaComponent(alpha).cgColor,
                    sw.color.withAlphaComponent(alpha * 0.35).cgColor,
                    sw.color.withAlphaComponent(0.0).cgColor
                ] as CFArray,
                locations: [0.0, 0.45, 1.0]
            ) else { continue }
            ctx.saveGState()
            let clip = CGPath(roundedRect: rect, cornerWidth: 3, cornerHeight: 3, transform: nil)
            ctx.addPath(clip)
            ctx.clip()
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: rect.minX, y: rect.midY),
                end: CGPoint(x: rect.maxX, y: rect.midY),
                options: []
            )
            ctx.restoreGState()
        }

        // 2. Cursor Motion Trails
        if smoothCursorEnabled && cursorTrailEnabled {
            drawCursorTrail(in: ctx)
        }

        // 3. Keystroke Ripples & Particles
        if keystrokeGlowEnabled {
            drawKeystrokeFX(in: ctx)
        }

        // 4. Cursor Jump Sonar Ping (double concentric ring)
        if jumpPingEnabled {
            for jp in jumpPings {
                let p = max(0, min(1, jp.age / jp.maxAge))
                let eased = 1.0 - pow(1.0 - p, 3.5)
                let radius = 4.0 + (jp.maxRadius - 4.0) * eased
                let alpha = (1.0 - p) * (1.0 - p) * 0.68

                ctx.saveGState()
                ctx.setStrokeColor(jp.color.withAlphaComponent(alpha).cgColor)
                ctx.setLineWidth(max(0.8, 2.0 * (1.0 - p * 0.65)))
                ctx.strokeEllipse(in: CGRect(x: jp.center.x - radius, y: jp.center.y - radius, width: radius * 2, height: radius * 2))

                if p > 0.14 {
                    let p2 = min(1, (p - 0.14) / 0.86)
                    let eased2 = 1.0 - pow(1.0 - p2, 3.0)
                    let r2 = 3.0 + (jp.maxRadius * 0.68 - 3.0) * eased2
                    let a2 = (1.0 - p2) * (1.0 - p2) * 0.44
                    ctx.setStrokeColor(NSColor.white.withAlphaComponent(a2).cgColor)
                    ctx.setLineWidth(max(0.6, 1.3 * (1.0 - p2 * 0.5)))
                    ctx.strokeEllipse(in: CGRect(x: jp.center.x - r2, y: jp.center.y - r2, width: r2 * 2, height: r2 * 2))
                }
                ctx.restoreGState()
            }
        }
    }

    private func drawCursorTrail(in ctx: CGContext) {
        let cur = shapedRect(from: currentRect)

        switch trailStyle {
        case .comet:
            var points = trailSamples
            if points.isEmpty && trailAlpha > 0.02 {
                let prev = shapedRect(from: previousRect)
                points = [TrailSample(rect: prev, age: 0.05, maxAge: 0.14)]
            }
            guard !points.isEmpty else { return }
            let allRects: [(rect: CGRect, lifeFrac: CGFloat)] = points.map {
                ($0.rect, max(0, 1.0 - $0.age / $0.maxAge))
            } + [(cur, 1.0)]
            guard allRects.count >= 2 else { return }

            let first = allRects[0].rect
            let last = allRects[allRects.count - 1].rect
            let spanX = abs(last.midX - first.midX)
            let spanY = abs(last.midY - first.midY)
            guard hypot(spanX, spanY) > 1.5 else { return }

            // Build smoothly tapered ribbon polygon (adapts cleanly for both horizontal & pure-vertical jumps!)
            let path = CGMutablePath()
            let count = allRects.count
            let isMostlyVertical = spanY > spanX * 1.15
            if isMostlyVertical {
                for i in 0..<count {
                    let t = CGFloat(i) / CGFloat(count - 1)
                    let r = allRects[i].rect
                    let baseHalfW = max(r.width * 0.5, 2.2)
                    let halfW = max(0.75, baseHalfW * (0.18 + 0.82 * sqrt(t)))
                    let pt = CGPoint(x: r.midX - halfW, y: r.midY)
                    if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                }
                for i in stride(from: count - 1, through: 0, by: -1) {
                    let t = CGFloat(i) / CGFloat(count - 1)
                    let r = allRects[i].rect
                    let baseHalfW = max(r.width * 0.5, 2.2)
                    let halfW = max(0.75, baseHalfW * (0.18 + 0.82 * sqrt(t)))
                    path.addLine(to: CGPoint(x: r.midX + halfW, y: r.midY))
                }
            } else {
                for i in 0..<count {
                    let t = CGFloat(i) / CGFloat(count - 1)
                    let r = allRects[i].rect
                    let halfH = max(1.0, (r.height * 0.5) * (0.18 + 0.82 * sqrt(t)))
                    let pt = CGPoint(x: r.midX, y: r.midY - halfH)
                    if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                }
                for i in stride(from: count - 1, through: 0, by: -1) {
                    let t = CGFloat(i) / CGFloat(count - 1)
                    let r = allRects[i].rect
                    let halfH = max(1.0, (r.height * 0.5) * (0.18 + 0.82 * sqrt(t)))
                    path.addLine(to: CGPoint(x: r.midX, y: r.midY + halfH))
                }
            }
            path.closeSubpath()

            let peakAlpha = min(0.58, max(trailAlpha, allRects.first?.lifeFrac ?? 0) * 0.56)
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            if let grad = CGGradient(
                colorsSpace: Self.sharedColorSpace,
                colors: [
                    secondaryAccentColor.withAlphaComponent(0.0).cgColor,
                    secondaryAccentColor.withAlphaComponent(peakAlpha * 0.45).cgColor,
                    accentColor.withAlphaComponent(peakAlpha).cgColor
                ] as CFArray,
                locations: [0.0, 0.52, 1.0]
            ) {
                ctx.drawLinearGradient(
                    grad,
                    start: CGPoint(x: first.midX, y: first.midY),
                    end: CGPoint(x: last.midX, y: last.midY),
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
            }
            ctx.restoreGState()

            // Delicate bright center spine filament
            ctx.saveGState()
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(peakAlpha * 0.42).cgColor)
            ctx.setLineWidth(1.0)
            ctx.setLineCap(.round)
            ctx.move(to: CGPoint(x: first.midX, y: first.midY))
            for i in 1..<count {
                ctx.addLine(to: CGPoint(x: allRects[i].rect.midX, y: allRects[i].rect.midY))
            }
            ctx.strokePath()
            ctx.restoreGState()

        case .elastic:
            guard trailAlpha > 0.02 else { return }
            let topTrail = shapedRect(from: trailingTopRect)
            let botTrail = shapedRect(from: trailingBottomRect)
            let dist = max(
                hypot(cur.midX - topTrail.midX, cur.minY - topTrail.minY),
                hypot(cur.midX - botTrail.midX, cur.maxY - botTrail.maxY)
            )
            guard dist > 1.8 else { return }

            let path = CGMutablePath()
            let deltaX = abs(cur.midX - (topTrail.midX + botTrail.midX) * 0.5)
            let deltaY = abs(cur.midY - (topTrail.midY + botTrail.midY) * 0.5)
            let tailMid: CGPoint
            if deltaY > deltaX * 1.4 && deltaX < max(4.0, cur.width) {
                // Pure or near-vertical elastic drop stretch
                let anchorY = (cur.midY > topTrail.midY) ? min(topTrail.minY, botTrail.minY) : max(topTrail.maxY, botTrail.maxY)
                let curHalfW = max(cur.width * 0.5, 2.0)
                let tailHalfW = max(0.8, curHalfW * 0.35)
                let tailX = (topTrail.midX + botTrail.midX) * 0.5
                path.move(to: CGPoint(x: tailX - tailHalfW, y: anchorY))
                path.addQuadCurve(
                    to: CGPoint(x: cur.midX - curHalfW, y: cur.midY),
                    control: CGPoint(x: cur.midX - curHalfW * 0.65, y: (anchorY + cur.midY) * 0.5)
                )
                path.addLine(to: CGPoint(x: cur.midX + curHalfW, y: cur.midY))
                path.addQuadCurve(
                    to: CGPoint(x: tailX + tailHalfW, y: anchorY),
                    control: CGPoint(x: cur.midX + curHalfW * 0.65, y: (anchorY + cur.midY) * 0.5)
                )
                path.closeSubpath()
                tailMid = CGPoint(x: tailX, y: anchorY)
            } else {
                let pTopStart = CGPoint(x: topTrail.midX, y: topTrail.minY + 1)
                let pTopEnd = CGPoint(x: cur.midX, y: cur.minY)
                let pBotEnd = CGPoint(x: cur.midX, y: cur.maxY)
                let pBotStart = CGPoint(x: botTrail.midX, y: botTrail.maxY - 1)

                path.move(to: pTopStart)
                path.addQuadCurve(
                    to: pTopEnd,
                    control: CGPoint(x: (pTopStart.x + pTopEnd.x) * 0.5, y: pTopEnd.y)
                )
                path.addLine(to: pBotEnd)
                path.addQuadCurve(
                    to: pBotStart,
                    control: CGPoint(x: (pBotStart.x + pBotEnd.x) * 0.5, y: pBotStart.y)
                )
                path.closeSubpath()
                tailMid = CGPoint(x: (pTopStart.x + pBotStart.x) * 0.5, y: (pTopStart.y + pBotStart.y) * 0.5)
            }
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            if let grad = CGGradient(
                colorsSpace: Self.sharedColorSpace,
                colors: [
                    secondaryAccentColor.withAlphaComponent(trailAlpha * 0.08).cgColor,
                    accentColor.withAlphaComponent(trailAlpha * 0.55).cgColor
                ] as CFArray,
                locations: [0.0, 1.0]
            ) {
                ctx.drawLinearGradient(
                    grad,
                    start: tailMid,
                    end: CGPoint(x: cur.midX, y: cur.midY),
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
            }
            ctx.restoreGState()

        case .ghosts:
            for g in ghostEchoes {
                let p = max(0, min(1, g.age / g.maxAge))
                let alpha = (1.0 - p) * (1.0 - p) * 0.44
                let scaleInset = p * 0.9
                let drawR = g.rect.insetBy(dx: min(scaleInset, g.rect.width * 0.25), dy: min(scaleInset * 1.4, g.rect.height * 0.2))
                let rad = (cursorStyle == .block || cursorStyle == .hollowBlock) ? 3.0 : min(drawR.width, drawR.height) * 0.5
                let cgPath = CGPath(roundedRect: drawR, cornerWidth: rad, cornerHeight: rad, transform: nil)
                ctx.saveGState()
                ctx.addPath(cgPath)
                if cursorStyle == .hollowBlock {
                    ctx.setStrokeColor(g.color.withAlphaComponent(alpha * 1.15).cgColor)
                    ctx.setLineWidth(1.25)
                    ctx.strokePath()
                } else {
                    ctx.setFillColor(g.color.withAlphaComponent(alpha).cgColor)
                    ctx.fillPath()
                }
                ctx.restoreGState()
            }

        case .laser:
            for b in beams {
                let p = max(0, min(1, b.age / b.maxAge))
                let fade = (1.0 - p) * (1.0 - p)
                ctx.saveGState()
                ctx.setLineCap(.round)
                // Soft outer bloom
                ctx.setStrokeColor(b.color.withAlphaComponent(fade * 0.26).cgColor)
                ctx.setLineWidth(b.thickness * (1.8 - p * 0.7))
                ctx.move(to: b.start)
                ctx.addLine(to: b.end)
                ctx.strokePath()
                // Saturated mid beam
                ctx.setStrokeColor(b.color.withAlphaComponent(fade * 0.68).cgColor)
                ctx.setLineWidth(max(1.2, b.thickness * 0.72 * (1.0 - p * 0.4)))
                ctx.move(to: b.start)
                ctx.addLine(to: b.end)
                ctx.strokePath()
                // Crisp white-hot core
                ctx.setStrokeColor(NSColor.white.withAlphaComponent(fade * 0.78).cgColor)
                ctx.setLineWidth(max(0.7, 1.4 * (1.0 - p * 0.5)))
                ctx.move(to: b.start)
                ctx.addLine(to: b.end)
                ctx.strokePath()
                ctx.restoreGState()
            }
        }
    }

    private func drawKeystrokeFX(in ctx: CGContext) {
        for r in ripples where r.life >= 0 {
            let p = min(1, r.life / r.maxLife)
            let eased = 1.0 - pow(1.0 - p, 2.8)
            let radius = r.maxRadius * (0.22 + 0.78 * eased)
            let fade = (1.0 - p) * (1.0 - p)
            ctx.saveGState()
            if r.strokedOnly {
                let circle = CGRect(x: r.center.x - radius, y: r.center.y - radius, width: radius * 2, height: radius * 2)
                ctx.setFillColor(r.color.withAlphaComponent(fade * 0.08).cgColor)
                ctx.fillEllipse(in: circle)
                ctx.setStrokeColor(r.color.withAlphaComponent(fade * 0.65).cgColor)
                ctx.setLineWidth(max(0.6, r.lineWidth * (1.0 - p * 0.45)))
                ctx.strokeEllipse(in: circle)
            } else if let grad = CGGradient(
                colorsSpace: Self.sharedColorSpace,
                colors: [
                    r.color.withAlphaComponent(fade * 0.38).cgColor,
                    r.color.withAlphaComponent(fade * 0.14).cgColor,
                    r.color.withAlphaComponent(0.0).cgColor
                ] as CFArray,
                locations: [0.0, 0.52, 1.0]
            ) {
                ctx.drawRadialGradient(
                    grad,
                    startCenter: r.center,
                    startRadius: 0,
                    endCenter: r.center,
                    endRadius: radius,
                    options: []
                )
            }
            ctx.restoreGState()
        }

        for pt in particles {
            let p = max(0, min(1, pt.life / pt.maxLife))
            let alpha = (1.0 - p) * (1.0 - p * 0.35) * 0.88
            let sz = pt.size * (1.0 - p * 0.42)
            ctx.saveGState()
            switch pt.glyph {
            case .spark:
                let rect = CGRect(x: pt.x - sz / 2, y: pt.y - sz / 2, width: sz, height: sz)
                ctx.setFillColor(pt.color.withAlphaComponent(alpha).cgColor)
                ctx.fillEllipse(in: rect)
                if sz >= 1.8 {
                    let core = sz * 0.42
                    ctx.setFillColor(NSColor.white.withAlphaComponent(alpha * 0.65).cgColor)
                    ctx.fillEllipse(in: CGRect(x: pt.x - core / 2, y: pt.y - core / 2, width: core, height: core))
                }

            case .prism(let rotation, _):
                ctx.translateBy(x: pt.x, y: pt.y)
                ctx.rotate(by: rotation)
                let halfW = sz * 0.56
                let halfH = sz * 0.82
                let diamond = CGMutablePath()
                diamond.move(to: CGPoint(x: 0, y: -halfH))
                diamond.addLine(to: CGPoint(x: halfW, y: 0))
                diamond.addLine(to: CGPoint(x: 0, y: halfH))
                diamond.addLine(to: CGPoint(x: -halfW, y: 0))
                diamond.closeSubpath()
                ctx.addPath(diamond)
                ctx.setFillColor(pt.color.withAlphaComponent(alpha * 0.85).cgColor)
                ctx.fillPath()
                ctx.addPath(diamond)
                ctx.setStrokeColor(NSColor.white.withAlphaComponent(alpha * 0.50).cgColor)
                ctx.setLineWidth(0.55)
                ctx.strokePath()

            case .bitZero:
                // Vector-drawn crisp '0' glyph (zero font allocation per 120Hz frame)
                let w = sz * 0.66
                let h = sz
                let oval = CGRect(x: pt.x - w * 0.5, y: pt.y - h * 0.5, width: w, height: h)
                ctx.setStrokeColor(pt.color.withAlphaComponent(alpha * 0.82).cgColor)
                ctx.setLineWidth(0.95)
                ctx.addPath(CGPath(roundedRect: oval, cornerWidth: w * 0.48, cornerHeight: w * 0.48, transform: nil))
                ctx.strokePath()

            case .bitOne:
                // Vector-drawn crisp '1' glyph
                let halfH = sz * 0.5
                ctx.setStrokeColor(pt.color.withAlphaComponent(alpha * 0.88).cgColor)
                ctx.setLineWidth(1.0)
                ctx.setLineCap(.round)
                ctx.move(to: CGPoint(x: pt.x - sz * 0.22, y: pt.y - halfH * 0.55))
                ctx.addLine(to: CGPoint(x: pt.x, y: pt.y - halfH))
                ctx.addLine(to: CGPoint(x: pt.x, y: pt.y + halfH))
                ctx.strokePath()
            }
            ctx.restoreGState()
        }
    }

    private func shapedRect(from cell: CGRect) -> CGRect {
        switch cursorStyle {
        case .bar:
            return CGRect(x: cell.minX, y: cell.minY + 1, width: 2.2, height: max(10, cell.height - 2))
        case .thickBar:
            return CGRect(x: cell.minX, y: cell.minY + 1, width: 4.2, height: max(10, cell.height - 2))
        case .block, .hollowBlock:
            return CGRect(x: cell.minX, y: cell.minY + 1, width: max(8.5, cell.width), height: max(10, cell.height - 2))
        case .underline:
            return CGRect(x: cell.minX, y: cell.maxY - 3.2, width: max(9.5, cell.width), height: 3.0)
        }
    }
}

// MARK: - Interactive Live Cursor & FX Playground (Used in Settings & Appearance Popover)

struct CursorFXInteractivePreview: NSViewRepresentable {
    let theme: MarsTheme
    let settings: MarsSettingsModel
    let triggerToken: Int
    let triggerKind: PreviewTriggerKind
    let compact: Bool

    enum PreviewTriggerKind {
        case typeStep
        case longJump
        case newlineSweep
    }

    func makeNSView(context: Context) -> PreviewCanvasView {
        let v = PreviewCanvasView()
        v.apply(theme: theme, settings: settings, compact: compact)
        return v
    }

    func updateNSView(_ nsView: PreviewCanvasView, context: Context) {
        nsView.apply(theme: theme, settings: settings, compact: compact)
        if context.coordinator.lastToken != triggerToken {
            context.coordinator.lastToken = triggerToken
            nsView.triggerDemo(triggerKind)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(lastToken: triggerToken)
    }

    final class Coordinator {
        var lastToken: Int
        init(lastToken: Int) { self.lastToken = lastToken }
    }

    final class PreviewCanvasView: NSView {
        private let overlay = CursorEffectsOverlayView()
        private var currentTheme: MarsTheme = MarsTheme.builtIn[0]
        private var currentSettings: MarsSettingsModel = MarsSettingsModel()
        private var isCompact: Bool = false
        private var sampleAttrString = NSAttributedString()
        private var charWidth: CGFloat = 8
        private var lineHeight: CGFloat = 18
        private var caretColumn: Int = 14
        private var caretRow: Int = 0
        private var didInitCaret = false

        private let sampleLines = [
            "main: addi $t0, $zero, 42  # click!",
            "      sw   $t0, 0($sp)"
        ]

        override var isFlipped: Bool { true }

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            layer?.masksToBounds = true
            overlay.isPreviewMode = true
            overlay.isFocused = true
            overlay.autoresizingMask = [.width, .height]
            overlay.frame = bounds
            addSubview(overlay)
        }

        required init?(coder: NSCoder) { fatalError() }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            if newWindow == nil {
                overlay.suspendAllAnimations()
            }
        }

        override func layout() {
            super.layout()
            overlay.frame = bounds
            if bounds.width > 20 && bounds.height > 16 {
                overlay.updateTargetRect(rectFor(row: caretRow, col: caretColumn), immediate: !didInitCaret, allowAutoPing: false)
                didInitCaret = true
            }
        }

        func apply(theme: MarsTheme, settings: MarsSettingsModel, compact: Bool) {
            currentTheme = theme
            currentSettings = settings
            isCompact = compact

            let fontSize: CGFloat = compact ? 11.5 : 12.5
            let font = MarsFonts.nsMonoFont(family: settings.editorFontFamily, size: fontSize)
            let boldFont = MarsFonts.nsMonoFont(family: settings.editorFontFamily, size: fontSize, weight: .semibold)
            charWidth = max(6.8, font.advancement(forGlyph: font.glyph(withName: "M")).width)
            lineHeight = ceil((font.ascender - font.descender) * 1.38)

            let joined = compact ? sampleLines[0] : sampleLines.joined(separator: "\n")
            let storage = NSTextStorage(string: joined, attributes: [
                .font: font,
                .foregroundColor: theme.textNSColor
            ])
            MipsSyntaxHighlighter.apply(
                to: storage,
                text: joined,
                range: NSRange(location: 0, length: (joined as NSString).length),
                font: font,
                boldFont: boldFont,
                commentColor: theme.commentNSColor,
                directiveColor: theme.directiveNSColor,
                opcodeColor: theme.opcodeNSColor,
                registerColor: theme.registerNSColor,
                labelColor: theme.labelNSColor,
                stringColor: theme.stringNSColor,
                numberColor: theme.numberNSColor
            )
            sampleAttrString = storage

            if compact { caretRow = 0 }

            overlay.cursorStyle = settings.cursorStyle
            overlay.blinkMode = settings.cursorBlinkMode
            overlay.trailStyle = settings.cursorTrailStyle
            overlay.keystrokeFXStyle = settings.keystrokeFXStyle
            overlay.glowIntensity = settings.cursorGlowIntensity
            overlay.effectsMasterEnabled = settings.typingEffectsEnabled
            overlay.smoothCursorEnabled = settings.smoothCursorEnabled
            overlay.cursorTrailEnabled = settings.cursorTrailEnabled
            overlay.keystrokeGlowEnabled = settings.keystrokeGlowEnabled
            overlay.jumpPingEnabled = settings.cursorJumpPingEnabled
            overlay.secondaryAccentColor = theme.accentNSColor
            overlay.syntaxPalette = [
                theme.opcodeNSColor,
                theme.registerNSColor,
                theme.labelNSColor,
                theme.directiveNSColor,
                theme.stringNSColor,
                theme.numberNSColor
            ]
            updateAdaptiveColor()
            if bounds.width > 20 && bounds.height > 16 {
                overlay.updateTargetRect(rectFor(row: caretRow, col: caretColumn), immediate: !didInitCaret, allowAutoPing: false)
                didInitCaret = true
            }
            needsDisplay = true
        }

        private func updateAdaptiveColor() {
            guard currentSettings.syntaxAdaptiveCaretEnabled, sampleAttrString.length > 0 else {
                overlay.accentColor = currentTheme.caretNSColor
                return
            }
            let offset = utf16Offset(row: caretRow, col: caretColumn)
            let probe = max(0, min(sampleAttrString.length - 1, offset > 0 ? offset - 1 : 0))
            if let fg = sampleAttrString.attribute(.foregroundColor, at: probe, effectiveRange: nil) as? NSColor,
               fg.toHexUInt32() != currentTheme.textHex {
                overlay.accentColor = fg
            } else {
                overlay.accentColor = currentTheme.caretNSColor
            }
        }

        private func utf16Offset(row: Int, col: Int) -> Int {
            if row == 0 || isCompact { return min(col, sampleLines[0].count) }
            return sampleLines[0].count + 1 + min(col, sampleLines[1].count)
        }

        private func rectFor(row: Int, col: Int) -> CGRect {
            let padX: CGFloat = 12
            let totalLines = isCompact ? 1 : 2
            let totalH = CGFloat(totalLines) * lineHeight
            let topY = max(4, (bounds.height - totalH) * 0.5)
            let maxCol = (row == 0 ? sampleLines[0] : sampleLines[1]).count
            let clampedCol = max(0, min(col, maxCol))
            return CGRect(
                x: padX + CGFloat(clampedCol) * charWidth,
                y: topY + CGFloat(row) * lineHeight,
                width: charWidth,
                height: lineHeight
            )
        }

        func triggerDemo(_ kind: PreviewTriggerKind) {
            switch kind {
            case .typeStep:
                let lineLen = (caretRow == 0 ? sampleLines[0] : sampleLines[1]).count
                caretColumn = (caretColumn + 3) % max(4, lineLen)
                updateAdaptiveColor()
                let r = rectFor(row: caretRow, col: caretColumn)
                overlay.updateTargetRect(r, immediate: false, allowAutoPing: false)
                overlay.spawnKeystrokeFX(at: r, kind: .insert)
            case .longJump:
                if !isCompact {
                    caretRow = (caretRow == 0) ? 1 : 0
                }
                caretColumn = caretColumn < 14 ? 25 : 6
                updateAdaptiveColor()
                let r = rectFor(row: caretRow, col: caretColumn)
                overlay.updateTargetRect(r, immediate: false, allowAutoPing: false)
                overlay.spawnJumpPing(at: r)
            case .newlineSweep:
                caretRow = isCompact ? 0 : 1
                caretColumn = 6
                updateAdaptiveColor()
                let r = rectFor(row: caretRow, col: caretColumn)
                overlay.updateTargetRect(r, immediate: false, allowAutoPing: false)
                overlay.spawnKeystrokeFX(at: r, kind: .newline)
            }
            needsDisplay = true
        }

        override func mouseDown(with event: NSEvent) {
            let pt = convert(event.locationInWindow, from: nil)
            let totalLines = isCompact ? 1 : 2
            let totalH = CGFloat(totalLines) * lineHeight
            let topY = max(4, (bounds.height - totalH) * 0.5)
            let newRow = isCompact ? 0 : max(0, min(1, Int((pt.y - topY) / max(1, lineHeight))))
            let maxCol = (newRow == 0 ? sampleLines[0] : sampleLines[1]).count
            let newCol = max(0, min(maxCol, Int(((pt.x - 12) / max(1, charWidth)).rounded())))
            let prevRect = rectFor(row: caretRow, col: caretColumn)
            caretRow = newRow
            caretColumn = newCol
            updateAdaptiveColor()
            let nextRect = rectFor(row: caretRow, col: caretColumn)
            let dist = hypot(nextRect.midX - prevRect.midX, nextRect.midY - prevRect.midY)
            overlay.updateTargetRect(nextRect, immediate: false, allowAutoPing: false)
            if dist > 64 {
                overlay.spawnJumpPing(at: nextRect)
            } else {
                overlay.spawnKeystrokeFX(at: nextRect, kind: .insert)
            }
            needsDisplay = true
        }

        override func draw(_ dirtyRect: NSRect) {
            currentTheme.canvasNSColor.setFill()
            bounds.fill()

            let totalLines = isCompact ? 1 : 2
            let totalH = CGFloat(totalLines) * lineHeight
            let topY = max(4, (bounds.height - totalH) * 0.5)

            // Active line highlight & left accent glow bar
            let activeBand = CGRect(x: 0, y: topY + CGFloat(caretRow) * lineHeight, width: bounds.width, height: lineHeight)
            let glowOn = currentSettings.typingEffectsEnabled && currentSettings.activeLineGlowEnabled
            currentTheme.accentNSColor.withAlphaComponent(glowOn ? 0.12 : 0.06).setFill()
            activeBand.fill()
            if glowOn {
                currentTheme.accentNSColor.withAlphaComponent(0.82).setFill()
                CGRect(x: 0, y: activeBand.minY + 1, width: 2.5, height: max(2, activeBand.height - 2)).fill()
            }

            // Draw syntax-colored lines
            let lines = isCompact ? [sampleLines[0]] : sampleLines
            var cursor = 0
            for (idx, line) in lines.enumerated() {
                let len = (line as NSString).length
                if cursor + len <= sampleAttrString.length {
                    let sub = sampleAttrString.attributedSubstring(from: NSRange(location: cursor, length: len))
                    let size = sub.size()
                    let y = topY + CGFloat(idx) * lineHeight + (lineHeight - size.height) * 0.5
                    sub.draw(at: NSPoint(x: 12, y: y))
                }
                cursor += len + 1
            }
        }
    }
}

// MARK: - Custom NSTextView (Power Editing, Inline Completions, Search/Paren Highlights, Zero-Alloc Line Cache)

final class MipsNSTextView: NSTextView {
    var tabSpaces: Int = 4
    var autoIndentEnabled: Bool = true
    var highlightCurrentLine: Bool = true
    var activeLineGlowEnabled: Bool = true
    var activeTheme: MarsTheme = MarsTheme.all[0]
    var activeSettings: MarsSettingsModel = MarsSettingsModel()
    var liveDiagnostics: [MipsLiveDiagnostic] = []
    var searchMatchRanges: [NSRange] = []
    var matchedParenRanges: [NSRange] = []
    var symbolOccurrenceRanges: [NSRange] = []

    weak var completionController: MipsCompletionController?
    var onFocusLost: (() -> Void)?
    var onRequestFormat: (() -> Void)?

    private let cursorOverlay = CursorEffectsOverlayView()
    private var cachedLineOffsets: [Int] = [0]
    private var lineOffsetsCacheValid: Bool = false
    private var lastCurrentLineHighlightRect: NSRect = .null
    private var drawnLineHighlightRects: [NSRect] = []
    private var hasPendingHighlightCleanup: Bool = false
    private var consecutiveHighlightCleanupAttempts: Int = 0
    private var lastLayoutBoundsWidth: CGFloat = 0
    private var lastMatchedParenDirtyRects: [NSRect] = []
    private var lastSymbolOccurrenceDirtyRects: [NSRect] = []
    nonisolated(unsafe) private var commandObservers: [NSObjectProtocol] = []

    private var usesCustomCursorOverlay: Bool {
        activeSettings.typingEffectsEnabled
            || activeSettings.cursorStyle != .bar
            || activeSettings.cursorBlinkMode == .solid
    }

    override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
        setupEditorView()
    }

    override convenience init(frame frameRect: NSRect) {
        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        storage.addLayoutManager(layoutManager)
        let container = NSTextContainer(size: NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = false
        container.lineFragmentPadding = 2
        layoutManager.addTextContainer(container)
        self.init(frame: frameRect, textContainer: container)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupEditorView()
    }

    deinit {
        for obs in commandObservers {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    private func setupEditorView() {
        cursorOverlay.autoresizingMask = [.width, .height]
        cursorOverlay.frame = bounds
        addSubview(cursorOverlay)
        installCommandObservers()
    }

    func tearDown() {
        cursorOverlay.tearDown()
        for obs in commandObservers {
            NotificationCenter.default.removeObserver(obs)
        }
        commandObservers.removeAll()
        onFocusLost = nil
        onRequestFormat = nil
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu()
        guard isEditable else { return menu }

        let formatItem = NSMenuItem(
            title: "Format Code",
            action: #selector(contextMenuFormatCode(_:)),
            keyEquivalent: "f"
        )
        formatItem.keyEquivalentModifierMask = [.command, .shift]
        formatItem.target = self
        formatItem.image = NSImage(systemSymbolName: "wand.and.stars", accessibilityDescription: "Format Code")

        let commentItem = NSMenuItem(
            title: "Toggle Comment",
            action: #selector(contextMenuToggleComment(_:)),
            keyEquivalent: "/"
        )
        commentItem.keyEquivalentModifierMask = [.command]
        commentItem.target = self

        menu.insertItem(NSMenuItem.separator(), at: 0)
        menu.insertItem(commentItem, at: 0)
        menu.insertItem(formatItem, at: 0)
        return menu
    }

    @objc private func contextMenuFormatCode(_ sender: Any?) {
        onRequestFormat?()
    }

    @objc private func contextMenuToggleComment(_ sender: Any?) {
        toggleCommentOnSelectedLines()
    }

    func suspendCursorAnimations() {
        cursorOverlay.isFocused = false
        cursorOverlay.suspendAllAnimations()
    }

    private func installCommandObservers() {
        guard commandObservers.isEmpty else { return }
        let nc = NotificationCenter.default
        let toggleObs = nc.addObserver(forName: .marsToggleComment, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isEditable, self.window?.firstResponder === self else { return }
                self.toggleCommentOnSelectedLines()
            }
        }
        let indentObs = nc.addObserver(forName: .marsIndentSelection, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isEditable, self.window?.firstResponder === self else { return }
                self.indentSelectedLines()
            }
        }
        let outdentObs = nc.addObserver(forName: .marsOutdentSelection, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isEditable, self.window?.firstResponder === self else { return }
                self.outdentSelectedLines()
            }
        }
        commandObservers = [toggleObs, indentObs, outdentObs]
    }

    override func layout() {
        super.layout()
        cursorOverlay.frame = bounds
        if abs(bounds.width - lastLayoutBoundsWidth) > 0.5 {
            lastLayoutBoundsWidth = bounds.width
            invalidateSelectionVisuals()
        }
    }

    override func setNeedsDisplay(_ invalidRect: NSRect, avoidAdditionalLayout flag: Bool) {
        var expanded = invalidRect
        if highlightCurrentLine,
           !expanded.isNull,
           !expanded.isEmpty,
           expanded.minX > 0,
           expanded.minX.isFinite,
           expanded.width.isFinite,
           expanded.minX <= textContainerOrigin.x + 2 {
            // AppKit invalidates edited lines starting at textContainerOrigin.x (5pt), skipping the left accent bar.
            expanded.size.width += expanded.minX
            expanded.origin.x = 0
        }
        super.setNeedsDisplay(expanded, avoidAdditionalLayout: flag)
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting stillSelectingFlag: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelectingFlag)
        invalidateSelectionVisuals()
    }

    override func didChangeText() {
        super.didChangeText()
        invalidateSelectionVisuals()
    }

    // MARK: - Cached O(log N) Line Offset Index

    func invalidateLineOffsetsCache() {
        lineOffsetsCacheValid = false
    }

    func getLineOffsets(for ns: NSString) -> [Int] {
        if lineOffsetsCacheValid { return cachedLineOffsets }
        var offsets: [Int] = [0]
        offsets.reserveCapacity(max(16, ns.length / 28))
        var idx = 0
        while idx < ns.length {
            let r = ns.lineRange(for: NSRange(location: idx, length: 0))
            idx = NSMaxRange(r)
            offsets.append(idx)
        }
        cachedLineOffsets = offsets
        lineOffsetsCacheValid = true
        return offsets
    }

    func lineNumber(forUTF16Offset offset: Int) -> Int {
        let ns = string as NSString
        let len = ns.length
        guard len > 0 else { return 1 }
        let clamped = max(0, min(offset, len))
        let offsets = getLineOffsets(for: ns)
        if clamped >= len {
            let lastChar = ns.character(at: len - 1)
            if lastChar == 10 || lastChar == 13 {
                return offsets.count
            }
            return max(1, offsets.count - 1)
        }
        var lo = 0
        var hi = offsets.count - 2
        while lo < hi {
            let mid = (lo + hi + 1) >> 1
            if offsets[mid] <= clamped {
                lo = mid
            } else {
                hi = mid - 1
            }
        }
        return lo + 1
    }

    func lineStartUTF16Offset(forLine line: Int) -> Int {
        let ns = string as NSString
        let offsets = getLineOffsets(for: ns)
        let idx = max(0, line - 1)
        if idx < offsets.count {
            return offsets[idx]
        }
        return ns.length
    }

    func lineCount() -> Int {
        lineNumber(forUTF16Offset: (string as NSString).length)
    }

    func currentLineBeforeCaret() -> String {
        let ns = string as NSString
        let loc = min(selectedRange().location, ns.length)
        let line = lineNumber(forUTF16Offset: loc)
        let lineStart = min(lineStartUTF16Offset(forLine: line), loc)
        return ns.substring(with: NSRange(location: lineStart, length: max(0, loc - lineStart)))
    }

    // MARK: - Appearance & Focus

    func applyAppearance(theme: MarsTheme, settings: MarsSettingsModel) {
        activeTheme = theme
        activeSettings = settings
        tabSpaces = settings.editorTabSize
        autoIndentEnabled = settings.autoIndent
        highlightCurrentLine = settings.highlightCurrentLine
        activeLineGlowEnabled = settings.typingEffectsEnabled && settings.activeLineGlowEnabled

        backgroundColor = theme.canvasNSColor
        insertionPointColor = theme.caretNSColor
        selectedTextAttributes = [
            .backgroundColor: theme.selectionNSColor,
            .foregroundColor: theme.textNSColor
        ]

        cursorOverlay.cursorStyle = settings.cursorStyle
        cursorOverlay.blinkMode = settings.cursorBlinkMode
        cursorOverlay.trailStyle = settings.cursorTrailStyle
        cursorOverlay.keystrokeFXStyle = settings.keystrokeFXStyle
        cursorOverlay.glowIntensity = settings.cursorGlowIntensity
        cursorOverlay.effectsMasterEnabled = settings.typingEffectsEnabled
        cursorOverlay.smoothCursorEnabled = settings.smoothCursorEnabled
        cursorOverlay.cursorTrailEnabled = settings.cursorTrailEnabled
        cursorOverlay.keystrokeGlowEnabled = settings.keystrokeGlowEnabled
        cursorOverlay.jumpPingEnabled = settings.cursorJumpPingEnabled
        cursorOverlay.secondaryAccentColor = theme.accentNSColor
        cursorOverlay.syntaxPalette = [
            theme.opcodeNSColor,
            theme.registerNSColor,
            theme.labelNSColor,
            theme.directiveNSColor,
            theme.stringNSColor,
            theme.numberNSColor
        ]
        updateAdaptiveCaretColor()
        refreshCursorTarget(immediate: true)
        lastCurrentLineHighlightRect = .null
        needsDisplay = true
    }

    private func updateAdaptiveCaretColor() {
        guard activeSettings.typingEffectsEnabled,
              activeSettings.syntaxAdaptiveCaretEnabled,
              let storage = textStorage,
              storage.length > 0 else {
            cursorOverlay.accentColor = activeTheme.caretNSColor
            return
        }
        let loc = min(selectedRange().location, storage.length)
        let probe: Int
        if loc > 0 {
            let prev = (storage.string as NSString).character(at: loc - 1)
            let isSpace = (prev == 32 || prev == 9 || prev == 10 || prev == 13)
            if !isSpace {
                probe = loc - 1
            } else if loc < storage.length {
                probe = loc
            } else {
                cursorOverlay.accentColor = activeTheme.caretNSColor
                return
            }
        } else {
            probe = 0
        }
        guard probe >= 0 && probe < storage.length else {
            cursorOverlay.accentColor = activeTheme.caretNSColor
            return
        }
        if let fg = storage.attribute(.foregroundColor, at: probe, effectiveRange: nil) as? NSColor,
           fg.toHexUInt32() != activeTheme.textHex {
            cursorOverlay.accentColor = fg
        } else {
            cursorOverlay.accentColor = activeTheme.caretNSColor
        }
    }

    func spawnJumpPing() {
        guard usesCustomCursorOverlay else { return }
        cursorOverlay.spawnJumpPing(at: computeCaretCellRect())
    }

    func spawnAutocompleteFX() {
        guard usesCustomCursorOverlay else { return }
        updateAdaptiveCaretColor()
        let cell = computeCaretCellRect()
        cursorOverlay.updateTargetRect(cell, immediate: false, allowAutoPing: false)
        cursorOverlay.spawnKeystrokeFX(at: cell, kind: .autocomplete)
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok {
            cursorOverlay.isFocused = true
            refreshCursorTarget(immediate: true)
        }
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok {
            cursorOverlay.isFocused = false
            onFocusLost?()
        }
        return ok
    }

    override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {
        if usesCustomCursorOverlay {
            return
        }
        super.drawInsertionPoint(in: rect, color: activeTheme.caretNSColor, turnedOn: flag)
    }

    // MARK: - Caret & Token Anchor Geometry

    func computeCaretCellRect() -> CGRect {
        guard let lm = layoutManager, let tc = textContainer else { return .zero }
        let ns = string as NSString
        let loc = min(selectedRange().location, ns.length)
        let scaledSize = CGFloat(activeSettings.editorFontSize * activeSettings.uiScale)
        let font = MarsFonts.nsMonoFont(family: activeSettings.editorFontFamily, size: scaledSize)
        let charWidth = max(7.5, font.advancement(forGlyph: font.glyph(withName: "M")).width)

        if ns.length == 0 {
            return CGRect(
                x: textContainerInset.width + tc.lineFragmentPadding,
                y: textContainerInset.height,
                width: charWidth,
                height: font.ascender - font.descender + 4
            )
        } else if loc >= ns.length {
            let lastCharIdx = max(0, ns.length - 1)
            lm.ensureLayout(forCharacterRange: NSRange(location: lastCharIdx, length: 1))
            let extra = lm.extraLineFragmentRect
            if extra.height > 0 {
                return CGRect(
                    x: extra.minX + textContainerInset.width + tc.lineFragmentPadding,
                    y: extra.minY + textContainerInset.height,
                    width: charWidth,
                    height: extra.height
                )
            } else {
                let gIdx = lm.glyphIndexForCharacter(at: lastCharIdx)
                let usedRect = lm.lineFragmentUsedRect(forGlyphAt: gIdx, effectiveRange: nil)
                return CGRect(
                    x: max(tc.lineFragmentPadding, usedRect.maxX - tc.lineFragmentPadding) + textContainerInset.width,
                    y: usedRect.minY + textContainerInset.height,
                    width: charWidth,
                    height: usedRect.height
                )
            }
        } else {
            lm.ensureLayout(forCharacterRange: NSRange(location: loc, length: 1))
            let gIdx = lm.glyphIndexForCharacter(at: loc)
            let lineRect = lm.lineFragmentRect(forGlyphAt: gIdx, effectiveRange: nil)
            let glyphLoc = lm.location(forGlyphAt: gIdx)
            return CGRect(
                x: lineRect.minX + glyphLoc.x + textContainerInset.width,
                y: lineRect.minY + textContainerInset.height,
                width: charWidth,
                height: lineRect.height
            )
        }
    }

    /// Computes the anchor rect at the start of the active token before the caret (falls back to caret cell).
    func computeCurrentTokenAnchorRect() -> CGRect {
        guard let lm = layoutManager else { return computeCaretCellRect() }
        let ns = string as NSString
        let loc = min(selectedRange().location, ns.length)
        var tokenStart = loc
        while tokenStart > 0 {
            let c = ns.character(at: tokenStart - 1)
            if let scalar = UnicodeScalar(c),
               CharacterSet.alphanumerics.contains(scalar) || scalar == "." || scalar == "_" || scalar == "$" {
                tokenStart -= 1
            } else {
                break
            }
        }
        guard tokenStart < ns.length else { return computeCaretCellRect() }
        lm.ensureLayout(forCharacterRange: NSRange(location: tokenStart, length: 1))
        let gIdx = lm.glyphIndexForCharacter(at: tokenStart)
        let lineRect = lm.lineFragmentRect(forGlyphAt: gIdx, effectiveRange: nil)
        let glyphLoc = lm.location(forGlyphAt: gIdx)
        return CGRect(
            x: lineRect.minX + glyphLoc.x + textContainerInset.width,
            y: lineRect.minY + textContainerInset.height,
            width: max(8, computeCaretCellRect().width),
            height: lineRect.height
        )
    }

    func refreshCursorTarget(immediate: Bool) {
        guard usesCustomCursorOverlay && selectedRange().length == 0 else {
            cursorOverlay.isHidden = true
            cursorOverlay.suspendAllAnimations()
            return
        }
        updateAdaptiveCaretColor()
        let cell = computeCaretCellRect()
        cursorOverlay.isHidden = false
        cursorOverlay.updateTargetRect(cell, immediate: immediate)
    }

    // MARK: - Same-Symbol Occurrence Highlighting (Zero-Regex, Comment/String Aware)

    func updateSymbolOccurrences(suppressed: Bool = false) {
        guard !suppressed else {
            symbolOccurrenceRanges = []
            return
        }
        let sel = selectedRange()
        guard sel.length == 0 else {
            symbolOccurrenceRanges = []
            return
        }
        let ns = string as NSString
        let result = MipsTokenHighlight.findSymbolOccurrences(in: ns, caretLocation: sel.location)
        symbolOccurrenceRanges = result.ranges
    }

    // MARK: - Matching Parentheses Highlighting

    func updateMatchedParens() {
        let sel = selectedRange()
        guard sel.length == 0 else {
            matchedParenRanges = []
            return
        }
        let ns = string as NSString
        let len = ns.length
        guard len > 0 else {
            matchedParenRanges = []
            return
        }

        let loc = min(sel.location, len)
        var probeIdx: Int? = nil
        if loc > 0 {
            let prev = ns.character(at: loc - 1)
            if prev == 40 || prev == 41 { // '(' or ')'
                probeIdx = loc - 1
            }
        }
        if probeIdx == nil && loc < len {
            let cur = ns.character(at: loc)
            if cur == 40 || cur == 41 {
                probeIdx = loc
            }
        }
        guard let idx = probeIdx else {
            matchedParenRanges = []
            return
        }

        let ch = ns.character(at: idx)
        let searchLimit = 2_000
        if ch == 40 { // '(' -> scan forward
            var depth = 0
            let upper = min(len, idx + searchLimit)
            var i = idx
            while i < upper {
                let c = ns.character(at: i)
                if c == 10 || c == 13 { break } // MIPS parens are single-line offset($reg) / macro args
                if c == 35 { break } // '#' comment
                if c == 40 { depth += 1 }
                else if c == 41 {
                    depth -= 1
                    if depth == 0 {
                        matchedParenRanges = [NSRange(location: idx, length: 1), NSRange(location: i, length: 1)]
                        return
                    }
                }
                i += 1
            }
        } else if ch == 41 { // ')' -> scan backward
            var depth = 0
            let lower = max(0, idx - searchLimit)
            var i = idx
            while i >= lower {
                let c = ns.character(at: i)
                if c == 10 || c == 13 { break }
                if c == 41 { depth += 1 }
                else if c == 40 {
                    depth -= 1
                    if depth == 0 {
                        matchedParenRanges = [NSRange(location: i, length: 1), NSRange(location: idx, length: 1)]
                        return
                    }
                }
                i -= 1
            }
        }
        matchedParenRanges = []
    }

    // MARK: - Targeted Dirty-Rect Selection Invalidation (Avoids Full-View Redraws)

    private func computeCurrentLineHighlightRect(ensureLayout: Bool = true) -> NSRect {
        guard highlightCurrentLine, let lm = layoutManager, let tc = textContainer else { return .null }
        let ns = string as NSString
        let caret = min(selectedRange().location, ns.length)
        let lineRect: NSRect
        if ns.length == 0 {
            if ensureLayout {
                lm.ensureLayout(for: tc)
            }
            lineRect = lm.extraLineFragmentRect
        } else if caret >= ns.length && (ns.character(at: ns.length - 1) == 10 || ns.character(at: ns.length - 1) == 13) {
            if ensureLayout {
                lm.ensureLayout(forCharacterRange: NSRange(location: ns.length - 1, length: 1))
            }
            lineRect = lm.extraLineFragmentRect
        } else {
            let charIdx = min(caret, ns.length - 1)
            let lineRange = ns.lineRange(for: NSRange(location: charIdx, length: 0))
            if ensureLayout {
                lm.ensureLayout(forCharacterRange: lineRange)
            }
            let glyphRange = lm.glyphRange(forCharacterRange: lineRange, actualCharacterRange: nil)
            if glyphRange.location < lm.numberOfGlyphs {
                let fastRect = lm.lineFragmentRect(
                    forGlyphAt: glyphRange.location,
                    effectiveRange: nil,
                    withoutAdditionalLayout: !ensureLayout
                )
                if fastRect.height > 0 {
                    lineRect = fastRect
                } else {
                    lineRect = lm.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
                }
            } else {
                lineRect = lm.extraLineFragmentRect
            }
        }
        guard lineRect.height > 0 else { return .null }
        return NSRect(
            x: 0,
            y: lineRect.origin.y + textContainerOrigin.y,
            width: bounds.width,
            height: lineRect.height
        )
    }

    private func invalidateFullWidthBand(_ rect: NSRect) {
        guard !rect.isNull && rect.height > 0 else { return }
        let minY = max(0, floor(rect.minY) - 2)
        let maxY = min(bounds.maxY, ceil(rect.maxY) + 2)
        let width = max(rect.maxX, bounds.width)
        guard maxY > minY && width > 0 else { return }
        setNeedsDisplay(NSRect(x: 0, y: minY, width: width, height: maxY - minY))
    }

    private func pruneAndSubtractClearedRects(_ clearedRects: [NSRect]) {
        guard !drawnLineHighlightRects.isEmpty else { return }
        let retainBounds = preparedContentRect.isEmpty ? bounds : bounds.intersection(preparedContentRect)
        guard !retainBounds.isEmpty else {
            drawnLineHighlightRects.removeAll(keepingCapacity: true)
            return
        }
        let clipped = drawnLineHighlightRects.compactMap { raw -> NSRect? in
            let r = raw.intersection(retainBounds)
            return r.isEmpty ? nil : r
        }
        drawnLineHighlightRects = MarsRectCoverage.subtract(clearedRects, from: clipped)
    }

    private func recordDrawnLineHighlight(_ painted: NSRect) {
        MarsRectCoverage.insertCoalesced(painted, into: &drawnLineHighlightRects)
    }

    private func missingVisibleHighlightRects(for highlightRect: NSRect) -> [NSRect] {
        guard !highlightRect.isNull, !visibleRect.isEmpty else { return [] }
        let visibleHighlight = highlightRect.intersection(visibleRect).intersection(bounds)
        guard !visibleHighlight.isEmpty else { return [] }
        return MarsRectCoverage.subtract(drawnLineHighlightRects, from: [visibleHighlight])
    }

    private func staleHighlightRects(for highlightRect: NSRect, clipToVisible: Bool) -> [NSRect] {
        guard !drawnLineHighlightRects.isEmpty else { return [] }
        let candidates: [NSRect]
        if clipToVisible {
            guard !visibleRect.isEmpty else { return [] }
            candidates = drawnLineHighlightRects.compactMap { r -> NSRect? in
                let v = r.intersection(visibleRect)
                return v.isEmpty ? nil : v
            }
        } else {
            candidates = drawnLineHighlightRects
        }
        let active = highlightRect.isNull ? [] : [highlightRect]
        return MarsRectCoverage.subtract(active, from: candidates)
    }

    func invalidateStaleLineHighlightsIfVisible() {
        guard !visibleRect.isEmpty else { return }
        let currentRect = computeCurrentLineHighlightRect(ensureLayout: false)
        for stale in staleHighlightRects(for: currentRect, clipToVisible: true) {
            invalidateFullWidthBand(stale)
        }
        if !missingVisibleHighlightRects(for: currentRect).isEmpty {
            invalidateFullWidthBand(currentRect)
        }
    }

    private func flushLineHighlightDiscrepancies() {
        hasPendingHighlightCleanup = false
        guard window != nil else { return }
        invalidateSelectionVisuals()
    }

    private func computeMatchedParenRects() -> [NSRect] {
        guard !matchedParenRanges.isEmpty, let lm = layoutManager, let tc = textContainer else { return [] }
        let nsLen = (string as NSString).length
        var rects: [NSRect] = []
        for r in matchedParenRanges where NSMaxRange(r) <= nsLen {
            let gr = lm.glyphRange(forCharacterRange: r, actualCharacterRange: nil)
            let box = lm.boundingRect(forGlyphRange: gr, in: tc)
            if box.width > 0 && box.height > 0 {
                rects.append(NSRect(
                    x: box.minX + textContainerInset.width - 1,
                    y: box.minY + textContainerInset.height,
                    width: box.width + 2,
                    height: box.height
                ))
            }
        }
        return rects
    }

    func invalidateSelectionVisuals() {
        let newLineRect = computeCurrentLineHighlightRect()
        if lastCurrentLineHighlightRect != newLineRect {
            consecutiveHighlightCleanupAttempts = 0
            invalidateFullWidthBand(lastCurrentLineHighlightRect)
            invalidateFullWidthBand(newLineRect)
            lastCurrentLineHighlightRect = newLineRect
        }
        for stale in staleHighlightRects(for: newLineRect, clipToVisible: false) {
            invalidateFullWidthBand(stale)
        }
        if !missingVisibleHighlightRects(for: newLineRect).isEmpty {
            invalidateFullWidthBand(newLineRect)
        }

        let newParenRects = computeMatchedParenRects()
        if lastMatchedParenDirtyRects != newParenRects {
            for r in lastMatchedParenDirtyRects { setNeedsDisplay(r.insetBy(dx: -2, dy: -2)) }
            for r in newParenRects { setNeedsDisplay(r.insetBy(dx: -2, dy: -2)) }
            lastMatchedParenDirtyRects = newParenRects
        }

        let newOccRects = computeVisibleSymbolOccurrenceRects()
        if lastSymbolOccurrenceDirtyRects != newOccRects {
            for r in lastSymbolOccurrenceDirtyRects { setNeedsDisplay(r.insetBy(dx: -2, dy: -2)) }
            for r in newOccRects { setNeedsDisplay(r.insetBy(dx: -2, dy: -2)) }
            lastSymbolOccurrenceDirtyRects = newOccRects
        }
    }

    private func computeVisibleSymbolOccurrenceRects() -> [NSRect] {
        guard !symbolOccurrenceRanges.isEmpty,
              let lm = layoutManager,
              let tc = textContainer else { return [] }
        let nsLen = (string as NSString).length
        let vis = visibleRect.isEmpty ? bounds : visibleRect.insetBy(dx: 0, dy: -40)
        var rects: [NSRect] = []
        rects.reserveCapacity(min(symbolOccurrenceRanges.count, 32))
        for r in symbolOccurrenceRanges where NSMaxRange(r) <= nsLen {
            let gr = lm.glyphRange(forCharacterRange: r, actualCharacterRange: nil)
            let box = lm.boundingRect(forGlyphRange: gr, in: tc)
            guard box.width > 1 && box.height > 1 else { continue }
            let drawBox = NSRect(
                x: box.minX + textContainerInset.width - 1.5,
                y: box.minY + textContainerInset.height + 1,
                width: box.width + 3,
                height: max(4, box.height - 2)
            )
            if drawBox.intersects(vis) {
                rects.append(drawBox)
            }
        }
        return rects
    }

    // MARK: - Keyboard Control (Inline Autocomplete + Power Editing Shortcuts)

    override func keyDown(with event: NSEvent) {
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])

        // Escape dismisses inline autocomplete even if cancelOperation is intercepted upstream
        if event.keyCode == 53, mods.isEmpty, let controller = completionController, controller.isVisible {
            controller.dismiss(forPrefix: currentLineBeforeCaret())
            return
        }

        // ⌥↑ / ⌥↓ : Move current / selected line(s) up or down
        if mods == [.option] {
            if event.keyCode == 126 { // Up Arrow
                moveSelectedLines(direction: -1)
                return
            } else if event.keyCode == 125 { // Down Arrow
                moveSelectedLines(direction: 1)
                return
            }
        }

        // ⇧⌥↓ (and ⇧⌥↑) : Duplicate current / selected line(s)
        if mods == [.option, .shift] {
            if event.keyCode == 125 || event.keyCode == 126 {
                duplicateSelectedLines(selectCopy: event.keyCode == 125)
                return
            }
        }

        super.keyDown(with: event)
    }

    override func doCommand(by selector: Selector) {
        if let controller = completionController, controller.isVisible {
            switch selector {
            case #selector(NSResponder.insertTab(_:)):
                controller.acceptSelected()
                return
            case #selector(NSResponder.moveDown(_:)):
                controller.moveSelection(delta: 1)
                return
            case #selector(NSResponder.moveUp(_:)):
                controller.moveSelection(delta: -1)
                return
            case #selector(NSResponder.insertNewline(_:)):
                if controller.userNavigatedList {
                    controller.acceptSelected()
                    return
                } else {
                    controller.dismiss(forPrefix: currentLineBeforeCaret())
                    // Fall through to perform normal auto-indented newline
                }
            case #selector(NSResponder.cancelOperation(_:)):
                controller.dismiss(forPrefix: currentLineBeforeCaret())
                return
            default:
                break
            }
        }
        super.doCommand(by: selector)
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        let rawStr = (string as? String) ?? (string as? NSAttributedString)?.string ?? ""
        let isNewline = rawStr.hasPrefix("\n") || rawStr.hasPrefix("\r")
        super.insertText(string, replacementRange: replacementRange)
        if usesCustomCursorOverlay {
            updateAdaptiveCaretColor()
            let cell = computeCaretCellRect()
            cursorOverlay.updateTargetRect(cell, immediate: false, allowAutoPing: false)
            cursorOverlay.spawnKeystrokeFX(at: cell, kind: isNewline ? .newline : .insert)
        }
    }

    override func deleteBackward(_ sender: Any?) {
        let hadText = selectedRange().location > 0 || selectedRange().length > 0
        super.deleteBackward(sender)
        if hadText && usesCustomCursorOverlay {
            updateAdaptiveCaretColor()
            let cell = computeCaretCellRect()
            cursorOverlay.updateTargetRect(cell, immediate: false, allowAutoPing: false)
            cursorOverlay.spawnKeystrokeFX(at: cell, kind: .delete)
        }
    }

    override func deleteForward(_ sender: Any?) {
        let len = (string as NSString).length
        let hadText = selectedRange().location < len || selectedRange().length > 0
        super.deleteForward(sender)
        if hadText && usesCustomCursorOverlay {
            updateAdaptiveCaretColor()
            let cell = computeCaretCellRect()
            cursorOverlay.updateTargetRect(cell, immediate: false, allowAutoPing: false)
            cursorOverlay.spawnKeystrokeFX(at: cell, kind: .delete)
        }
    }

    override func insertTab(_ sender: Any?) {
        if selectedRange().length > 0 {
            indentSelectedLines()
        } else {
            let spaces = String(repeating: " ", count: max(1, tabSpaces))
            insertText(spaces, replacementRange: selectedRange())
        }
    }

    override func insertBacktab(_ sender: Any?) {
        outdentSelectedLines()
    }

    override func insertNewline(_ sender: Any?) {
        guard autoIndentEnabled else {
            super.insertNewline(sender)
            return
        }
        let ns = string as NSString
        let loc = min(selectedRange().location, ns.length)
        let lineRange = ns.lineRange(for: NSRange(location: loc, length: 0))
        let line = ns.substring(with: lineRange)
        var indent = ""
        for ch in line {
            if ch == " " || ch == "\t" {
                indent.append(ch)
            } else {
                break
            }
        }
        let clean = Self.stripCommentsAndStrings(line).trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.hasSuffix(":") && indent.isEmpty {
            indent = String(repeating: " ", count: max(1, tabSpaces))
        }
        insertText("\n" + indent, replacementRange: selectedRange())
    }

    private static func stripCommentsAndStrings(_ line: String) -> String {
        var out = ""
        out.reserveCapacity(line.count)
        var inDouble = false
        var inSingle = false
        var escaped = false
        for ch in line {
            if escaped {
                escaped = false
                out.append(" ")
                continue
            }
            if ch == "\\" && (inDouble || inSingle) {
                escaped = true
                out.append(" ")
                continue
            }
            if ch == "\"" && !inSingle {
                inDouble.toggle()
                out.append(" ")
                continue
            }
            if ch == "'" && !inDouble {
                inSingle.toggle()
                out.append(" ")
                continue
            }
            if ch == "#" && !inDouble && !inSingle {
                break
            }
            out.append((inDouble || inSingle) ? " " : ch)
        }
        return out
    }

    // MARK: - Single-Transaction Undoable Multi-Line Editing Power Tools

    private func touchedBlockRange(in ns: NSString, for sel: NSRange) -> NSRange {
        guard ns.length > 0 else { return NSRange(location: 0, length: 0) }
        var effectiveSel = NSRange(
            location: min(sel.location, ns.length),
            length: min(sel.length, max(0, ns.length - min(sel.location, ns.length)))
        )
        // If multi-line selection stops right at column 0 of the next line, don't include that untouched line
        if effectiveSel.length > 0 {
            let lastCharIdx = NSMaxRange(effectiveSel) - 1
            let lastCh = ns.character(at: lastCharIdx)
            if lastCh == 10 || lastCh == 13 {
                effectiveSel.length -= 1
            }
        }
        return ns.lineRange(for: effectiveSel)
    }

    func indentSelectedLines() {
        let ns = string as NSString
        let sel = selectedRange()
        let blockRange = touchedBlockRange(in: ns, for: sel)
        let indentStr = String(repeating: " ", count: max(1, tabSpaces))
        let indentLen = (indentStr as NSString).length

        if blockRange.length == 0 {
            if shouldChangeText(in: blockRange, replacementString: indentStr) {
                replaceCharacters(in: blockRange, with: indentStr)
                undoManager?.setActionName("Indent Lines")
                didChangeText()
            }
            return
        }

        let blockText = ns.substring(with: blockRange)
        let hasTrailingNL = blockText.hasSuffix("\n")
        var lines = blockText.components(separatedBy: "\n")
        if hasTrailingNL && lines.last == "" {
            lines.removeLast()
        }

        let indented = lines.map { indentStr + $0 }.joined(separator: "\n") + (hasTrailingNL ? "\n" : "")
        if shouldChangeText(in: blockRange, replacementString: indented) {
            replaceCharacters(in: blockRange, with: indented)
            undoManager?.setActionName("Indent Lines")
            didChangeText()

            let lineCount = max(1, lines.count)
            if sel.length == 0 {
                setSelectedRange(NSRange(location: sel.location + indentLen, length: 0))
            } else {
                let newStart = sel.location + indentLen
                let newLen = sel.length + indentLen * (lineCount - 1)
                let maxLen = (string as NSString).length
                setSelectedRange(NSRange(location: min(newStart, maxLen), length: max(0, min(newLen, maxLen - min(newStart, maxLen)))))
            }
        }
    }

    func outdentSelectedLines() {
        let ns = string as NSString
        let sel = selectedRange()
        let blockRange = touchedBlockRange(in: ns, for: sel)
        guard blockRange.length > 0 else { return }

        let blockText = ns.substring(with: blockRange)
        let hasTrailingNL = blockText.hasSuffix("\n")
        var lines = blockText.components(separatedBy: "\n")
        if hasTrailingNL && lines.last == "" {
            lines.removeLast()
        }

        let step = max(1, tabSpaces)
        var removedPerLine: [Int] = []
        var totalRemoved = 0
        var newLines: [String] = []

        for line in lines {
            if line.hasPrefix("\t") {
                newLines.append(String(line.dropFirst()))
                removedPerLine.append(1)
                totalRemoved += 1
            } else {
                var spaces = 0
                for ch in line {
                    if ch == " " && spaces < step {
                        spaces += 1
                    } else {
                        break
                    }
                }
                newLines.append(String(line.dropFirst(spaces)))
                removedPerLine.append(spaces)
                totalRemoved += spaces
            }
        }

        guard totalRemoved > 0 else { return }
        let replacement = newLines.joined(separator: "\n") + (hasTrailingNL ? "\n" : "")
        if shouldChangeText(in: blockRange, replacementString: replacement) {
            replaceCharacters(in: blockRange, with: replacement)
            undoManager?.setActionName("Outdent Lines")
            didChangeText()

            let firstRemoved = removedPerLine.first ?? 0
            let newStart = max(blockRange.location, sel.location - firstRemoved)
            let newLen = sel.length == 0 ? 0 : max(0, sel.length - (totalRemoved - firstRemoved))
            let maxLen = (string as NSString).length
            setSelectedRange(NSRange(location: min(newStart, maxLen), length: max(0, min(newLen, maxLen - min(newStart, maxLen)))))
        }
    }

    func toggleCommentOnSelectedLines() {
        let ns = string as NSString
        let sel = selectedRange()
        let blockRange = touchedBlockRange(in: ns, for: sel)
        let blockText = blockRange.length > 0 ? ns.substring(with: blockRange) : ""
        let hasTrailingNL = blockText.hasSuffix("\n")
        var lines = blockText.components(separatedBy: "\n")
        if hasTrailingNL && lines.last == "" {
            lines.removeLast()
        }

        let nonBlankLines = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let shouldUncomment = !nonBlankLines.isEmpty && nonBlankLines.allSatisfy {
            $0.trimmingCharacters(in: .whitespaces).hasPrefix("#")
        }

        var resultLines: [String] = []
        var firstDelta = 0
        var totalDelta = 0

        if shouldUncomment {
            for (idx, line) in lines.enumerated() {
                if let hashIdx = line.firstIndex(where: { !$0.isWhitespace }), line[hashIdx] == "#" {
                    let afterHash = line.index(after: hashIdx)
                    let removeEnd: String.Index
                    let removedCount: Int
                    if afterHash < line.endIndex && line[afterHash] == " " {
                        removeEnd = line.index(after: afterHash)
                        removedCount = 2
                    } else {
                        removeEnd = afterHash
                        removedCount = 1
                    }
                    var copy = line
                    copy.removeSubrange(hashIdx..<removeEnd)
                    resultLines.append(copy)
                    if idx == 0 { firstDelta = -removedCount }
                    totalDelta -= removedCount
                } else {
                    resultLines.append(line)
                }
            }
        } else {
            for (idx, line) in lines.enumerated() {
                let isBlank = line.trimmingCharacters(in: .whitespaces).isEmpty
                if isBlank && lines.count > 1 {
                    resultLines.append(line)
                    continue
                }
                let insertIdx = line.firstIndex(where: { !$0.isWhitespace }) ?? line.endIndex
                var copy = line
                copy.insert(contentsOf: "# ", at: insertIdx)
                resultLines.append(copy)
                if idx == 0 { firstDelta = 2 }
                totalDelta += 2
            }
        }

        let replacement = resultLines.joined(separator: "\n") + (hasTrailingNL ? "\n" : "")
        if shouldChangeText(in: blockRange, replacementString: replacement) {
            replaceCharacters(in: blockRange, with: replacement)
            undoManager?.setActionName("Toggle Comment")
            didChangeText()

            let maxLen = (string as NSString).length
            let newStart = max(blockRange.location, min(maxLen, sel.location + firstDelta))
            let newLen = sel.length == 0 ? 0 : max(0, min(maxLen - newStart, sel.length + (totalDelta - firstDelta)))
            setSelectedRange(NSRange(location: newStart, length: newLen))
        }
    }

    func moveSelectedLines(direction: Int) {
        let ns = string as NSString
        guard ns.length > 0 else { return }
        let sel = selectedRange()
        let blockRange = touchedBlockRange(in: ns, for: sel)

        if direction < 0 {
            guard blockRange.location > 0 else { return }
            let prevLineRange = ns.lineRange(for: NSRange(location: blockRange.location - 1, length: 0))
            let combinedRange = NSRange(location: prevLineRange.location, length: prevLineRange.length + blockRange.length)

            let prevText = ns.substring(with: prevLineRange)
            let blockText = ns.substring(with: blockRange)
            let prevBody = prevText.hasSuffix("\n") ? String(prevText.dropLast()) : prevText
            let blockHadNL = blockText.hasSuffix("\n")
            let blockBody = blockHadNL ? String(blockText.dropLast()) : blockText

            let replacement = blockBody + "\n" + prevBody + (blockHadNL ? "\n" : "")
            if shouldChangeText(in: combinedRange, replacementString: replacement) {
                replaceCharacters(in: combinedRange, with: replacement)
                undoManager?.setActionName("Move Line Up")
                didChangeText()

                let shift = -(prevLineRange.length)
                let newLoc = max(0, sel.location + shift)
                let maxLen = (string as NSString).length
                setSelectedRange(NSRange(location: min(newLoc, maxLen), length: min(sel.length, max(0, maxLen - min(newLoc, maxLen)))))
                scrollRangeToVisible(selectedRange())
            }
        } else {
            let blockEnd = NSMaxRange(blockRange)
            guard blockEnd < ns.length else { return }
            let nextLineRange = ns.lineRange(for: NSRange(location: blockEnd, length: 0))
            let combinedRange = NSRange(location: blockRange.location, length: blockRange.length + nextLineRange.length)

            let blockText = ns.substring(with: blockRange)
            let nextText = ns.substring(with: nextLineRange)
            let blockBody = blockText.hasSuffix("\n") ? String(blockText.dropLast()) : blockText
            let nextHadNL = nextText.hasSuffix("\n")
            let nextBody = nextHadNL ? String(nextText.dropLast()) : nextText

            let replacement = nextBody + "\n" + blockBody + (nextHadNL ? "\n" : "")
            if shouldChangeText(in: combinedRange, replacementString: replacement) {
                replaceCharacters(in: combinedRange, with: replacement)
                undoManager?.setActionName("Move Line Down")
                didChangeText()

                let shift = (nextBody as NSString).length + 1
                let newLoc = sel.location + shift
                let maxLen = (string as NSString).length
                setSelectedRange(NSRange(location: min(newLoc, maxLen), length: min(sel.length, max(0, maxLen - min(newLoc, maxLen)))))
                scrollRangeToVisible(selectedRange())
            }
        }
    }

    func duplicateSelectedLines(selectCopy: Bool = true) {
        let ns = string as NSString
        let sel = selectedRange()
        let blockRange = touchedBlockRange(in: ns, for: sel)
        let blockText = blockRange.length > 0 ? ns.substring(with: blockRange) : ""
        let hadNL = blockText.hasSuffix("\n")
        let body = hadNL ? String(blockText.dropLast()) : blockText
        let replacement = body + "\n" + body + (hadNL ? "\n" : "")

        if shouldChangeText(in: blockRange, replacementString: replacement) {
            replaceCharacters(in: blockRange, with: replacement)
            undoManager?.setActionName("Duplicate Line")
            didChangeText()

            let copyOffset = (body as NSString).length + 1
            let newLoc = selectCopy ? (sel.location + copyOffset) : sel.location
            let maxLen = (string as NSString).length
            setSelectedRange(NSRange(location: min(newLoc, maxLen), length: min(sel.length, max(0, maxLen - min(newLoc, maxLen)))))
            scrollRangeToVisible(selectedRange())
        }
    }

    // MARK: - Background Drawing (Current Line Glow, Search Matches, Matching Parens, Diagnostic Squiggles)

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        let clippedRect = rect.intersection(bounds)
        guard !clippedRect.isEmpty, let lm = layoutManager, let tc = textContainer else { return }
        let ns = string as NSString

        var drawnRects: [NSRect] = []
        var rectsPtr: UnsafePointer<NSRect>?
        var rectsCount = 0
        getRectsBeingDrawn(&rectsPtr, count: &rectsCount)
        if let ptr = rectsPtr, rectsCount > 0 {
            drawnRects.reserveCapacity(rectsCount)
            for i in 0..<rectsCount {
                let sub = ptr[i].intersection(clippedRect)
                if !sub.isEmpty {
                    drawnRects.append(sub)
                }
            }
        }
        if drawnRects.isEmpty {
            drawnRects = [clippedRect]
        }

        // 1. Current Line Highlight & Left Accent Glow Bar
        pruneAndSubtractClearedRects(drawnRects)
        let highlightRect = highlightCurrentLine ? computeCurrentLineHighlightRect(ensureLayout: false) : .null
        if !highlightRect.isNull && highlightRect.intersects(clippedRect) {
            let alpha: CGFloat = activeLineGlowEnabled ? 0.12 : 0.06
            activeTheme.accentNSColor.withAlphaComponent(alpha).setFill()
            highlightRect.fill()

            if activeLineGlowEnabled {
                let barRect = NSRect(x: 0, y: highlightRect.minY + 1, width: 2.5, height: max(2, highlightRect.height - 2))
                activeTheme.accentNSColor.withAlphaComponent(0.88).setFill()
                NSBezierPath(roundedRect: barRect, xRadius: 1.25, yRadius: 1.25).fill()
            }

            for sub in drawnRects {
                let painted = highlightRect.intersection(sub)
                if !painted.isEmpty {
                    recordDrawnLineHighlight(painted)
                }
            }
        }

        if window != nil, !visibleRect.isEmpty {
            let hasVisibleStale = !staleHighlightRects(for: highlightRect, clipToVisible: true).isEmpty
            let hasVisibleMissing = !missingVisibleHighlightRects(for: highlightRect).isEmpty
            if hasVisibleStale || hasVisibleMissing {
                if !hasPendingHighlightCleanup && consecutiveHighlightCleanupAttempts < 3 {
                    hasPendingHighlightCleanup = true
                    consecutiveHighlightCleanupAttempts += 1
                    DispatchQueue.main.async { [weak self] in
                        self?.flushLineHighlightDiscrepancies()
                    }
                }
            } else {
                consecutiveHighlightCleanupAttempts = 0
            }
        }

        // 2. Persistent Search Match Highlights (Viewport Culled)
        if !searchMatchRanges.isEmpty {
            let sel = selectedRange()
            let dirtyMinY = clippedRect.minY - 6
            let dirtyMaxY = clippedRect.maxY + 6
            let matchBase = activeTheme.searchMatchNSColor

            for match in searchMatchRanges where NSMaxRange(match) <= ns.length {
                let gr = lm.glyphRange(forCharacterRange: match, actualCharacterRange: nil)
                let box = lm.boundingRect(forGlyphRange: gr, in: tc)
                let drawBox = NSRect(
                    x: box.minX + textContainerInset.width,
                    y: box.minY + textContainerInset.height + 1,
                    width: max(2, box.width),
                    height: max(4, box.height - 2)
                )
                if drawBox.maxY < dirtyMinY || drawBox.minY > dirtyMaxY { continue }
                let isActiveMatch = NSEqualRanges(match, sel)
                let path = NSBezierPath(roundedRect: drawBox, xRadius: 3, yRadius: 3)
                matchBase.withAlphaComponent(isActiveMatch ? 0.48 : 0.24).setFill()
                path.fill()
                if isActiveMatch {
                    matchBase.withAlphaComponent(0.92).setStroke()
                    path.lineWidth = 1.1
                    path.stroke()
                }
            }
        }

        // 2b. Same-Symbol Occurrence Highlights (subtle rounded pills for matching $regs / labels / opcodes)
        if !symbolOccurrenceRanges.isEmpty && searchMatchRanges.isEmpty {
            let dirtyMinY = clippedRect.minY - 6
            let dirtyMaxY = clippedRect.maxY + 6
            let occColor = activeTheme.labelNSColor
            for r in symbolOccurrenceRanges where NSMaxRange(r) <= ns.length {
                let gr = lm.glyphRange(forCharacterRange: r, actualCharacterRange: nil)
                let box = lm.boundingRect(forGlyphRange: gr, in: tc)
                guard box.width > 1 && box.height > 1 else { continue }
                let drawBox = NSRect(
                    x: box.minX + textContainerInset.width - 1.5,
                    y: box.minY + textContainerInset.height + 1.5,
                    width: box.width + 3,
                    height: max(4, box.height - 3)
                )
                if drawBox.maxY < dirtyMinY || drawBox.minY > dirtyMaxY { continue }
                let path = NSBezierPath(roundedRect: drawBox, xRadius: 3.0, yRadius: 3.0)
                occColor.withAlphaComponent(0.11).setFill()
                path.fill()
                occColor.withAlphaComponent(0.28).setStroke()
                path.lineWidth = 0.75
                path.stroke()
            }
        }

        // 3. Matching Parentheses Highlight
        if !matchedParenRanges.isEmpty {
            let parenRects = computeMatchedParenRects()
            for r in parenRects where r.intersects(clippedRect) {
                let drawRect = NSRect(x: r.minX, y: r.minY + 1, width: r.width, height: max(4, r.height - 2))
                let path = NSBezierPath(roundedRect: drawRect, xRadius: 2.5, yRadius: 2.5)
                activeTheme.accentNSColor.withAlphaComponent(0.20).setFill()
                path.fill()
                activeTheme.accentNSColor.withAlphaComponent(0.55).setStroke()
                path.lineWidth = 1.0
                path.stroke()
            }
        }

        // 4. VS Code-Style Wavy Squiggly Underlines (Cached Line Offsets + Viewport Culling!)
        guard !liveDiagnostics.isEmpty, let ctx = NSGraphicsContext.current?.cgContext else { return }
        let lineOffsets = getLineOffsets(for: ns)
        let dirtyMinY = clippedRect.minY - 8
        let dirtyMaxY = clippedRect.maxY + 8

        for diag in liveDiagnostics {
            let lIdx = diag.line - 1
            guard lIdx >= 0 && lIdx < lineOffsets.count - 1 else { continue }
            let lineStart = lineOffsets[lIdx]
            var lineEnd = lineOffsets[lIdx + 1]
            while lineEnd > lineStart {
                let ch = ns.character(at: lineEnd - 1)
                if ch == 10 || ch == 13 { lineEnd -= 1 } else { break }
            }
            let start = min(lineEnd, lineStart + max(0, diag.column - 1))
            let end = min(lineEnd, start + max(1, diag.length))
            guard end > start else { continue }
            let glyphRange = lm.glyphRange(forCharacterRange: NSRange(location: start, length: end - start), actualCharacterRange: nil)
            let bbox = lm.boundingRect(forGlyphRange: glyphRange, in: tc)
            guard bbox.width > 1 else { continue }

            let y = bbox.maxY + textContainerInset.height - 2.0
            if y < dirtyMinY || y > dirtyMaxY { continue }
            let x0 = bbox.minX + textContainerInset.width
            let x1 = bbox.maxX + textContainerInset.width

            ctx.saveGState()
            ctx.setStrokeColor(diag.severity.nsColor.withAlphaComponent(0.90).cgColor)
            ctx.setLineWidth(1.35)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            let wave = CGMutablePath()
            let step: CGFloat = 3.0
            let amp: CGFloat = 1.4
            wave.move(to: CGPoint(x: x0, y: y))
            var x = x0
            var up = true
            while x < x1 {
                let nextX = min(x1, x + step)
                wave.addLine(to: CGPoint(x: nextX, y: y + (up ? -amp : amp)))
                up.toggle()
                x = nextX
            }
            ctx.addPath(wave)
            ctx.strokePath()
            ctx.restoreGState()
        }
    }
}

// MARK: - Compact Dynamic Line Number Gutter (Breakpoints, Diagnostic Tooltips & O(log N) Line Lookup)

final class LineNumberRulerView: NSRulerView {
    weak var textView: NSTextView?
    var errorLines: Set<Int> = []
    var warningLines: Set<Int> = []
    var hintLines: Set<Int> = []
    var diagnosticMessagesByLine: [Int: String] = [:]
    var breakpointLines: Set<Int> = []
    var breakpointsEnabled: Bool = true
    var activePCLine: Int? = nil
    var onToggleBreakpoint: ((Int) -> Void)?

    var activeTheme: MarsTheme = MarsTheme.all[0]
    var fontFamily: String = MarsFonts.systemMonoSentinel
    var scaledFontSize: CGFloat = 13.5

    private var hoverTrackingArea: NSTrackingArea?
    private var hoveredLine: Int? = nil

    init(textView: NSTextView) {
        self.textView = textView
        super.init(scrollView: textView.enclosingScrollView, orientation: .verticalRuler)
        self.clientView = textView
        self.ruleThickness = 36
        self.clipsToBounds = true
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = hoverTrackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    func applyAppearance(theme: MarsTheme, settings: MarsSettingsModel) {
        activeTheme = theme
        fontFamily = settings.editorFontFamily
        scaledFontSize = CGFloat(settings.editorFontSize * settings.uiScale)
        updateRuleThicknessIfNeeded()
        needsDisplay = true
    }

    func updateRuleThicknessIfNeeded() {
        let totalLines = (textView as? MipsNSTextView)?.lineCount() ?? 1
        let digitCount = max(2, String(max(1, totalLines)).count)
        let gutterFontSize = max(9.5, scaledFontSize * 0.84)
        let numFont = MarsFonts.nsMonoFont(family: fontFamily, size: gutterFontSize, weight: .semibold)
        let sample = String(repeating: "8", count: digitCount) as NSString
        let digitsWidth = ceil(sample.size(withAttributes: [.font: numFont]).width)

        // Compact left diagnostic/breakpoint margin (11pt) + measured digits + crisp right padding (6pt) + 1pt hairline
        let desired = max(34, 11.0 + digitsWidth + 6.0 + 1.0)
        if abs(ruleThickness - desired) > 0.5 {
            ruleThickness = desired
        }
    }

    private func lineNumber(atRulerPoint point: NSPoint) -> Int? {
        guard let tv = textView as? MipsNSTextView,
              let lm = tv.layoutManager,
              let tc = tv.textContainer else { return nil }
        let ptInTV = self.convert(point, to: tv)
        let tcOrigin = tv.textContainerOrigin
        let ptInContainer = NSPoint(x: 0, y: ptInTV.y - tcOrigin.y)
        guard ptInContainer.y >= 0 else { return nil }

        let ns = tv.string as NSString
        if ns.length == 0 {
            let extra = lm.extraLineFragmentRect
            if extra.height > 0 && ptInContainer.y <= extra.maxY {
                return 1
            }
            return nil
        }

        let extra = lm.extraLineFragmentRect
        if extra.height > 0 && ptInContainer.y >= extra.minY && ptInContainer.y <= extra.maxY {
            return tv.lineCount()
        }

        var fraction: CGFloat = 0
        let glyphIdx = lm.glyphIndex(for: ptInContainer, in: tc, fractionOfDistanceThroughGlyph: &fraction)
        guard glyphIdx < lm.numberOfGlyphs else { return nil }
        let lineRect = lm.lineFragmentRect(forGlyphAt: glyphIdx, effectiveRange: nil)
        guard ptInContainer.y >= lineRect.minY && ptInContainer.y <= lineRect.maxY else { return nil }
        let charIdx = lm.characterIndexForGlyph(at: glyphIdx)
        return tv.lineNumber(forUTF16Offset: charIdx)
    }

    override func mouseDown(with event: NSEvent) {
        let localPt = convert(event.locationInWindow, from: nil)
        if let line = lineNumber(atRulerPoint: localPt) {
            onToggleBreakpoint?(line)
            return
        }
        super.mouseDown(with: event)
    }

    override func mouseMoved(with event: NSEvent) {
        let localPt = convert(event.locationInWindow, from: nil)
        let line = lineNumber(atRulerPoint: localPt)
        if line != hoveredLine {
            hoveredLine = line
            if let line, let diagMsg = diagnosticMessagesByLine[line] {
                toolTip = diagMsg
            } else if let line, breakpointLines.contains(line) {
                toolTip = "Breakpoint on line \(line) — click to remove"
            } else if let line, activePCLine == line {
                toolTip = "Current PC at line \(line) — click to add breakpoint"
            } else if let line {
                toolTip = "Click to add breakpoint on line \(line)"
            } else {
                toolTip = nil
            }
            needsDisplay = true
        }
        super.mouseMoved(with: event)
    }

    override func mouseExited(with event: NSEvent) {
        if hoveredLine != nil {
            hoveredLine = nil
            needsDisplay = true
        }
        toolTip = nil
        super.mouseExited(with: event)
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let textView,
              let lm = textView.layoutManager,
              let tc = textView.textContainer else { return }

        // On macOS 14+/26+, NSRulerView's internal _NSRulerContentView can pass an
        // expanded overdraw rect covering the entire parent view (including the tab strip
        // above and the NSTextView to the right). Always clamp and clip strictly to `bounds`.
        let drawRect = rect.intersection(bounds)
        guard !drawRect.isEmpty else { return }

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSBezierPath.clip(bounds)

        activeTheme.gutterNSColor.setFill()
        drawRect.fill()

        NSColor.white.withAlphaComponent(0.08).setFill()
        NSRect(x: bounds.maxX - 1, y: drawRect.minY, width: 1, height: drawRect.height).fill()

        let tvVisible = textView.visibleRect
        let tcOrigin = textView.textContainerOrigin
        let visibleInContainer = NSRect(
            x: max(0, tvVisible.origin.x - tcOrigin.x),
            y: max(0, tvVisible.origin.y - tcOrigin.y),
            width: max(1, tvVisible.width),
            height: max(1, tvVisible.height)
        )
        let visibleGlyphRange = lm.glyphRange(forBoundingRect: visibleInContainer, in: tc)
        let ns = textView.string as NSString
        let mipsTV = textView as? MipsNSTextView

        let caretLoc = min(textView.selectedRange().location, ns.length)
        let caretLine = mipsTV?.lineNumber(forUTF16Offset: caretLoc) ?? 1

        let firstChar = visibleGlyphRange.length > 0 ? lm.characterIndexForGlyph(at: visibleGlyphRange.location) : 0
        var lineNumber = mipsTV?.lineNumber(forUTF16Offset: firstChar) ?? 1

        let gutterFontSize = max(9.5, scaledFontSize * 0.84)
        let numFont = MarsFonts.nsMonoFont(family: fontFamily, size: gutterFontSize, weight: .regular)
        let activeFont = MarsFonts.nsMonoFont(family: fontFamily, size: gutterFontSize, weight: .semibold)
        let rightPadding: CGFloat = 6.0

        func drawNumber(_ num: Int, in lineRect: NSRect) {
            let lineTopInTextView = NSPoint(x: 0, y: lineRect.origin.y + tcOrigin.y)
            let y = self.convert(lineTopInTextView, from: textView).y
            if y + lineRect.height < drawRect.minY - 2 || y > drawRect.maxY + 2 {
                return
            }

            let isCurrent = (num == caretLine)
            let isHovered = (num == hoveredLine)
            let isActivePC = (num == activePCLine)
            let isError = errorLines.contains(num)
            let isWarn = warningLines.contains(num)
            let isHint = hintLines.contains(num)
            let hasBreakpoint = breakpointLines.contains(num)

            if isError {
                NSColor.systemRed.withAlphaComponent(0.24).setFill()
                NSRect(x: 1, y: y + 1, width: bounds.width - 3, height: lineRect.height - 2).fill()
            } else if isWarn {
                NSColor.systemOrange.withAlphaComponent(0.20).setFill()
                NSRect(x: 1, y: y + 1, width: bounds.width - 3, height: lineRect.height - 2).fill()
            } else if isActivePC {
                activeTheme.accentNSColor.withAlphaComponent(0.18).setFill()
                NSRect(x: 0, y: y, width: bounds.width - 1, height: lineRect.height).fill()
            } else if isCurrent {
                activeTheme.accentNSColor.withAlphaComponent(0.10).setFill()
                NSRect(x: 0, y: y, width: bounds.width - 1, height: lineRect.height).fill()
            } else if isHovered {
                NSColor.white.withAlphaComponent(0.045).setFill()
                NSRect(x: 0, y: y, width: bounds.width - 1, height: lineRect.height).fill()
            }

            if hasBreakpoint {
                let bpSize: CGFloat = 7.0
                let bpRect = NSRect(x: 3.0, y: y + (lineRect.height - bpSize) / 2.0, width: bpSize, height: bpSize)
                let bpPath = NSBezierPath(ovalIn: bpRect)
                if breakpointsEnabled {
                    NSColor.systemRed.setFill()
                    bpPath.fill()
                    NSColor.white.withAlphaComponent(0.45).setStroke()
                    bpPath.lineWidth = 0.75
                    bpPath.stroke()
                } else {
                    NSColor.systemRed.withAlphaComponent(0.25).setFill()
                    bpPath.fill()
                    NSColor.systemRed.withAlphaComponent(0.75).setStroke()
                    bpPath.lineWidth = 1.0
                    bpPath.stroke()
                }
            } else if isActivePC {
                let arrowH: CGFloat = 6.8
                let arrowW: CGFloat = 5.4
                let cy = y + lineRect.height * 0.5
                let tri = NSBezierPath()
                tri.move(to: NSPoint(x: 3.2, y: cy - arrowH * 0.5))
                tri.line(to: NSPoint(x: 3.2 + arrowW, y: cy))
                tri.line(to: NSPoint(x: 3.2, y: cy + arrowH * 0.5))
                tri.close()
                NSColor(hex: activeTheme.pcHighlightHex).setFill()
                tri.fill()
            } else if isHovered {
                // Discoverable translucent ghost breakpoint preview on hover
                let bpSize: CGFloat = 6.8
                let bpRect = NSRect(x: 3.0, y: y + (lineRect.height - bpSize) / 2.0, width: bpSize, height: bpSize)
                let bpPath = NSBezierPath(ovalIn: bpRect)
                NSColor.systemRed.withAlphaComponent(0.24).setFill()
                bpPath.fill()
                NSColor.systemRed.withAlphaComponent(0.68).setStroke()
                bpPath.lineWidth = 0.9
                bpPath.stroke()
            } else if isError || isWarn || isHint {
                let dotColor: NSColor = isError ? .systemRed : (isWarn ? .systemOrange : .systemTeal)
                dotColor.setFill()
                NSBezierPath(ovalIn: NSRect(x: 4.0, y: y + (lineRect.height - 4.5) / 2.0, width: 4.5, height: 4.5)).fill()
            }

            let label = "\(num)" as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: isCurrent ? activeFont : numFont,
                .foregroundColor: isError
                    ? NSColor.systemRed
                    : (isCurrent ? activeTheme.accentNSColor : activeTheme.mutedTextNSColor.withAlphaComponent(0.78))
            ]
            let size = label.size(withAttributes: attrs)
            let drawPt = NSPoint(
                x: bounds.width - size.width - rightPadding - 1,
                y: y + (lineRect.height - size.height) * 0.52
            )
            label.draw(at: drawPt, withAttributes: attrs)
        }

        var glyphIdx = visibleGlyphRange.location
        while glyphIdx < NSMaxRange(visibleGlyphRange) {
            let charIdx = lm.characterIndexForGlyph(at: glyphIdx)
            let lineRange = ns.lineRange(for: NSRange(location: charIdx, length: 0))
            let lineGlyphRange = lm.glyphRange(forCharacterRange: lineRange, actualCharacterRange: nil)
            let lineRect = lm.lineFragmentRect(forGlyphAt: glyphIdx, effectiveRange: nil)
            drawNumber(lineNumber, in: lineRect)
            glyphIdx = NSMaxRange(lineGlyphRange)
            lineNumber += 1
        }

        // Draw line number for trailing empty line ONLY when the end of the document is visible
        let extra = lm.extraLineFragmentRect
        if extra.height > 0 && NSMaxRange(visibleGlyphRange) >= lm.numberOfGlyphs {
            drawNumber(lineNumber, in: extra)
        }
    }
}
