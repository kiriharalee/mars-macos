import SwiftUI
import AppKit
import QuartzCore

// MARK: - MIPS Editor Container (Tabs + Mode Pill + Find Bar + Code Editor + Smart Diagnostics + Completions)

public struct MipsEditorPaneView: View {
    @Bindable var workspace: MarsWorkspace
    @ViewState private var activeLineBeforeCaret: String = ""
    @ViewState private var completionInsertToken: Int = 0
    @ViewState private var completionInsertText: String = ""
    @ViewState private var showAllProblemsPopover: Bool = false

    private var theme: MarsTheme { workspace.activeTheme }
    private var s: CGFloat { workspace.uiScale }

    private var completions: [MipsCompletionItem] {
        guard workspace.settings.popupInstructionGuidance, let doc = workspace.activeDocument else { return [] }
        let instPool = workspace.settings.extendedAssembler ? workspace.allInstructions : workspace.basicInstructions
        return MipsStaticAnalyzer.completions(
            beforeCaretOnLine: activeLineBeforeCaret,
            mode: workspace.settings.suggestionMode,
            prefixLength: workspace.settings.popupPrefixLength,
            instructions: instPool,
            directives: workspace.directives,
            source: doc.content
        )
    }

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

            if workspace.showFindBar {
                findAndReplaceBar
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(theme.surfaceColor)
                Divider()
            }

            if let doc = workspace.activeDocument {
                ZStack(alignment: .bottomTrailing) {
                    MipsTextViewRepresentable(
                        document: doc,
                        settings: workspace.settings,
                        theme: theme,
                        errors: workspace.errors.filter { err in
                            guard err.line > 0 else { return false }
                            if err.filename.isEmpty { return true }
                            if let url = doc.fileURL {
                                return err.filename == url.path || URL(fileURLWithPath: err.filename).lastPathComponent == url.lastPathComponent
                            }
                            return URL(fileURLWithPath: err.filename).lastPathComponent == doc.displayName
                        },
                        liveDiagnostics: workspace.settings.suggestionMode == .smart ? workspace.liveDiagnostics : [],
                        findQuery: workspace.findQuery,
                        replaceQuery: workspace.replaceQuery,
                        findCaseSensitive: workspace.findCaseSensitive,
                        findTriggerToken: workspace.findTriggerToken,
                        findForward: workspace.findDirectionForward,
                        replaceTriggerToken: workspace.replaceTriggerToken,
                        replaceAllTriggerToken: workspace.replaceAllTriggerToken,
                        completionInsertText: completionInsertText,
                        completionInsertToken: completionInsertToken,
                        onLineBeforeCaretChanged: { prefix in
                            activeLineBeforeCaret = prefix
                        },
                        onUserEdited: {
                            workspace.notifyActiveDocumentEdited()
                        }
                    )
                    .id(doc.id)

                    if !completions.isEmpty {
                        completionOverlay
                            .padding(14)
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                }
                .animation(.easeOut(duration: 0.14), value: completions.count)

                // VS Code-style Smart Diagnostic Banner + 1-Click Quick Fix
                if workspace.settings.suggestionMode == .smart, let diag = activeLineDiagnostic {
                    Divider()
                    smartDiagnosticBar(diag)
                }
            } else {
                emptyEditorState
            }
        }
        .background(theme.canvasColor)
    }

    // MARK: - Document Tab Strip + Smart/Original Switcher + Auto-Save Toggle

    private var documentTabStrip: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(workspace.documents) { doc in
                        let isSelected = (doc.id == workspace.activeDocumentId)
                        HStack(spacing: 6) {
                            Image(systemName: "doc.text")
                                .font(workspace.uiFont(11))
                                .foregroundStyle(isSelected ? theme.accentColor : Color.secondary)
                            Text(doc.displayName)
                                .font(workspace.uiFont(12, weight: isSelected ? .semibold : .regular))
                                .lineLimit(1)
                            if doc.isDirty {
                                Circle()
                                    .fill(theme.accentColor)
                                    .frame(width: 6, height: 6)
                            }
                            Button {
                                workspace.closeDocument(doc)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9 * s, weight: .bold))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Close \(doc.displayName)")
                        }
                        .padding(.horizontal, 10 * s)
                        .padding(.vertical, 5 * s)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(isSelected ? theme.accentColor.opacity(0.16) : Color.clear)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(isSelected ? theme.accentColor.opacity(0.38) : Color.clear, lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            workspace.activeDocumentId = doc.id
                            workspace.runLiveAnalysisNow()
                        }
                    }
                }
                .padding(.leading, 10)
                .padding(.vertical, 5)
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
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("New MIPS File or Template")

            // Right side of tab bar: 1-Click Smart IDE / Original MARS Mode & Auto-Save pills
            HStack(spacing: 6) {
                Button {
                    workspace.settings.suggestionMode = (workspace.settings.suggestionMode == .smart) ? .original : .smart
                    workspace.syncBackendSettings()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: workspace.settings.suggestionMode.symbolName)
                        Text(workspace.settings.suggestionMode == .smart ? "Smart IDE" : "Original MARS")
                    }
                    .font(workspace.uiFont(10.5, weight: .semibold))
                    .padding(.horizontal, 8)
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
                        Text("Auto-Save")
                    }
                    .font(workspace.uiFont(10.5, weight: .medium))
                    .padding(.horizontal, 7)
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
            .padding(.trailing, 10)
        }
        .background(theme.surfaceColor)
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
                    workspace.applyQuickFix(diag)
                } label: {
                    Label("Quick Fix: \(fix)", systemImage: "wand.and.stars")
                        .font(workspace.uiFont(11, weight: .semibold))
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
                .buttonStyle(.bordered)
                .controlSize(.small)
                .popover(isPresented: $showAllProblemsPopover, arrowEdge: .top) {
                    allProblemsPopover
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(diag.severity.color.opacity(0.11))
    }

    private var allProblemsPopover: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Live MIPS Problems (\(workspace.liveDiagnostics.count))")
                .font(.headline)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(workspace.liveDiagnostics) { d in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: d.severity.symbolName)
                                .foregroundStyle(d.severity.color)
                                .font(.caption)
                                .padding(.top, 2)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Line \(d.line) [\(d.code)]: \(d.message)")
                                    .font(.system(size: 11.5, weight: .medium))
                                if let tip = d.suggestion {
                                    Text(tip)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if d.replacementToken != nil {
                                Button("Fix") {
                                    workspace.applyQuickFix(d)
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.mini)
                            }
                        }
                        .padding(8)
                        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .contentShape(Rectangle())
                        .onTapGesture {
                            workspace.activeDocument?.jumpTo(line: d.line)
                            showAllProblemsPopover = false
                        }
                    }
                }
            }
            .frame(maxHeight: 280)
        }
        .padding(14)
        .frame(width: 460)
        .preferredColorScheme(.dark)
        .tint(theme.accentColor)
    }

    // MARK: - Find & Replace Bar

    private var findAndReplaceBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .font(workspace.uiFont(11.5))
                    TextField("Find in file…", text: $workspace.findQuery)
                        .textFieldStyle(.plain)
                        .font(workspace.uiFont(12.5))
                        .frame(minWidth: 140 * s, maxWidth: 220 * s)
                        .onSubmit {
                            workspace.findDirectionForward = true
                            workspace.findTriggerToken &+= 1
                        }
                    Toggle("Aa", isOn: $workspace.findCaseSensitive)
                        .toggleStyle(.button)
                        .controlSize(.mini)
                        .help("Match Case")
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(theme.elevatedColor, in: RoundedRectangle(cornerRadius: 7, style: .continuous))

                HStack(spacing: 2) {
                    Button {
                        workspace.findDirectionForward = false
                        workspace.findTriggerToken &+= 1
                    } label: { Image(systemName: "chevron.up") }
                    .help("Previous Match (⇧⌘G)")

                    Button {
                        workspace.findDirectionForward = true
                        workspace.findTriggerToken &+= 1
                    } label: { Image(systemName: "chevron.down") }
                    .help("Next Match (⌘G)")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Divider().frame(height: 18)

                TextField("Replace with…", text: $workspace.replaceQuery)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .font(workspace.uiFont(12))
                    .frame(minWidth: 110 * s, maxWidth: 180 * s)

                Button("Replace") { workspace.replaceTriggerToken &+= 1 }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                Button("All") { workspace.replaceAllTriggerToken &+= 1 }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                Button {
                    workspace.showFindBar = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Close Find Bar")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .glassEffect(.regular, in: .rect(cornerRadius: 12))
        }
    }

    // MARK: - Context-Aware Autocomplete Popover (Original MARS & Smart IDE)

    private var completionOverlay: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(
                    workspace.settings.suggestionMode == .smart ? "Smart Suggestions" : "MARS Instruction Guide",
                    systemImage: workspace.settings.suggestionMode.symbolName
                )
                .font(workspace.uiFont(11, weight: .semibold))
                .foregroundStyle(theme.accentColor)
                Spacer()
                Text("Click to insert")
                    .font(workspace.uiFont(10))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.top, 7)

            Divider()

            VStack(alignment: .leading, spacing: 2) {
                ForEach(completions) { item in
                    Button {
                        completionInsertText = item.insertText
                        completionInsertToken &+= 1
                        activeLineBeforeCaret = ""
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(item.title)
                                .font(workspace.monoFont(11.5, weight: .semibold))
                                .foregroundStyle(.primary)
                                .frame(minWidth: 150 * s, alignment: .leading)
                            Text(item.detail)
                                .font(workspace.uiFont(11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            Text(item.badge)
                                .font(workspace.uiFont(9.5, weight: .semibold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(badgeColor(item.kind).opacity(0.20), in: Capsule())
                                .foregroundStyle(badgeColor(item.kind))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.bottom, 6)
        }
        .frame(width: min(580, 460 * s))
        .glassEffect(.regular, in: .rect(cornerRadius: 14))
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
        VStack(spacing: 14) {
            Image(systemName: "cpu")
                .font(.system(size: 40 * s, weight: .light))
                .foregroundStyle(theme.accentColor.opacity(0.8))
            Text("No MIPS File Open")
                .font(workspace.uiFont(18, weight: .semibold))
            Text("Create a new assembly program, pick a starter template, or open an existing .asm / .s file.")
                .font(workspace.uiFont(13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380 * s)
            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 10) {
                    Button("New File") { workspace.newDocument() }
                        .buttonStyle(.glassProminent)
                    Button("Open File…") { workspace.openFilePanel() }
                        .buttonStyle(.glass)
                    Button("Templates…") { workspace.showTemplateSheet = true }
                        .buttonStyle(.glass)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - AppKit NSTextView with Dark Themes, Font Picker, Squiggles, Smooth Cursor & Typing FX

struct MipsTextViewRepresentable: NSViewRepresentable {
    @Bindable var document: MarsDocument
    let settings: MarsSettingsModel
    let theme: MarsTheme
    let errors: [AssemblerErrorItem]
    let liveDiagnostics: [MipsLiveDiagnostic]
    let findQuery: String
    let replaceQuery: String
    let findCaseSensitive: Bool
    let findTriggerToken: Int
    let findForward: Bool
    let replaceTriggerToken: Int
    let replaceAllTriggerToken: Int
    let completionInsertText: String
    let completionInsertToken: Int
    let onLineBeforeCaretChanged: (String) -> Void
    let onUserEdited: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsetsZero
        scrollView.scrollerInsets = NSEdgeInsetsZero
        scrollView.backgroundColor = theme.canvasNSColor

        let textView = MipsNSTextView(frame: .zero)
        textView.delegate = context.coordinator
        textView.isEditable = true
        textView.isSelectable = true
        textView.allowsUndo = true
        textView.isRichText = false
        textView.importsGraphics = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.usesFindBar = false
        textView.drawsBackground = true
        textView.textContainerInset = NSSize(width: 10, height: 12)
        textView.minSize = NSSize(width: 0, height: 400)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = true
        textView.autoresizingMask = [.width, .height]
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)

        textView.applyAppearance(theme: theme, settings: settings)
        textView.string = document.content

        scrollView.documentView = textView

        let ruler = LineNumberRulerView(textView: textView)
        ruler.applyAppearance(theme: theme, settings: settings)
        scrollView.verticalRulerView = ruler
        scrollView.hasVerticalRuler = true
        scrollView.rulersVisible = settings.showLineNumbers

        context.coordinator.textView = textView
        context.coordinator.rulerView = ruler
        context.coordinator.scrollView = scrollView
        context.coordinator.lastContentSnapshot = document.content
        context.coordinator.applySyntaxHighlighting()
        context.coordinator.updateDiagnostics(errors: errors, live: liveDiagnostics)

        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.refreshCursorTarget(immediate: true)

        NotificationCenter.default.addObserver(
            context.coordinator,
            selector: #selector(Coordinator.boundsDidChange(_:)),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )
        scrollView.contentView.postsBoundsChangedNotifications = true

        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }

        let appearanceKey = "\(theme.id)|\(settings.editorFontFamily)|\(settings.editorFontSize)|\(settings.uiScale)|\(settings.editorTabSize)|\(settings.autoIndent)|\(settings.highlightCurrentLine)|\(settings.showLineNumbers)|\(settings.cursorStyle.rawValue)|\(settings.cursorBlinkMode.rawValue)|\(settings.typingEffectsEnabled)|\(settings.smoothCursorEnabled)|\(settings.cursorTrailEnabled)|\(settings.keystrokeGlowEnabled)|\(settings.activeLineGlowEnabled)"
        if context.coordinator.lastAppearanceKey != appearanceKey {
            context.coordinator.lastAppearanceKey = appearanceKey
            scrollView.backgroundColor = theme.canvasNSColor
            scrollView.rulersVisible = settings.showLineNumbers
            textView.applyAppearance(theme: theme, settings: settings)
            context.coordinator.rulerView?.applyAppearance(theme: theme, settings: settings)
        }

        if !context.coordinator.isUpdatingFromTextView && textView.string != document.content {
            let savedRange = textView.selectedRange()
            textView.string = document.content
            textView.invalidateLineOffsetsCache()
            context.coordinator.lastContentSnapshot = document.content
            context.coordinator.applySyntaxHighlighting(in: nil)
            let clamped = NSRange(location: min(savedRange.location, (document.content as NSString).length), length: 0)
            textView.setSelectedRange(clamped)
            textView.refreshCursorTarget(immediate: true)
        }

        let styleKey = "\(theme.id)|\(settings.editorFontFamily)|\(settings.editorFontSize)|\(settings.uiScale)"
        if context.coordinator.lastStyleKey != styleKey {
            context.coordinator.lastStyleKey = styleKey
            context.coordinator.applySyntaxHighlighting(in: nil)
            textView.refreshCursorTarget(immediate: true)
            context.coordinator.rulerView?.needsDisplay = true
        }

        context.coordinator.updateDiagnostics(errors: errors, live: liveDiagnostics)

        if context.coordinator.lastJumpToken != document.pendingJumpToken, let line = document.pendingJumpLine {
            context.coordinator.lastJumpToken = document.pendingJumpToken
            context.coordinator.jumpToLine(line)
        }

        if context.coordinator.lastFindToken != findTriggerToken {
            context.coordinator.lastFindToken = findTriggerToken
            context.coordinator.performFind(forward: findForward)
        }
        if context.coordinator.lastReplaceToken != replaceTriggerToken {
            context.coordinator.lastReplaceToken = replaceTriggerToken
            context.coordinator.performReplaceCurrent()
        }
        if context.coordinator.lastReplaceAllToken != replaceAllTriggerToken {
            context.coordinator.lastReplaceAllToken = replaceAllTriggerToken
            context.coordinator.performReplaceAll()
        }

        if context.coordinator.lastCompletionToken != completionInsertToken && !completionInsertText.isEmpty {
            context.coordinator.lastCompletionToken = completionInsertToken
            context.coordinator.insertCompletion(completionInsertText)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MipsTextViewRepresentable
        weak var textView: MipsNSTextView?
        weak var rulerView: LineNumberRulerView?
        weak var scrollView: NSScrollView?
        var isUpdatingFromTextView = false
        var lastContentSnapshot: String = ""
        var lastStyleKey: String = ""
        var lastAppearanceKey: String = ""
        var lastDiagnosticsSignature: Int = 0
        var lastJumpToken: Int = 0
        var lastFindToken: Int = 0
        var lastReplaceToken: Int = 0
        var lastReplaceAllToken: Int = 0
        var lastCompletionToken: Int = 0

        private static let sharedParagraphStyle: NSParagraphStyle = {
            let p = NSMutableParagraphStyle()
            p.lineHeightMultiple = 1.24
            return p
        }()

        init(_ parent: MipsTextViewRepresentable) {
            self.parent = parent
            self.lastStyleKey = "\(parent.theme.id)|\(parent.settings.editorFontFamily)|\(parent.settings.editorFontSize)|\(parent.settings.uiScale)"
            self.lastAppearanceKey = "\(parent.theme.id)|\(parent.settings.editorFontFamily)|\(parent.settings.editorFontSize)|\(parent.settings.uiScale)|\(parent.settings.editorTabSize)|\(parent.settings.autoIndent)|\(parent.settings.highlightCurrentLine)|\(parent.settings.showLineNumbers)|\(parent.settings.cursorStyle.rawValue)|\(parent.settings.cursorBlinkMode.rawValue)|\(parent.settings.typingEffectsEnabled)|\(parent.settings.smoothCursorEnabled)|\(parent.settings.cursorTrailEnabled)|\(parent.settings.keystrokeGlowEnabled)|\(parent.settings.activeLineGlowEnabled)"
            self.lastJumpToken = parent.document.pendingJumpToken
            self.lastFindToken = parent.findTriggerToken
            self.lastReplaceToken = parent.replaceTriggerToken
            self.lastReplaceAllToken = parent.replaceAllTriggerToken
            self.lastCompletionToken = parent.completionInsertToken
        }

        @objc func boundsDidChange(_ notification: Notification) {
            rulerView?.needsDisplay = true
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = textView else { return }
            tv.invalidateLineOffsetsCache()
            let currentText = tv.string
            let delta = abs(currentText.utf16.count - lastContentSnapshot.utf16.count)
            if currentText != lastContentSnapshot {
                lastContentSnapshot = currentText
                isUpdatingFromTextView = true
                parent.document.content = currentText
                parent.document.isDirty = true
                isUpdatingFromTextView = false
                parent.onUserEdited()
            }

            // O(1) incremental line highlighting for interactive typing; full pass only on big pastes
            let ns = currentText as NSString
            if delta <= 64 && ns.length > 0 {
                let loc = min(tv.selectedRange().location, ns.length)
                let editedStart = max(0, loc - delta - 2)
                let editedEnd = min(ns.length, loc + 2)
                let lineRange = ns.lineRange(for: NSRange(location: editedStart, length: max(0, editedEnd - editedStart)))
                applySyntaxHighlighting(in: lineRange)
            } else {
                applySyntaxHighlighting(in: nil)
            }
            updateCursorLocation()
            updateLineBeforeCaret()
            tv.refreshCursorTarget(immediate: false)
            rulerView?.needsDisplay = true
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            updateCursorLocation()
            updateLineBeforeCaret()
            textView?.refreshCursorTarget(immediate: false)
            textView?.needsDisplay = true
            rulerView?.needsDisplay = true
        }

        func updateDiagnostics(errors: [AssemblerErrorItem], live: [MipsLiveDiagnostic]) {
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
            }
            let sig = hasher.finalize()
            guard sig != lastDiagnosticsSignature else { return }
            lastDiagnosticsSignature = sig

            var errLines = Set<Int>()
            var warnLines = Set<Int>()
            var hintLines = Set<Int>()
            for e in errors where e.line > 0 {
                if e.isWarning { warnLines.insert(e.line) } else { errLines.insert(e.line) }
            }
            for d in live {
                switch d.severity {
                case .error: errLines.insert(d.line)
                case .warning: warnLines.insert(d.line)
                case .hint: hintLines.insert(d.line)
                }
            }
            rulerView?.errorLines = errLines
            rulerView?.warningLines = warnLines
            rulerView?.hintLines = hintLines
            rulerView?.needsDisplay = true

            textView?.liveDiagnostics = live
            textView?.needsDisplay = true
        }

        private func updateCursorLocation() {
            guard let tv = textView else { return }
            let ns = tv.string as NSString
            let loc = min(tv.selectedRange().location, ns.length)
            // Zero-allocation UTF-16 scan for line & column
            var line = 1
            var lastNewlineEnd = 0
            var i = 0
            while i < loc {
                if ns.character(at: i) == 10 { // '\n'
                    line &+= 1
                    lastNewlineEnd = i &+ 1
                }
                i &+= 1
            }
            let col = (loc - lastNewlineEnd) + 1
            if parent.document.cursorLine != line {
                parent.document.cursorLine = line
            }
            if parent.document.cursorColumn != col {
                parent.document.cursorColumn = col
            }
        }

        private func updateLineBeforeCaret() {
            guard let tv = textView else { return }
            let ns = tv.string as NSString
            let loc = min(tv.selectedRange().location, ns.length)
            let lineRange = ns.lineRange(for: NSRange(location: loc, length: 0))
            let beforeCaret = ns.substring(with: NSRange(location: lineRange.location, length: max(0, loc - lineRange.location)))
            parent.onLineBeforeCaretChanged(beforeCaret)
        }

        func insertCompletion(_ text: String) {
            guard let tv = textView else { return }
            let ns = tv.string as NSString
            let loc = min(tv.selectedRange().location, ns.length)
            var start = loc
            while start > 0 {
                let c = ns.character(at: start - 1)
                if let s = UnicodeScalar(c), CharacterSet.alphanumerics.contains(s) || s == "." || s == "_" || s == "$" {
                    start -= 1
                } else {
                    break
                }
            }
            let replaceRange = NSRange(location: start, length: loc - start)
            if tv.shouldChangeText(in: replaceRange, replacementString: text) {
                tv.replaceCharacters(in: replaceRange, with: text)
                tv.didChangeText()
            }
        }

        func jumpToLine(_ lineNumber: Int) {
            guard let tv = textView else { return }
            let ns = tv.string as NSString
            var currentLine = 1
            var idx = 0
            while currentLine < lineNumber && idx < ns.length {
                let r = ns.lineRange(for: NSRange(location: idx, length: 0))
                idx = NSMaxRange(r)
                currentLine += 1
            }
            let targetRange = ns.lineRange(for: NSRange(location: min(idx, ns.length), length: 0))
            tv.setSelectedRange(targetRange)
            tv.scrollRangeToVisible(targetRange)
            tv.refreshCursorTarget(immediate: false)
            tv.window?.makeFirstResponder(tv)
        }

        func performFind(forward: Bool) {
            guard let tv = textView, !parent.findQuery.isEmpty else { return }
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
            }
        }

        func performReplaceCurrent() {
            guard let tv = textView, !parent.findQuery.isEmpty else { return }
            let sel = tv.selectedRange()
            let ns = tv.string as NSString
            if sel.length > 0 {
                let selectedText = ns.substring(with: sel)
                let match = parent.findCaseSensitive
                    ? (selectedText == parent.findQuery)
                    : (selectedText.caseInsensitiveCompare(parent.findQuery) == .orderedSame)
                if match {
                    if tv.shouldChangeText(in: sel, replacementString: parent.replaceQuery) {
                        tv.replaceCharacters(in: sel, with: parent.replaceQuery)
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
            let replaced = tv.string.replacingOccurrences(of: parent.findQuery, with: parent.replaceQuery, options: options)
            let fullRange = NSRange(location: 0, length: (tv.string as NSString).length)
            if tv.shouldChangeText(in: fullRange, replacementString: replaced) {
                tv.replaceCharacters(in: fullRange, with: replaced)
                tv.didChangeText()
            }
        }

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
            let boldFont = MarsFonts.nsMonoFont(family: parent.settings.editorFontFamily, size: scaledSize, weight: .semibold)
            let theme = parent.theme
            let para = Self.sharedParagraphStyle

            if targetRange.length > 0 {
                storage.beginEditing()
                storage.setAttributes([
                    .font: font,
                    .foregroundColor: theme.textNSColor,
                    .paragraphStyle: para
                ], range: targetRange)

                MipsSyntaxHighlighter.apply(
                    to: storage,
                    text: text,
                    range: targetRange,
                    boldFont: boldFont,
                    commentColor: theme.commentNSColor,
                    directiveColor: theme.directiveNSColor,
                    opcodeColor: theme.opcodeNSColor,
                    registerColor: theme.registerNSColor,
                    labelColor: theme.labelNSColor,
                    stringColor: theme.stringNSColor,
                    numberColor: theme.numberNSColor
                )
                storage.endEditing()
            }
            tv.typingAttributes = [
                .font: font,
                .foregroundColor: theme.textNSColor,
                .paragraphStyle: para
            ]
        }
    }
}

// MARK: - Syntax Highlighter (Incremental Line-Scoped + String-Aware Comments!)

enum MipsSyntaxHighlighter {
    private static let labelRegex = try! NSRegularExpression(pattern: #"(?m)^[ \t]*([A-Za-z_][A-Za-z0-9_.$]*):"#, options: [])
    private static let directiveRegex = try! NSRegularExpression(pattern: #"(?<![A-Za-z0-9_])\.[A-Za-z_][A-Za-z0-9_]*"#, options: [])
    private static let registerRegex = try! NSRegularExpression(pattern: #"\$(?:zero|at|v[01]|a[0-3]|t[0-9]|s[0-7]|k[01]|gp|sp|fp|ra|f(?:3[01]|[12]?[0-9])|3[01]|[12]?[0-9])\b"#, options: [])
    private static let numberRegex = try! NSRegularExpression(pattern: #"(?<![A-Za-z0-9_$.])(?:-?0[xX][0-9a-fA-F]+|-?\d+(?:\.\d+)?)\b"#, options: [])
    private static let opcodeRegex = try! NSRegularExpression(pattern: #"(?m)^(?:[ \t]*[A-Za-z_][A-Za-z0-9_.$]*:)?[ \t]+([A-Za-z][A-Za-z0-9_.]{1,12})\b"#, options: [])
    private static let stringOrCommentRegex = try! NSRegularExpression(pattern: #"("(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|#[^\n]*)"#, options: [])

    static func apply(
        to storage: NSTextStorage,
        text: String,
        range: NSRange,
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
        // Single-pass left-to-right scan for strings & comments so '#' inside strings is NEVER treated as a comment!
        stringOrCommentRegex.enumerateMatches(in: text, range: range) { m, _, _ in
            guard let m else { return }
            let firstChar = ns.character(at: m.range.location)
            if firstChar == 35 { // '#'
                storage.addAttribute(.foregroundColor, value: commentColor, range: m.range)
            } else {
                storage.addAttribute(.foregroundColor, value: stringColor, range: m.range)
            }
        }
    }
}

// MARK: - ProMotion 120Hz CADisplayLink Cursor & Keystroke FX Overlay (Dirty-Rect Optimized)

final class CursorEffectsOverlayView: NSView {
    struct SparkParticle {
        var x: CGFloat
        var y: CGFloat
        var vx: CGFloat
        var vy: CGFloat
        var life: CGFloat
        var maxLife: CGFloat
        var size: CGFloat
    }

    struct KeyGlowRipple {
        var center: CGPoint
        var life: CGFloat
        var maxLife: CGFloat
        var maxRadius: CGFloat
    }

    var cursorStyle: MarsCursorStyle = .bar
    var blinkMode: MarsCursorBlinkMode = .smoothPulse
    var effectsMasterEnabled: Bool = true
    var smoothCursorEnabled: Bool = true
    var cursorTrailEnabled: Bool = true
    var keystrokeGlowEnabled: Bool = true
    var accentColor: NSColor = NSColor(hex: 0xFF6B47)
    var isFocused: Bool = true

    private var currentRect: CGRect = .zero
    private var previousRect: CGRect = .zero
    private var targetRect: CGRect = .zero
    private var lastDrawnDirtyRect: CGRect = .null
    private var hasInitializedRect = false
    private var trailAlpha: CGFloat = 0
    private var blinkPhase: CGFloat = 0
    private var particles: [SparkParticle] = []
    private var ripples: [KeyGlowRipple] = []
    private var displayLinkObj: CADisplayLink?
    private var lastFrameTimestamp: CFTimeInterval = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            stopDisplayLink()
        } else if hasInitializedRect && isFocused {
            ensureDisplayLinkRunning()
        }
    }

    func updateTargetRect(_ rect: CGRect, immediate: Bool) {
        guard rect.height > 0 else { return }
        blinkPhase = 0
        if !hasInitializedRect || immediate || !effectsMasterEnabled || !smoothCursorEnabled {
            previousRect = rect
            currentRect = rect
            targetRect = rect
            trailAlpha = 0
            hasInitializedRect = true
        } else {
            let dx = rect.midX - currentRect.midX
            let dy = rect.midY - currentRect.midY
            let dist = hypot(dx, dy)
            if dist > 2.5 {
                previousRect = currentRect
                trailAlpha = cursorTrailEnabled ? min(0.62, max(0.24, dist / 90.0)) : 0
            }
            targetRect = rect
        }
        ensureDisplayLinkRunning()
        invalidateActiveDirtyRect()
    }

    func spawnKeystrokeFX(at rect: CGRect) {
        guard effectsMasterEnabled && keystrokeGlowEnabled && rect.height > 0 else { return }
        let c = CGPoint(x: rect.midX, y: rect.midY)
        ripples.append(KeyGlowRipple(center: c, life: 0, maxLife: 0.24, maxRadius: max(12, rect.height * 0.85)))
        if ripples.count > 10 { ripples.removeFirst(ripples.count - 10) }

        for _ in 0..<4 {
            let angle = CGFloat.random(in: 0..<(2 * .pi))
            let speed = CGFloat.random(in: 18...52)
            particles.append(SparkParticle(
                x: c.x, y: c.y,
                vx: cos(angle) * speed, vy: sin(angle) * speed - 10,
                life: 0, maxLife: CGFloat.random(in: 0.20...0.34),
                size: CGFloat.random(in: 1.8...3.0)
            ))
        }
        if particles.count > 40 { particles.removeFirst(particles.count - 40) }
        ensureDisplayLinkRunning()
        invalidateActiveDirtyRect()
    }

    private func ensureDisplayLinkRunning() {
        guard displayLinkObj == nil, window != nil else { return }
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
        let now = link.timestamp > 0 ? link.timestamp : CACurrentMediaTime()
        let rawDt = lastFrameTimestamp > 0 ? (now - lastFrameTimestamp) : (1.0 / 120.0)
        lastFrameTimestamp = now
        let dt = CGFloat(max(1.0 / 240.0, min(0.05, rawDt)))
        tick(dt: dt)
    }

    private func computeCurrentDirtyBounds() -> CGRect {
        guard hasInitializedRect else { return .null }
        var box = shapedRect(from: currentRect)
        if trailAlpha > 0.01 {
            box = box.union(shapedRect(from: previousRect))
        }
        for r in ripples {
            let rad = r.maxRadius + 2
            box = box.union(CGRect(x: r.center.x - rad, y: r.center.y - rad, width: rad * 2, height: rad * 2))
        }
        for pt in particles {
            let sz = pt.size + 2
            box = box.union(CGRect(x: pt.x - sz, y: pt.y - sz, width: sz * 2, height: sz * 2))
        }
        return box.insetBy(dx: -16, dy: -16)
    }

    private func invalidateActiveDirtyRect() {
        let currentBox = computeCurrentDirtyBounds()
        let dirty: CGRect
        if lastDrawnDirtyRect.isNull {
            dirty = currentBox
        } else if currentBox.isNull {
            dirty = lastDrawnDirtyRect
        } else {
            dirty = lastDrawnDirtyRect.union(currentBox)
        }
        lastDrawnDirtyRect = currentBox
        if !dirty.isNull && !dirty.isEmpty {
            setNeedsDisplay(dirty)
        }
    }

    private func tick(dt: CGFloat) {
        var needsRedraw = false

        if hasInitializedRect {
            let dx = targetRect.origin.x - currentRect.origin.x
            let dy = targetRect.origin.y - currentRect.origin.y
            let dw = targetRect.width - currentRect.width
            let dh = targetRect.height - currentRect.height
            if abs(dx) > 0.20 || abs(dy) > 0.20 || abs(dw) > 0.20 || abs(dh) > 0.20 {
                // Frame-rate-independent exponential glide (identical feel on 60Hz & 120Hz ProMotion!)
                let factor: CGFloat = (effectsMasterEnabled && smoothCursorEnabled) ? (1.0 - exp(-30.0 * dt)) : 1.0
                currentRect.origin.x += dx * factor
                currentRect.origin.y += dy * factor
                currentRect.size.width += dw * factor
                currentRect.size.height += dh * factor
                needsRedraw = true
            } else if currentRect != targetRect {
                currentRect = targetRect
                needsRedraw = true
            }
        }

        if trailAlpha > 0.01 {
            trailAlpha *= exp(-20.0 * dt)
            let catchup = 1.0 - exp(-26.0 * dt)
            previousRect.origin.x += (currentRect.origin.x - previousRect.origin.x) * catchup
            previousRect.origin.y += (currentRect.origin.y - previousRect.origin.y) * catchup
            if trailAlpha <= 0.01 { trailAlpha = 0 }
            needsRedraw = true
        }

        if !ripples.isEmpty {
            for i in ripples.indices { ripples[i].life += dt }
            ripples.removeAll { $0.life >= $0.maxLife }
            needsRedraw = true
        }
        if !particles.isEmpty {
            let drag = exp(-5.6 * dt)
            for i in particles.indices {
                particles[i].life += dt
                particles[i].x += particles[i].vx * dt
                particles[i].y += particles[i].vy * dt
                particles[i].vx *= drag
                particles[i].vy *= drag
            }
            particles.removeAll { $0.life >= $0.maxLife }
            needsRedraw = true
        }

        if blinkMode != .solid && isFocused {
            blinkPhase += dt * 4.4
            needsRedraw = true
        }

        if needsRedraw {
            invalidateActiveDirtyRect()
        } else if blinkMode == .solid || !isFocused {
            stopDisplayLink()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard hasInitializedRect, let ctx = NSGraphicsContext.current?.cgContext else { return }

        if effectsMasterEnabled && keystrokeGlowEnabled {
            for r in ripples {
                let p = min(1, r.life / r.maxLife)
                let radius = r.maxRadius * (0.28 + 0.72 * p)
                let alpha = (1.0 - p) * (1.0 - p) * 0.32
                ctx.saveGState()
                let circle = CGRect(x: r.center.x - radius, y: r.center.y - radius, width: radius * 2, height: radius * 2)
                ctx.setFillColor(accentColor.withAlphaComponent(alpha).cgColor)
                ctx.fillEllipse(in: circle)
                ctx.restoreGState()
            }

            for pt in particles {
                let p = min(1, pt.life / pt.maxLife)
                let alpha = (1.0 - p) * 0.85
                let sz = pt.size * (1.0 - p * 0.45)
                ctx.saveGState()
                ctx.setFillColor(accentColor.withAlphaComponent(alpha).cgColor)
                ctx.fillEllipse(in: CGRect(x: pt.x - sz / 2, y: pt.y - sz / 2, width: sz, height: sz))
                ctx.restoreGState()
            }
        }

        if effectsMasterEnabled && smoothCursorEnabled && cursorTrailEnabled && trailAlpha > 0.02 {
            let trail = CGMutablePath()
            let cur = shapedRect(from: currentRect)
            let prev = shapedRect(from: previousRect)
            trail.move(to: CGPoint(x: prev.midX, y: prev.minY))
            trail.addLine(to: CGPoint(x: cur.midX, y: cur.minY))
            trail.addLine(to: CGPoint(x: cur.midX, y: cur.maxY))
            trail.addLine(to: CGPoint(x: prev.midX, y: prev.maxY))
            trail.closeSubpath()
            ctx.saveGState()
            ctx.addPath(trail)
            ctx.setFillColor(accentColor.withAlphaComponent(trailAlpha * 0.42).cgColor)
            ctx.fillPath()
            ctx.restoreGState()
        }

        let opacity: CGFloat
        if !isFocused {
            opacity = 0.62
        } else {
            switch blinkMode {
            case .solid: opacity = 1.0
            case .smoothPulse: opacity = 0.38 + 0.62 * (0.5 + 0.5 * cos(blinkPhase))
            case .classicBlink: opacity = sin(blinkPhase * 1.15 + .pi / 2) >= 0 ? 1.0 : 0.0
            }
        }
        guard opacity > 0.01 else { return }

        let drawRect = shapedRect(from: currentRect)
        ctx.saveGState()
        if effectsMasterEnabled {
            ctx.setShadow(offset: .zero, blur: 6, color: accentColor.withAlphaComponent(0.55 * opacity).cgColor)
        }
        switch cursorStyle {
        case .bar, .thickBar, .underline:
            let path = CGPath(roundedRect: drawRect, cornerWidth: min(drawRect.width, drawRect.height) / 2, cornerHeight: min(drawRect.width, drawRect.height) / 2, transform: nil)
            ctx.addPath(path)
            ctx.setFillColor(accentColor.withAlphaComponent(opacity).cgColor)
            ctx.fillPath()
        case .block:
            let path = CGPath(roundedRect: drawRect, cornerWidth: 3.0, cornerHeight: 3.0, transform: nil)
            ctx.addPath(path)
            ctx.setFillColor(accentColor.withAlphaComponent(0.32 * opacity).cgColor)
            ctx.fillPath()
            ctx.addPath(path)
            ctx.setLineWidth(1.5)
            ctx.setStrokeColor(accentColor.withAlphaComponent(0.95 * opacity).cgColor)
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    private func shapedRect(from cell: CGRect) -> CGRect {
        switch cursorStyle {
        case .bar:
            return CGRect(x: cell.minX, y: cell.minY + 1, width: 2.2, height: max(10, cell.height - 2))
        case .thickBar:
            return CGRect(x: cell.minX, y: cell.minY + 1, width: 4.0, height: max(10, cell.height - 2))
        case .block:
            return CGRect(x: cell.minX, y: cell.minY + 1, width: max(8.5, cell.width), height: max(10, cell.height - 2))
        case .underline:
            return CGRect(x: cell.minX, y: cell.maxY - 3.2, width: max(9.5, cell.width), height: 3.0)
        }
    }
}

// MARK: - Custom NSTextView (Theme + Smooth Cursor + Typing FX + VS Code Squiggly Underlines)

final class MipsNSTextView: NSTextView {
    var tabSpaces: Int = 4
    var autoIndentEnabled: Bool = true
    var highlightCurrentLine: Bool = true
    var activeLineGlowEnabled: Bool = true
    var activeTheme: MarsTheme = MarsTheme.all[0]
    var activeSettings: MarsSettingsModel = MarsSettingsModel()
    var liveDiagnostics: [MipsLiveDiagnostic] = []

    private let cursorOverlay = CursorEffectsOverlayView()
    private var cachedLineOffsets: [Int] = []
    private var lineOffsetsCacheValid: Bool = false

    func invalidateLineOffsetsCache() {
        lineOffsetsCacheValid = false
    }

    private func getLineOffsets(for ns: NSString) -> [Int] {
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

    override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
        setupOverlay()
    }

    override convenience init(frame frameRect: NSRect) {
        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        storage.addLayoutManager(layoutManager)
        let container = NSTextContainer(size: NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = false
        layoutManager.addTextContainer(container)
        self.init(frame: frameRect, textContainer: container)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupOverlay()
    }

    private func setupOverlay() {
        cursorOverlay.autoresizingMask = [.width, .height]
        cursorOverlay.frame = bounds
        addSubview(cursorOverlay)
    }

    override func layout() {
        super.layout()
        cursorOverlay.frame = bounds
    }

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
            .backgroundColor: theme.accentNSColor.withAlphaComponent(0.28),
            .foregroundColor: theme.textNSColor
        ]

        cursorOverlay.cursorStyle = settings.cursorStyle
        cursorOverlay.blinkMode = settings.cursorBlinkMode
        cursorOverlay.effectsMasterEnabled = settings.typingEffectsEnabled
        cursorOverlay.smoothCursorEnabled = settings.smoothCursorEnabled
        cursorOverlay.cursorTrailEnabled = settings.cursorTrailEnabled
        cursorOverlay.keystrokeGlowEnabled = settings.keystrokeGlowEnabled
        cursorOverlay.accentColor = theme.caretNSColor
        refreshCursorTarget(immediate: true)
        cursorOverlay.needsDisplay = true
        needsDisplay = true
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        cursorOverlay.isFocused = true
        refreshCursorTarget(immediate: true)
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        cursorOverlay.isFocused = false
        cursorOverlay.needsDisplay = true
        return ok
    }

    override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {
        if activeSettings.typingEffectsEnabled || activeSettings.cursorStyle != .bar {
            return
        }
        super.drawInsertionPoint(in: rect, color: activeTheme.caretNSColor, turnedOn: flag)
    }

    func computeCaretCellRect() -> CGRect {
        guard let lm = layoutManager, let tc = textContainer else { return .zero }
        let ns = string as NSString
        let loc = min(selectedRange().location, ns.length)
        let scaledSize = CGFloat(activeSettings.editorFontSize * activeSettings.uiScale)
        let font = MarsFonts.nsMonoFont(family: activeSettings.editorFontFamily, size: scaledSize)
        let charWidth = max(7.5, font.advancement(forGlyph: font.glyph(withName: "M")).width)

        if ns.length == 0 {
            return CGRect(x: textContainerInset.width + tc.lineFragmentPadding, y: textContainerInset.height, width: charWidth, height: font.ascender - font.descender + 4)
        } else if loc >= ns.length {
            let extra = lm.extraLineFragmentRect
            if extra.height > 0 {
                return CGRect(x: extra.minX + textContainerInset.width + tc.lineFragmentPadding, y: extra.minY + textContainerInset.height, width: charWidth, height: extra.height)
            } else {
                let gIdx = lm.glyphIndexForCharacter(at: max(0, ns.length - 1))
                let lineRect = lm.lineFragmentRect(forGlyphAt: gIdx, effectiveRange: nil)
                let glyphLoc = lm.location(forGlyphAt: gIdx)
                return CGRect(
                    x: lineRect.minX + glyphLoc.x + charWidth + textContainerInset.width,
                    y: lineRect.minY + textContainerInset.height,
                    width: charWidth,
                    height: lineRect.height
                )
            }
        } else {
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

    func refreshCursorTarget(immediate: Bool) {
        let cell = computeCaretCellRect()
        if selectedRange().length == 0 {
            cursorOverlay.isHidden = false
            cursorOverlay.updateTargetRect(cell, immediate: immediate)
        } else {
            cursorOverlay.isHidden = true
        }
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        super.insertText(string, replacementRange: replacementRange)
        let cell = computeCaretCellRect()
        cursorOverlay.updateTargetRect(cell, immediate: false)
        cursorOverlay.spawnKeystrokeFX(at: cell)
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard let lm = layoutManager, let tc = textContainer else { return }
        let ns = string as NSString

        // 1. Current Line Highlight & Left Accent Glow Bar
        if highlightCurrentLine {
            let caret = min(selectedRange().location, ns.length)
            let lineRange = ns.lineRange(for: NSRange(location: caret, length: 0))
            let glyphRange = lm.glyphRange(forCharacterRange: lineRange, actualCharacterRange: nil)
            var lineRect = lm.boundingRect(forGlyphRange: glyphRange, in: tc)
            if lineRect.height == 0 {
                lineRect = lm.extraLineFragmentRect
            }
            if lineRect.height > 0 {
                let highlightRect = NSRect(
                    x: 0,
                    y: lineRect.origin.y + textContainerInset.height,
                    width: bounds.width,
                    height: lineRect.height
                )
                let alpha: CGFloat = activeLineGlowEnabled ? 0.12 : 0.06
                activeTheme.accentNSColor.withAlphaComponent(alpha).setFill()
                highlightRect.fill()

                if activeLineGlowEnabled {
                    activeTheme.accentNSColor.withAlphaComponent(0.80).setFill()
                    NSRect(x: 0, y: highlightRect.minY + 1, width: 2.5, height: max(2, highlightRect.height - 2)).fill()
                }
            }
        }

        // 2. VS Code-Style Wavy Squiggly Underlines (Cached Line Offsets + Viewport Culling!)
        guard !liveDiagnostics.isEmpty, let ctx = NSGraphicsContext.current?.cgContext else { return }
        let lineOffsets = getLineOffsets(for: ns)
        let dirtyMinY = rect.minY - 8
        let dirtyMaxY = rect.maxY + 8

        for diag in liveDiagnostics {
            let lIdx = diag.line - 1
            guard lIdx >= 0 && lIdx < lineOffsets.count - 1 else { continue }
            let lineStart = lineOffsets[lIdx]
            let lineEnd = lineOffsets[lIdx + 1]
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

    override func insertTab(_ sender: Any?) {
        let spaces = String(repeating: " ", count: max(1, tabSpaces))
        insertText(spaces, replacementRange: selectedRange())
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
        let trimmedBeforeComment = line.split(separator: "#", maxSplits: 1).first.map(String.init) ?? line
        if trimmedBeforeComment.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix(":") && indent.isEmpty {
            indent = String(repeating: " ", count: max(1, tabSpaces))
        }
        insertText("\n" + indent, replacementRange: selectedRange())
    }
}

// MARK: - Pixel-Aligned Dark Theme Line Number Gutter (Supports Trailing Blank Line!)

final class LineNumberRulerView: NSRulerView {
    weak var textView: NSTextView?
    var errorLines: Set<Int> = []
    var warningLines: Set<Int> = []
    var hintLines: Set<Int> = []
    var activeTheme: MarsTheme = MarsTheme.all[0]
    var fontFamily: String = MarsFonts.systemMonoSentinel
    var scaledFontSize: CGFloat = 13.5

    init(textView: NSTextView) {
        self.textView = textView
        super.init(scrollView: textView.enclosingScrollView, orientation: .verticalRuler)
        self.clientView = textView
        self.ruleThickness = 48
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func applyAppearance(theme: MarsTheme, settings: MarsSettingsModel) {
        activeTheme = theme
        fontFamily = settings.editorFontFamily
        scaledFontSize = CGFloat(settings.editorFontSize * settings.uiScale)
        let desiredWidth = max(44, CGFloat(48.0 * settings.uiScale))
        if abs(ruleThickness - desiredWidth) > 0.5 {
            ruleThickness = desiredWidth
        }
        needsDisplay = true
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let textView, let lm = textView.layoutManager, let tc = textView.textContainer else { return }

        activeTheme.gutterNSColor.setFill()
        bounds.fill()

        NSColor.white.withAlphaComponent(0.08).setFill()
        NSRect(x: bounds.maxX - 1, y: rect.minY, width: 1, height: rect.height).fill()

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

        let caretLoc = min(textView.selectedRange().location, ns.length)
        let caretLine = ns.substring(to: caretLoc).components(separatedBy: "\n").count

        var lineNumber = 1
        var idx = 0
        let firstChar = visibleGlyphRange.length > 0 ? lm.characterIndexForGlyph(at: visibleGlyphRange.location) : 0
        while idx < firstChar && idx < ns.length {
            idx = NSMaxRange(ns.lineRange(for: NSRange(location: idx, length: 0)))
            lineNumber += 1
        }

        let gutterFontSize = max(9.5, scaledFontSize * 0.84)
        let numFont = MarsFonts.nsMonoFont(family: fontFamily, size: gutterFontSize, weight: .regular)
        let activeFont = MarsFonts.nsMonoFont(family: fontFamily, size: gutterFontSize, weight: .semibold)

        func drawNumber(_ num: Int, in lineRect: NSRect) {
            let lineTopInTextView = NSPoint(x: 0, y: lineRect.origin.y + tcOrigin.y)
            let y = self.convert(lineTopInTextView, from: textView).y
            let isCurrent = (num == caretLine)
            let isError = errorLines.contains(num)
            let isWarn = warningLines.contains(num)
            let isHint = hintLines.contains(num)

            if isError {
                NSColor.systemRed.withAlphaComponent(0.24).setFill()
                NSRect(x: 2, y: y + 1, width: bounds.width - 5, height: lineRect.height - 2).fill()
            } else if isWarn {
                NSColor.systemOrange.withAlphaComponent(0.20).setFill()
                NSRect(x: 2, y: y + 1, width: bounds.width - 5, height: lineRect.height - 2).fill()
            } else if isCurrent {
                activeTheme.accentNSColor.withAlphaComponent(0.10).setFill()
                NSRect(x: 0, y: y, width: bounds.width - 1, height: lineRect.height).fill()
            }

            if isError || isWarn || isHint {
                let dotColor: NSColor = isError ? .systemRed : (isWarn ? .systemOrange : .systemTeal)
                dotColor.setFill()
                NSBezierPath(ovalIn: NSRect(x: 5, y: y + (lineRect.height - 5) / 2.0, width: 5, height: 5)).fill()
            }

            let label = "\(num)" as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: isCurrent ? activeFont : numFont,
                .foregroundColor: isError ? NSColor.systemRed : (isCurrent ? activeTheme.accentNSColor : NSColor.secondaryLabelColor)
            ]
            let size = label.size(withAttributes: attrs)
            let drawPt = NSPoint(
                x: bounds.width - size.width - 9,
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

        // Draw line number for trailing empty line (when file ends with '\n' or is empty)
        let extra = lm.extraLineFragmentRect
        if extra.height > 0 {
            drawNumber(lineNumber, in: extra)
        }
    }
}
