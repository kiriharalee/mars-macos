import SwiftUI
import AppKit
import Darwin
@_exported import MarsCore

// MARK: - Main Workspace Window Tracking & Safe Close Guard

@MainActor
final class MarsWindowRegistry {
    static let shared = MarsWindowRegistry()

    private let mainWindows = NSHashTable<NSWindow>.weakObjects()
    private let closeGuards = NSMapTable<NSWindow, MainWindowCloseGuard>.weakToStrongObjects()
    var reopenMainWindowAction: (() -> Void)?
    var openHelpWindowAction: (() -> Void)?

    func attach(to window: NSWindow) {
        if !mainWindows.contains(window) {
            mainWindows.add(window)
        }
        guard closeGuards.object(forKey: window) == nil else { return }
        let guardDelegate = MainWindowCloseGuard(originalDelegate: window.delegate)
        closeGuards.setObject(guardDelegate, forKey: window)
        window.delegate = guardDelegate
    }

    func isMainWorkspaceWindow(_ window: NSWindow) -> Bool {
        mainWindows.contains(window)
    }

    func visibleMainWorkspaceWindows() -> [NSWindow] {
        mainWindows.allObjects.filter { $0.isVisible }
    }

    func allMainWorkspaceWindows() -> [NSWindow] {
        mainWindows.allObjects
    }
}

final class MainWindowCloseGuard: NSObject, NSWindowDelegate {
    weak var originalDelegate: NSWindowDelegate?

    init(originalDelegate: NSWindowDelegate?) {
        self.originalDelegate = originalDelegate
        super.init()
    }

    override func responds(to aSelector: Selector!) -> Bool {
        if super.responds(to: aSelector) { return true }
        return originalDelegate?.responds(to: aSelector) ?? false
    }

    override func forwardingTarget(for aSelector: Selector!) -> Any? {
        if let orig = originalDelegate, orig.responds(to: aSelector) {
            return orig
        }
        return super.forwardingTarget(for: aSelector)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        let shouldAllow = MainActor.assumeIsolated { () -> Bool in
            let otherVisibleMain = MarsWindowRegistry.shared
                .visibleMainWorkspaceWindows()
                .filter { $0 !== sender }
            if otherVisibleMain.isEmpty && MarsWorkspace.shared.documents.contains(where: \.isDirty) {
                return MarsWorkspace.shared.confirmCloseAllForQuit()
            }
            return true
        }
        guard shouldAllow else { return false }
        return originalDelegate?.windowShouldClose?(sender) ?? true
    }
}

private final class MainWindowAnchorNSView: NSView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let win = window {
            MainActor.assumeIsolated {
                MarsWindowRegistry.shared.attach(to: win)
            }
        }
    }
}

private struct MainWindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        MainWindowAnchorNSView(frame: .zero)
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if let win = nsView.window {
            MarsWindowRegistry.shared.attach(to: win)
        }
    }
}

// MARK: - App Delegate

final class MarsAppDelegate: NSObject, NSApplicationDelegate {
    private var functionKeyMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        signal(SIGPIPE, SIG_IGN)
        NSApp.setActivationPolicy(.regular)
        NSApp.appearance = NSAppearance(named: .darkAqua)
        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let img = NSImage(contentsOf: iconURL) {
            NSApp.applicationIconImage = img
        }
        installClassicFunctionKeyMonitor()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        MainActor.assumeIsolated {
            MarsWorkspace.shared.checkExternalFileChanges()
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        Task { @MainActor in
            MarsWorkspace.shared.handleDroppedURLs(urls)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        MainActor.assumeIsolated {
            if let existing = MarsWindowRegistry.shared.allMainWorkspaceWindows().first {
                existing.makeKeyAndOrderFront(nil)
            } else if !flag {
                MarsWindowRegistry.shared.reopenMainWindowAction?()
            } else {
                NSApp.windows.first(where: { $0.canBecomeMain })?.makeKeyAndOrderFront(nil)
            }
            NSApp.activate(ignoringOtherApps: true)
        }
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let canQuit = MainActor.assumeIsolated {
            MarsWorkspace.shared.confirmCloseAllForQuit()
        }
        return canQuit ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let monitor = functionKeyMonitor {
            NSEvent.removeMonitor(monitor)
            functionKeyMonitor = nil
        }
        MainActor.assumeIsolated {
            MarsWorkspace.shared.terminateBackendSynchronouslyForAppExit()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    private func installClassicFunctionKeyMonitor() {
        guard functionKeyMonitor == nil else { return }
        functionKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard mods.isEmpty else { return event }
            guard let scalar = event.charactersIgnoringModifiers?.unicodeScalars.first?.value else {
                return event
            }

            let handled = MainActor.assumeIsolated { () -> Bool in
                let ws = MarsWorkspace.shared
                if Int(scalar) == NSF11FunctionKey {
                    let isFilePanelModal = (NSApp.modalWindow is NSOpenPanel) || (NSApp.modalWindow is NSSavePanel)
                    guard !isFilePanelModal, ws.hasPendingStop else { return false }
                    Task { await ws.stopExecution() }
                    return true
                }
                guard NSApp.modalWindow == nil else { return false }
                switch Int(scalar) {
                case NSF1FunctionKey:
                    MarsWindowRegistry.shared.openHelpWindowAction?()
                    return true
                case NSF3FunctionKey:
                    return ws.perform(.assemble)
                case NSF5FunctionKey:
                    return ws.perform(.run)
                case NSF7FunctionKey:
                    return ws.perform(.step)
                case NSF8FunctionKey:
                    return ws.perform(.backstep)
                case NSF9FunctionKey:
                    guard ws.executionState.running else { return false }
                    Task { await ws.pauseExecution() }
                    return true
                case NSF12FunctionKey:
                    return ws.perform(.reset)
                default:
                    return false
                }
            }
            return handled ? nil : event
        }
    }
}

// MARK: - Main App Scene

@main
struct MarsMacApp: App {
    @NSApplicationDelegateAdaptor(MarsAppDelegate.self) var appDelegate
    @ViewState private var workspace = MarsWorkspace.shared
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    init() {
        signal(SIGPIPE, SIG_IGN)
    }

    private static let speedPresets: [(label: String, index: Int)] = [
        ("Slow (1 inst/s)", 6),
        ("Moderate (5 inst/s)", 10),
        ("Normal (15 inst/s)", 20),
        ("Fast (30 inst/s)", 35),
        ("Max Speed", MarsRunSpeed.maxIndex)
    ]

    var body: some Scene {
        WindowGroup("MARS", id: "mars-main") {
            MainWorkspaceView(workspace: workspace)
                .frame(minWidth: 1000, minHeight: 640)
                .background(MainWindowConfigurator())
                .onAppear {
                    MarsWindowRegistry.shared.reopenMainWindowAction = {
                        openWindow(id: "mars-main")
                    }
                    MarsWindowRegistry.shared.openHelpWindowAction = {
                        openWindow(id: "mars-help")
                    }
                }
                #if DEBUG || MARS_QA_BUILD
                .task {
                    await maybeRunAutomatedQATour()
                }
                #endif
        }
        .defaultSize(width: 1380, height: 870)
        .commands {
            // MARK: App Menu
            CommandGroup(replacing: .appInfo) {
                Button("About MARS") {
                    workspace.showAboutSheet = true
                }
            }

            // MARK: File Menu
            CommandGroup(replacing: .newItem) {
                Button("New File") { workspace.newDocument() }
                    .keyboardShortcut("n", modifiers: .command)

                Button("New from Template…") { workspace.showTemplateSheet = true }
                    .keyboardShortcut("n", modifiers: [.command, .shift])

                Divider()

                Button("Open…") { workspace.openFilePanel() }
                    .keyboardShortcut("o", modifiers: .command)

                Button("Open Project Folder…") { workspace.openFolderPanel() }
                    .keyboardShortcut("o", modifiers: [.command, .shift])

                Menu("Open Recent") {
                    if workspace.recentFileURLs.isEmpty {
                        Text("No Recent Files")
                    } else {
                        ForEach(workspace.recentFileURLs, id: \.self) { url in
                            Button(recentFileDisplayLabel(url)) {
                                workspace.openFile(url: url)
                            }
                        }
                        Divider()
                        Button("Clear Menu") {
                            workspace.clearRecentFiles()
                        }
                    }
                }
            }

            CommandGroup(replacing: .saveItem) {
                Button("Close Active Tab") {
                    if let keyWin = NSApp.keyWindow, !MarsWindowRegistry.shared.isMainWorkspaceWindow(keyWin) {
                        keyWin.performClose(nil)
                    } else if !workspace.executionState.running, workspace.activeDocument != nil {
                        workspace.closeDocument()
                    } else if workspace.activeDocument == nil {
                        NSApp.keyWindow?.performClose(nil)
                    }
                }
                .keyboardShortcut("w", modifiers: .command)

                Button("Close All Tabs") {
                    workspace.closeAllDocuments()
                }
                .keyboardShortcut("w", modifiers: [.command, .option])
                .disabled(workspace.documents.isEmpty || workspace.executionState.running)

                Divider()

                Button("Save") { workspace.saveDocument() }
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled((workspace.activeDocument.map { !$0.isDirty && $0.fileURL != nil } ?? true) || workspace.executionState.running)

                Button("Save As…") { workspace.saveDocumentAs() }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
                    .disabled(workspace.activeDocument == nil || workspace.executionState.running)

                Button("Save All") { workspace.saveAllDocuments() }
                    .keyboardShortcut("s", modifiers: [.command, .option])
                    .disabled(!workspace.documents.contains(where: \.isDirty) || workspace.executionState.running)

                Button("Revert to Saved") { workspace.revertActiveDocumentToSaved() }
                    .disabled(workspace.activeDocument?.fileURL == nil || workspace.executionState.running)

                Toggle("Auto-Save", isOn: editorPrefBinding(\.autoSaveEnabled))

                Divider()

                Button("Dump Memory…") {
                    Task { await workspace.prepareDumpMemory() }
                }
                .keyboardShortcut("d", modifiers: .command)
                .disabled(!workspace.executionState.assembled || workspace.executionState.running)

                Divider()

                Button("Print…") { workspace.printActiveDocument() }
                    .keyboardShortcut("p", modifiers: .command)
                    .disabled(workspace.activeDocument == nil)
            }

            // MARK: Edit Menu additions (Standard Undo/Redo/Cut/Copy/Paste stay native!)
            CommandGroup(after: .textEditing) {
                Divider()

                Button("Toggle Comment") {
                    NotificationCenter.default.post(name: .marsToggleComment, object: nil)
                }
                .keyboardShortcut("/", modifiers: .command)
                .disabled(workspace.activeDocument == nil || workspace.mode != .edit || workspace.executionState.running)

                Button("Indent Lines") {
                    NotificationCenter.default.post(name: .marsIndentSelection, object: nil)
                }
                .keyboardShortcut("]", modifiers: .command)
                .disabled(workspace.activeDocument == nil || workspace.mode != .edit || workspace.executionState.running)

                Button("Outdent Lines") {
                    NotificationCenter.default.post(name: .marsOutdentSelection, object: nil)
                }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(workspace.activeDocument == nil || workspace.mode != .edit || workspace.executionState.running)

                Button("Format Code") {
                    workspace.requestFormatActiveDocument()
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])
                .disabled(workspace.activeDocument == nil || workspace.mode != .edit || workspace.executionState.running)

                Divider()

                Button("Find & Replace…") {
                    if let keyWin = NSApp.keyWindow,
                       !MarsWindowRegistry.shared.isMainWorkspaceWindow(keyWin) {
                        workspace.helpFindFocusToken &+= 1
                        return
                    }
                    guard workspace.activeDocument != nil, !workspace.executionState.running else { return }
                    workspace.mode = .edit
                    workspace.showFindBar = true
                    workspace.findFocusToken &+= 1
                }
                .keyboardShortcut("f", modifiers: .command)

                Button("Find Next") {
                    workspace.mode = .edit
                    workspace.findDirectionForward = true
                    workspace.findTriggerToken &+= 1
                }
                .keyboardShortcut("g", modifiers: .command)
                .disabled(workspace.findQuery.isEmpty)

                Button("Find Previous") {
                    workspace.mode = .edit
                    workspace.findDirectionForward = false
                    workspace.findTriggerToken &+= 1
                }
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .disabled(workspace.findQuery.isEmpty)

                Button("Go to Line…") {
                    workspace.mode = .edit
                    workspace.showGoToLineSheet = true
                }
                .keyboardShortcut("l", modifiers: .command)
                .disabled(workspace.activeDocument == nil)
            }

            // MARK: View Menu (Modes, Tabs, Panels, Scale, Themes & Typing FX!)
            CommandGroup(after: .sidebar) {
                Divider()
                Button("Edit View") { workspace.mode = .edit }
                    .keyboardShortcut("1", modifiers: .command)
                Button("Execute View") { workspace.mode = .execute }
                    .keyboardShortcut("2", modifiers: .command)

                Divider()
                Button("Next Tab") { workspace.selectNextTab() }
                    .keyboardShortcut("]", modifiers: [.command, .shift])
                    .disabled(workspace.documents.count <= 1)
                Button("Previous Tab") { workspace.selectPreviousTab() }
                    .keyboardShortcut("[", modifiers: [.command, .shift])
                    .disabled(workspace.documents.count <= 1)

                Divider()
                Button(workspace.showInspector ? "Hide Registers Inspector" : "Show Registers Inspector") {
                    workspace.showInspector.toggle()
                }
                .keyboardShortcut("i", modifiers: [.command, .option])

                Button(workspace.showConsole ? "Hide Console Drawer" : "Show Console Drawer") {
                    workspace.showConsole.toggle()
                }
                .keyboardShortcut("y", modifiers: [.command, .shift])

                Divider()
                Button("Zoom In (Scale Up)") { workspace.zoomIn() }
                    .keyboardShortcut("=", modifiers: .command)
                Button("Zoom Out (Scale Down)") { workspace.zoomOut() }
                    .keyboardShortcut("-", modifiers: .command)
                Button("Reset UI Scale (100%)") { workspace.resetZoom() }
                    .keyboardShortcut("0", modifiers: .command)

                Divider()
                Menu("Dark Theme") {
                    ForEach(workspace.allThemes) { t in
                        Button {
                            workspace.selectTheme(id: t.id)
                        } label: {
                            Text(workspace.settings.themeId == t.id ? "✓ \(t.name)" : t.name)
                        }
                    }
                }

                Button("Theme Studio…") {
                    workspace.requestedSettingsTab = "themes"
                    openSettings()
                }

                Menu("Liquid Glass Style") {
                    ForEach(MarsGlassStyle.allCases) { gs in
                        Button {
                            workspace.settings.glassStyle = gs
                            workspace.saveEditorPreferences(rerunLiveAnalysis: false)
                        } label: {
                            Text(workspace.settings.glassStyle == gs ? "✓ \(gs.displayName)" : gs.displayName)
                        }
                    }
                }

                Menu("Cursor Style") {
                    ForEach(MarsCursorStyle.allCases) { style in
                        Button {
                            workspace.settings.cursorStyle = style
                            workspace.saveEditorPreferences(rerunLiveAnalysis: false)
                        } label: {
                            Text(workspace.settings.cursorStyle == style ? "✓ \(style.displayName)" : style.displayName)
                        }
                    }
                }

                Menu("Cursor Trail Style") {
                    ForEach(MarsCursorTrailStyle.allCases) { trail in
                        Button {
                            workspace.settings.cursorTrailStyle = trail
                            workspace.saveEditorPreferences(rerunLiveAnalysis: false)
                        } label: {
                            Text(workspace.settings.cursorTrailStyle == trail ? "✓ \(trail.displayName)" : trail.displayName)
                        }
                    }
                }

                Menu("Keystroke Particle FX") {
                    ForEach(MarsKeystrokeFXStyle.allCases) { fx in
                        Button {
                            workspace.settings.keystrokeFXStyle = fx
                            workspace.saveEditorPreferences(rerunLiveAnalysis: false)
                        } label: {
                            Text(workspace.settings.keystrokeFXStyle == fx ? "✓ \(fx.displayName)" : fx.displayName)
                        }
                    }
                }

                Menu("Caret Glow Intensity") {
                    ForEach(MarsCursorGlowIntensity.allCases) { glow in
                        Button {
                            workspace.settings.cursorGlowIntensity = glow
                            workspace.saveEditorPreferences(rerunLiveAnalysis: false)
                        } label: {
                            Text(workspace.settings.cursorGlowIntensity == glow ? "✓ \(glow.displayName)" : glow.displayName)
                        }
                    }
                }

                Toggle("Visual Typing & Cursor Effects", isOn: editorPrefBinding(\.typingEffectsEnabled))
                Toggle("Syntax-Reactive Caret Tint", isOn: editorPrefBinding(\.syntaxAdaptiveCaretEnabled))
                    .disabled(!workspace.settings.typingEffectsEnabled)

                Menu("Suggestions Mode") {
                    ForEach(MipsSuggestionMode.allCases) { m in
                        Button {
                            workspace.settings.suggestionMode = m
                            workspace.saveEditorPreferences(rerunLiveAnalysis: true)
                        } label: {
                            Text(workspace.settings.suggestionMode == m ? "✓ \(m.displayName)" : m.displayName)
                        }
                    }
                }
            }

            // MARK: Run Menu (Deduplicated — Classic F3/F5/F7/F8/F9/F11/F12 handled via local key monitor!)
            CommandMenu("Run") {
                Button("Assemble") {
                    workspace.perform(.assemble)
                }
                .keyboardShortcut("b", modifiers: .command)
                .disabled(!workspace.canPerform(.assemble))

                Divider()

                Button("Go") {
                    workspace.perform(.run)
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(!workspace.canPerform(.run))

                Button("Step") {
                    workspace.perform(.step)
                }
                .keyboardShortcut("'", modifiers: .command)
                .disabled(!workspace.canPerform(.step))

                Button("Backstep") {
                    workspace.perform(.backstep)
                }
                .keyboardShortcut("'", modifiers: [.command, .shift])
                .disabled(!workspace.canPerform(.backstep))

                Button("Pause") {
                    Task { await workspace.pauseExecution() }
                }
                .keyboardShortcut("p", modifiers: [.command, .option])
                .disabled(!workspace.executionState.running)

                Button("Stop") {
                    Task { await workspace.stopExecution() }
                }
                .keyboardShortcut(".", modifiers: .command)
                .disabled(!workspace.hasPendingStop)

                Button("Reset") {
                    workspace.perform(.reset)
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(!workspace.canPerform(.reset))

                Divider()

                Menu("Simulation Speed") {
                    ForEach(Self.speedPresets, id: \.index) { preset in
                        Button {
                            workspace.updateRunSpeed(preset.index)
                        } label: {
                            Text(workspace.runSpeedIndex == preset.index ? "✓ \(preset.label)" : preset.label)
                        }
                    }
                }

                Divider()

                Button("Clear All Breakpoints") {
                    workspace.clearAllBreakpoints()
                }
                .keyboardShortcut("k", modifiers: [.command, .option])
                .disabled((workspace.breakpoints.isEmpty && workspace.sourceBreakpoints.isEmpty) || workspace.executionState.running)

                Button("Toggle All Breakpoints") {
                    workspace.toggleAllBreakpointsEnabled()
                }
                .keyboardShortcut("b", modifiers: [.command, .option])
                .disabled((workspace.breakpoints.isEmpty && workspace.sourceBreakpoints.isEmpty) || workspace.executionState.running)
            }

            // MARK: MARS Settings Quick-Toggles Menu
            CommandMenu("MARS") {
                Toggle("Show Labels Window (Symbol Table)", isOn: settingsBinding(\.labelWindowVisibility))
                Toggle("Popup Dialog for Input Syscalls (5, 6, 7, 8, 12)", isOn: settingsBinding(\.popupSyscallInput))
                Toggle("Values Displayed in Hexadecimal", isOn: settingsBinding(\.displayValuesInHex))
                Toggle("Addresses Displayed in Hexadecimal", isOn: settingsBinding(\.displayAddressesInHex))
                Divider()
                Toggle("Permit Extended (Pseudo) Instructions", isOn: settingsBinding(\.extendedAssembler))
                Toggle("Assemble File Upon Opening", isOn: settingsBinding(\.assembleOnOpen))
                Toggle("Assemble All Files in Directory", isOn: settingsBinding(\.assembleAll))
                Toggle("Assembler Warnings Are Errors", isOn: settingsBinding(\.warningsAreErrors))
                Toggle("Initialize PC to Global 'main'", isOn: settingsBinding(\.startAtMain))
                Divider()
                Toggle("Program Arguments Provided to MIPS Program", isOn: settingsBinding(\.programArguments))
                Toggle("Delayed Branching", isOn: settingsBinding(\.delayedBranching))
                    .disabled(workspace.executionState.running)
                Toggle("Self-Modifying Code", isOn: settingsBinding(\.selfModifyingCode))
            }

            // MARK: Tools Menu
            CommandMenu("Tools") {
                ForEach(NativeToolKind.allCases) { tool in
                    Button(tool.rawValue) {
                        workspace.activeNativeTool = tool
                        openWindow(id: "mars-tools")
                    }
                }
                Divider()
                Menu("Classic MARS Tools") {
                    ForEach(workspace.classicTools) { tool in
                        Button(tool.name) {
                            workspace.launchClassicTool(tool.className)
                        }
                    }
                }
            }

            // MARK: Help Menu
            CommandGroup(replacing: .help) {
                Button("Welcome & Quick Tour") {
                    workspace.startOnboardingTour()
                }
                .keyboardShortcut("?", modifiers: [.command, .option])

                Toggle("Show Beginner MIPS Tips", isOn: Binding(
                    get: { workspace.beginnerTipsEnabled },
                    set: { workspace.setBeginnerTipsEnabled($0) }
                ))

                Button("Restart Tutorial & Bring Back Tips") {
                    workspace.restartTutorialAndResetTips()
                }

                Divider()

                Button("MARS & MIPS Instruction Reference") {
                    openWindow(id: "mars-help")
                }
                .keyboardShortcut("?", modifiers: .command)
            }
        }

        // Native macOS Settings Window (⌘,)
        Settings {
            MarsSettingsView(workspace: workspace)
        }

        // Dedicated Native Liquid Glass Tools Window
        Window("MARS Hardware & Simulator Tools", id: "mars-tools") {
            ToolsHubView(workspace: workspace)
                .onAppear {
                    workspace.isToolsWindowOpen = true
                    Task { await workspace.refreshActiveToolsIfConnected(onlyIfDirty: false, force: true) }
                }
                .onDisappear {
                    workspace.isToolsWindowOpen = false
                }
        }
        .defaultSize(width: 980, height: 650)

        // Dedicated MIPS & MARS Reference Window
        Window("MARS & MIPS Reference", id: "mars-help") {
            HelpReferenceView(workspace: workspace)
        }
        .defaultSize(width: 960, height: 650)
    }

    private func recentFileDisplayLabel(_ url: URL) -> String {
        let parent = url.deletingLastPathComponent().lastPathComponent
        if parent.isEmpty || parent == "/" {
            return url.lastPathComponent
        }
        return "\(parent)/\(url.lastPathComponent)"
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

    private func editorPrefBinding(_ kp: WritableKeyPath<MarsSettingsModel, Bool>, rerunLiveAnalysis: Bool = false) -> Binding<Bool> {
        Binding(
            get: { workspace.settings[keyPath: kp] },
            set: { val in
                workspace.settings[keyPath: kp] = val
                workspace.saveEditorPreferences(rerunLiveAnalysis: rerunLiveAnalysis)
            }
        )
    }

    #if DEBUG || MARS_QA_BUILD
    // MARK: - Built-in Automated Visual QA Screenshot Tour (--qa-screenshots <dir>)

    @MainActor
    private func maybeRunAutomatedQATour() async {
        let envDir = ProcessInfo.processInfo.environment["MARS_QA_SHOTS"]
        let args = CommandLine.arguments
        let argDir: String? = {
            if let idx = args.firstIndex(of: "--qa-screenshots"), idx + 1 < args.count {
                return args[idx + 1]
            }
            return nil
        }()
        guard let outDir = (envDir?.isEmpty == false ? envDir : argDir) else { return }
        try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

        func snapWindow(_ window: NSWindow?, name: String) async {
            try? await Task.sleep(nanoseconds: 550_000_000)
            guard let win = window else { return }
            let winNum = win.windowNumber
            let reqPath = "\(outDir)/\(name).req"
            let donePath = "\(outDir)/\(name).done"
            try? "\(winNum)".write(toFile: reqPath, atomically: true, encoding: .utf8)
            for _ in 0..<60 {
                if FileManager.default.fileExists(atPath: donePath) { break }
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
        }

        func waitUntilIdle(maxMs: Int = 3000) async {
            let steps = max(1, maxMs / 100)
            for _ in 0..<steps {
                try? await Task.sleep(nanoseconds: 100_000_000)
                if !workspace.executionState.running { break }
            }
            try? await Task.sleep(nanoseconds: 150_000_000)
        }

        func waitForWindow(matching pred: (NSWindow) -> Bool, timeoutMs: Int = 3000) async -> NSWindow? {
            let steps = max(1, timeoutMs / 100)
            for _ in 0..<steps {
                if let w = NSApp.windows.first(where: { $0.isVisible && $0.frame.width > 200 && pred($0) }) {
                    return w
                }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            return NSApp.windows.first(where: { $0.frame.width > 200 && pred($0) })
        }

        // Wait for backend ready & main window visible
        for _ in 0..<50 {
            if workspace.backendReady && NSApp.windows.contains(where: { $0.isVisible && $0.frame.width > 800 }) { break }
            try? await Task.sleep(nanoseconds: 150_000_000)
        }
        let mainWin = await waitForWindow(matching: { $0.frame.width > 800 })
        mainWin?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        if ProcessInfo.processInfo.environment["MARS_QA_PROJECT_ONLY"] == "1" {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let folder = root.appendingPathComponent("Examples")
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                defer { try? FileManager.default.removeItem(at: root) }
                for template in MipsTemplate.all.dropLast() {
                    try template.code.write(to: folder.appendingPathComponent(template.filename), atomically: true, encoding: .utf8)
                }
                workspace.settings.assembleOnOpen = false
                workspace.setWorkspaceFolder(folder)
                let hello = folder.appendingPathComponent("hello.asm")
                let fibonacci = folder.appendingPathComponent("fibonacci.asm")
                workspace.openFile(url: hello)
                workspace.openFile(url: fibonacci)
                let selected = workspace.activeDocumentId
                workspace.selectPreviousTab()
                workspace.settings.assembleOnOpen = true
                workspace.openFile(url: fibonacci, fromProject: true)
                precondition(workspace.documents.count == 2 && workspace.activeDocumentId == selected)
                await snapWindow(mainWin, name: "Project")
                precondition(workspace.mode == .edit && !workspace.executionState.assembled)
                workspace.settings.assembleOnOpen = false
                workspace.closeDocument()
                precondition(workspace.documents.count == 1 && workspace.activeDocument?.displayName == "hello.asm")
                precondition(workspace.workspaceFiles.contains { MarsWorkspace.isSameFile($0, fibonacci) })
                await snapWindow(mainWin, name: "AfterClose")
                for _ in 0..<10 { workspace.newDocument() }
                workspace.openFile(url: fibonacci, fromProject: true)
                await snapWindow(mainWin, name: "Overflow")
            } catch {
                assertionFailure("Project QA failed: \(error)")
            }
            workspace.shutdown()
            NSApp.terminate(nil)
            return
        }

        if ProcessInfo.processInfo.environment["MARS_QA_POPOVERS_ONLY"] == "1" {
            // Capture each toolbar popover window directly!
            workspace.showThemeFXPopover = true
            try? await Task.sleep(nanoseconds: 500_000_000)
            let pop1 = NSApp.windows.first(where: { $0 != mainWin && $0.isVisible && $0.frame.width > 180 })
            await snapWindow(pop1 ?? mainWin, name: "popover_themes_fx")
            workspace.showThemeFXPopover = false
            try? await Task.sleep(nanoseconds: 250_000_000)

            workspace.showScalePopover = true
            try? await Task.sleep(nanoseconds: 500_000_000)
            let pop2 = NSApp.windows.first(where: { $0 != mainWin && $0.isVisible && $0.frame.width > 180 })
            await snapWindow(pop2 ?? mainWin, name: "popover_scale_font")
            workspace.showScalePopover = false
            try? await Task.sleep(nanoseconds: 250_000_000)

            workspace.showSpeedPopover = true
            try? await Task.sleep(nanoseconds: 500_000_000)
            let pop3 = NSApp.windows.first(where: { $0 != mainWin && $0.isVisible && $0.frame.width > 180 })
            await snapWindow(pop3 ?? mainWin, name: "popover_run_speed")
            workspace.showSpeedPopover = false
            try? await Task.sleep(nanoseconds: 250_000_000)

            // Also capture the first-launch Interactive Onboarding Tutorial!
            workspace.startOnboardingTour()
            await snapWindow(mainWin, name: "onboarding_welcome")
            workspace.perform(.assemble)
            workspace.perform(.step)
            await snapWindow(mainWin, name: "onboarding_execute")
            workspace.perform(.run)
            await snapWindow(mainWin, name: "onboarding_output")
            workspace.completeOnboarding()

            for d in workspace.documents { d.isDirty = false }
            workspace.shutdown()
            try? await Task.sleep(nanoseconds: 200_000_000)
            NSApp.terminate(nil)
            return
        }

        // 1. Default Martian Obsidian @ 100% (Hex mode on)
        workspace.settings.displayValuesInHex = true
        workspace.settings.displayAddressesInHex = true
        workspace.selectTheme(id: "martian_obsidian")
        workspace.settings.uiScale = 1.0
        workspace.settings.cursorStyle = .bar
        workspace.settings.suggestionMode = .smart
        workspace.syncBackendSettings()
        await snapWindow(mainWin, name: "01_editor_martian_100")

        // 2. Smart IDE VS Code-style Bug Detection & Quick Fix Banner + Cyberpunk Neon + Block Cursor
        let buggyCode = """
        # Smart IDE Bug Detection Showcase
        .data
        msg: .asciiz "Color #FF5A36 Ready\\n"

        .text
        .globl main
        main:
            addi $t0, $t1, $t2      # Bug: register where immediate expected!
            li   $a0, msg           # Bug: li used with label instead of la!
            lw   $t3, 2($sp)        # Bug: misaligned word offset!
            add  $zero, $t0, $t1    # Warning: writing to $zero!
            beq  $t0, $t1, end_lop  # Bug: undefined label typo!
        end_loop:
            li   $v0, 4
            syscall
        """
        let bugDoc = MarsDocument(title: "smart_lint_demo.asm", content: buggyCode, isDirty: false)
        workspace.documents.append(bugDoc)
        workspace.activeDocumentId = bugDoc.id
        workspace.selectTheme(id: "cyberpunk_neon")
        workspace.settings.cursorStyle = .block
        workspace.showFindBar = true
        workspace.findQuery = "Bug"
        workspace.runLiveAnalysisNow()
        await snapWindow(mainWin, name: "02_smart_ide_cyberpunk_block")
        workspace.showFindBar = false

        // 3. Tokyo Night @ 135% Large UI Scale (Stress test scaling in Edit Mode!)
        workspace.selectTheme(id: "tokyo_night")
        workspace.settings.uiScale = 1.35
        workspace.settings.cursorStyle = .underline
        workspace.settings.suggestionMode = .original
        workspace.runLiveAnalysisNow()
        await snapWindow(mainWin, name: "03_tokyo_night_scale135_original")

        // 4. Emerald Terminal @ 85% Compact Scale
        workspace.selectTheme(id: "emerald_terminal")
        workspace.settings.uiScale = 0.85
        workspace.settings.cursorStyle = .thickBar
        await snapWindow(mainWin, name: "04_emerald_scale85")

        // 4b. Nordic Frost @ 150% Max Scale (Extreme scale stress test!)
        workspace.selectTheme(id: "nordic_frost")
        workspace.settings.uiScale = 1.50
        workspace.settings.cursorStyle = .bar
        await snapWindow(mainWin, name: "04b_nordic_scale150")

        // 5. Execute Mode: Fibonacci assembled, breakpoint set, Labels visible, stepped!
        workspace.selectTheme(id: "martian_obsidian")
        workspace.settings.uiScale = 1.0
        workspace.settings.cursorStyle = .bar
        workspace.settings.labelWindowVisibility = true
        workspace.settings.programArguments = true
        workspace.settings.suggestionMode = .smart
        workspace.syncBackendSettings()
        workspace.newDocument(from: MipsTemplate.all[1]) // Fibonacci
        await workspace.assembleActiveDocument()
        if workspace.textSegment.count > 6 {
            workspace.toggleBreakpoint(at: workspace.textSegment[5].address)
        }
        await workspace.stepForward()
        await workspace.stepForward()
        await workspace.stepForward()
        await workspace.stepForward()
        await snapWindow(mainWin, name: "05_execute_fib_stepped")

        // 6. Execute Mode: Run Fibonacci to completion + ASCII Data Segment + Coproc 1 + Scale 125%
        await workspace.runProgram()
        await waitUntilIdle(maxMs: 3000)
        workspace.dataSegmentAscii = true
        workspace.activeRegisterBank = .cp1
        workspace.selectTheme(id: "midnight_glass")
        workspace.settings.uiScale = 1.25
        await snapWindow(mainWin, name: "06_execute_runio_cp1_ascii_125")
        workspace.dataSegmentAscii = false
        workspace.activeRegisterBank = .registers
        workspace.selectTheme(id: "martian_obsidian")
        workspace.settings.uiScale = 1.0

        // 7. Tools Window: Bitmap Display running Martian Sunset shader!
        workspace.newDocument(from: MipsTemplate.all[3]) // Bitmap Sunset
        workspace.bitmapConnected = true
        await workspace.syncToolConfiguration()
        await workspace.assembleActiveDocument()
        await workspace.runProgram()
        await waitUntilIdle(maxMs: 4000)
        await workspace.refreshActiveToolsIfConnected(onlyIfDirty: false, force: true)
        workspace.activeNativeTool = .bitmapDisplay
        openWindow(id: "mars-tools")
        let toolsWin = await waitForWindow(matching: { $0 != mainWin && $0.title.contains("Tools") })
        toolsWin?.makeKeyAndOrderFront(nil)
        await snapWindow(toolsWin, name: "07_tools_bitmap_sunset")

        // 8. Tools Window: Floating Point Representation
        workspace.activeNativeTool = .floatRepresentation
        await snapWindow(toolsWin, name: "08_tools_float_ieee754")

        // 9. Tools Window: Instruction Statistics
        workspace.activeNativeTool = .instructionStats
        await snapWindow(toolsWin, name: "09_tools_instruction_stats")

        // 10. Tools Window: Digital Lab Sim
        workspace.activeNativeTool = .digitalLabSim
        await snapWindow(toolsWin, name: "10_tools_digital_lab")
        toolsWin?.close()

        // 11. Help Reference Window
        openWindow(id: "mars-help")
        let helpWin = await waitForWindow(matching: { $0 != mainWin && $0.title.contains("Reference") })
        helpWin?.makeKeyAndOrderFront(nil)
        await snapWindow(helpWin, name: "11_help_reference")
        helpWin?.close()

        // 12. Settings Window (Themes & Typing FX)
        openSettings()
        let settingsWin = await waitForWindow(matching: { $0 != mainWin && $0 != toolsWin && $0 != helpWin })
        settingsWin?.makeKeyAndOrderFront(nil)
        await snapWindow(settingsWin, name: "12_settings_themes_fx")
        settingsWin?.close()

        // Restore clean defaults & exit cleanly without prompting on test docs
        for d in workspace.documents { d.isDirty = false }
        workspace.settings.labelWindowVisibility = false
        workspace.settings.programArguments = false
        workspace.syncBackendSettings()
        workspace.shutdown()
        try? await Task.sleep(nanoseconds: 250_000_000)
        NSApp.terminate(nil)
    }
    #endif
}
