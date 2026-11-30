import SwiftUI
import AppKit

final class MarsAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.appearance = NSAppearance(named: .darkAqua)
        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let img = NSImage(contentsOf: iconURL) {
            NSApp.applicationIconImage = img
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        Task { @MainActor in
            for url in urls {
                MarsWorkspace.shared.openFile(url: url)
            }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let canQuit = MainActor.assumeIsolated {
            MarsWorkspace.shared.confirmCloseAllForQuit()
        }
        return canQuit ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        Task { @MainActor in
            MarsWorkspace.shared.shutdown()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

@main
struct MarsMacApp: App {
    @NSApplicationDelegateAdaptor(MarsAppDelegate.self) var appDelegate
    @ViewState private var workspace = MarsWorkspace.shared
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some Scene {
        WindowGroup("MARS") {
            MainWorkspaceView(workspace: workspace)
                .frame(minWidth: 1000, minHeight: 640)
                .task {
                    await maybeRunAutomatedQATour()
                }
        }
        .defaultSize(width: 1380, height: 870)
        .commands {
            // MARK: App Menu
            CommandGroup(replacing: .appInfo) {
                Button("About MARS") {
                    workspace.showAboutSheet = true
                }
            }

            // MARK: File Menu (Preserves native ⌘W for auxiliary windows while offering Close Tab!)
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
                            Button(url.lastPathComponent) { workspace.openFile(url: url) }
                        }
                    }
                }
            }

            CommandGroup(after: .saveItem) {
                Button("Close Active Tab") {
                    workspace.closeDocument()
                }
                .keyboardShortcut("w", modifiers: [.command, .option])
                .disabled(workspace.activeDocument == nil || workspace.executionState.running)

                Button("Close All Tabs") {
                    workspace.closeAllDocuments()
                }
                .disabled(workspace.documents.isEmpty || workspace.executionState.running)

                Divider()

                Button("Save") { workspace.saveDocument() }
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(workspace.activeDocument == nil || workspace.executionState.running)

                Button("Save As…") { workspace.saveDocumentAs() }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
                    .disabled(workspace.activeDocument == nil || workspace.executionState.running)

                Button("Save All") { workspace.saveAllDocuments() }
                    .keyboardShortcut("s", modifiers: [.command, .option])
                    .disabled(workspace.documents.isEmpty || workspace.executionState.running)

                Toggle("Auto-Save", isOn: settingsBinding(\.autoSaveEnabled))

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
                Button("Find & Replace…") {
                    workspace.mode = .edit
                    workspace.showFindBar.toggle()
                }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(workspace.activeDocument == nil || workspace.executionState.running)

                Button("Find Next") {
                    workspace.findDirectionForward = true
                    workspace.findTriggerToken &+= 1
                }
                .keyboardShortcut("g", modifiers: .command)
                .disabled(!workspace.showFindBar || workspace.findQuery.isEmpty)

                Button("Find Previous") {
                    workspace.findDirectionForward = false
                    workspace.findTriggerToken &+= 1
                }
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .disabled(!workspace.showFindBar || workspace.findQuery.isEmpty)

                Button("Go to Line…") {
                    workspace.showGoToLineSheet = true
                }
                .keyboardShortcut("l", modifiers: .command)
                .disabled(workspace.activeDocument == nil)
            }

            // MARK: View Menu (Modes, Panels, Scale, Themes & Typing FX!)
            CommandGroup(after: .sidebar) {
                Divider()
                Button("Edit View") { workspace.mode = .edit }
                    .keyboardShortcut("1", modifiers: .command)
                Button("Execute View") { workspace.mode = .execute }
                    .keyboardShortcut("2", modifiers: .command)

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
                    .keyboardShortcut("+", modifiers: .command)
                Button("Zoom Out (Scale Down)") { workspace.zoomOut() }
                    .keyboardShortcut("-", modifiers: .command)
                Button("Reset UI Scale (100%)") { workspace.resetZoom() }
                    .keyboardShortcut("0", modifiers: .command)

                Divider()
                Menu("Dark Theme") {
                    ForEach(MarsTheme.all) { t in
                        Button {
                            workspace.settings.themeId = t.id
                            workspace.syncBackendSettings()
                        } label: {
                            Text(workspace.settings.themeId == t.id ? "✓ \(t.name)" : t.name)
                        }
                    }
                }

                Menu("Cursor Style") {
                    ForEach(MarsCursorStyle.allCases) { style in
                        Button {
                            workspace.settings.cursorStyle = style
                            workspace.syncBackendSettings()
                        } label: {
                            Text(workspace.settings.cursorStyle == style ? "✓ \(style.displayName)" : style.displayName)
                        }
                    }
                }

                Toggle("Visual Typing & Cursor Effects", isOn: settingsBinding(\.typingEffectsEnabled))

                Menu("Suggestions Mode") {
                    ForEach(MipsSuggestionMode.allCases) { m in
                        Button {
                            workspace.settings.suggestionMode = m
                            workspace.syncBackendSettings()
                        } label: {
                            Text(workspace.settings.suggestionMode == m ? "✓ \(m.displayName)" : m.displayName)
                        }
                    }
                }
            }

            // MARK: Run Menu (Complete MARS Function Key + macOS Shortcuts!)
            CommandMenu("Run") {
                Button("Assemble") {
                    Task { await workspace.assembleActiveDocument() }
                }
                .keyboardShortcut("b", modifiers: .command)
                .disabled(!workspace.backendReady || workspace.activeDocument == nil || workspace.executionState.running)

                Button("Assemble (F3)") {
                    Task { await workspace.assembleActiveDocument() }
                }
                .keyboardShortcut(KeyEquivalent("\u{F706}"), modifiers: [])
                .disabled(!workspace.backendReady || workspace.activeDocument == nil || workspace.executionState.running)

                Divider()

                Button("Go") {
                    Task { await workspace.runProgram() }
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(!workspace.canRunOrStep)

                Button("Go (F5)") {
                    Task { await workspace.runProgram() }
                }
                .keyboardShortcut(KeyEquivalent("\u{F708}"), modifiers: [])
                .disabled(!workspace.canRunOrStep)

                Button("Step") {
                    Task { await workspace.stepForward() }
                }
                .keyboardShortcut("'", modifiers: .command)
                .disabled(!workspace.canRunOrStep)

                Button("Step (F7)") {
                    Task { await workspace.stepForward() }
                }
                .keyboardShortcut(KeyEquivalent("\u{F70A}"), modifiers: [])
                .disabled(!workspace.canRunOrStep)

                Button("Backstep") {
                    Task { await workspace.stepBackward() }
                }
                .keyboardShortcut("'", modifiers: [.command, .shift])
                .disabled(!workspace.executionState.assembled || workspace.executionState.running || !workspace.executionState.canBackstep)

                Button("Backstep (F8)") {
                    Task { await workspace.stepBackward() }
                }
                .keyboardShortcut(KeyEquivalent("\u{F70B}"), modifiers: [])
                .disabled(!workspace.executionState.assembled || workspace.executionState.running || !workspace.executionState.canBackstep)

                Button("Pause (F9)") {
                    Task { await workspace.pauseExecution() }
                }
                .keyboardShortcut(KeyEquivalent("\u{F70C}"), modifiers: [])
                .disabled(!workspace.executionState.running)

                Button("Stop") {
                    Task { await workspace.stopExecution() }
                }
                .keyboardShortcut(".", modifiers: .command)
                .disabled(!workspace.hasPendingStop)

                Button("Stop (F11)") {
                    Task { await workspace.stopExecution() }
                }
                .keyboardShortcut(KeyEquivalent("\u{F70E}"), modifiers: [])
                .disabled(!workspace.hasPendingStop)

                Button("Reset") {
                    Task { await workspace.resetSimulator() }
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(!workspace.executionState.assembled || workspace.executionState.running)

                Button("Reset (F12)") {
                    Task { await workspace.resetSimulator() }
                }
                .keyboardShortcut(KeyEquivalent("\u{F70F}"), modifiers: [])
                .disabled(!workspace.executionState.assembled || workspace.executionState.running)

                Divider()

                Button("Clear All Breakpoints") {
                    workspace.clearAllBreakpoints()
                }
                .keyboardShortcut("k", modifiers: .command)
                .disabled(workspace.breakpoints.isEmpty || workspace.executionState.running)

                Button("Toggle All Breakpoints") {
                    workspace.toggleAllBreakpointsEnabled()
                }
                .keyboardShortcut("t", modifiers: .command)
                .disabled(workspace.breakpoints.isEmpty || workspace.executionState.running)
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

                Divider()

                Button("MARS & MIPS Instruction Reference") {
                    openWindow(id: "mars-help")
                }
                .keyboardShortcut("?", modifiers: .command)

                Button("MIPS Help (F1)") {
                    openWindow(id: "mars-help")
                }
                .keyboardShortcut(KeyEquivalent("\u{F704}"), modifiers: [])
            }
        }

        // Native macOS Settings Window (⌘,)
        Settings {
            MarsSettingsView(workspace: workspace)
        }

        // Dedicated Native Liquid Glass Tools Window
        Window("MARS Hardware & Simulator Tools", id: "mars-tools") {
            ToolsHubView(workspace: workspace)
        }
        .defaultSize(width: 980, height: 650)

        // Dedicated MIPS & MARS Reference Window
        Window("MARS & MIPS Reference", id: "mars-help") {
            HelpReferenceView(workspace: workspace)
        }
        .defaultSize(width: 960, height: 650)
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
            workspace.onboardingStep = 2
            await snapWindow(mainWin, name: "onboarding_toolbar_step")
            workspace.onboardingStep = 3
            await snapWindow(mainWin, name: "onboarding_customize_step")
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
        workspace.settings.themeId = "martian_obsidian"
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
        workspace.settings.themeId = "cyberpunk_neon"
        workspace.settings.cursorStyle = .block
        workspace.showFindBar = true
        workspace.findQuery = "Bug"
        workspace.runLiveAnalysisNow()
        await snapWindow(mainWin, name: "02_smart_ide_cyberpunk_block")
        workspace.showFindBar = false

        // 3. Tokyo Night @ 135% Large UI Scale (Stress test scaling in Edit Mode!)
        workspace.settings.themeId = "tokyo_night"
        workspace.settings.uiScale = 1.35
        workspace.settings.cursorStyle = .underline
        workspace.settings.suggestionMode = .original
        workspace.runLiveAnalysisNow()
        await snapWindow(mainWin, name: "03_tokyo_night_scale135_original")

        // 4. Emerald Terminal @ 85% Compact Scale
        workspace.settings.themeId = "emerald_terminal"
        workspace.settings.uiScale = 0.85
        workspace.settings.cursorStyle = .thickBar
        await snapWindow(mainWin, name: "04_emerald_scale85")

        // 4b. Nordic Frost @ 150% Max Scale (Extreme scale stress test!)
        workspace.settings.themeId = "nordic_frost"
        workspace.settings.uiScale = 1.50
        workspace.settings.cursorStyle = .bar
        await snapWindow(mainWin, name: "04b_nordic_scale150")

        // 5. Execute Mode: Fibonacci assembled, breakpoint set, Labels visible, stepped!
        workspace.settings.themeId = "martian_obsidian"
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
        workspace.settings.themeId = "midnight_glass"
        workspace.settings.uiScale = 1.25
        await snapWindow(mainWin, name: "06_execute_runio_cp1_ascii_125")
        workspace.dataSegmentAscii = false
        workspace.activeRegisterBank = .registers
        workspace.settings.themeId = "martian_obsidian"
        workspace.settings.uiScale = 1.0

        // 7. Tools Window: Bitmap Display running Martian Sunset shader!
        workspace.newDocument(from: MipsTemplate.all[3]) // Bitmap Sunset
        workspace.bitmapConnected = true
        await workspace.syncToolConfiguration()
        await workspace.assembleActiveDocument()
        await workspace.runProgram()
        await waitUntilIdle(maxMs: 4000)
        await workspace.refreshActiveToolsIfConnected()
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
}
