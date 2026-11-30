import Foundation
import SwiftUI
import AppKit
import QuartzCore
import UniformTypeIdentifiers

@MainActor
@Observable
public final class MarsWorkspace {
    public static let shared = MarsWorkspace()

    // Engine
    private let engine = MarsEngineClient()
    public var backendReady: Bool = false
    public var backendVersion: String = "4.5"
    public var backendError: String? = nil

    // Layout & Modes
    public var mode: WorkspaceMode = .edit
    public var showInspector: Bool = true
    public var showConsole: Bool = true
    public var activeConsoleTab: ConsoleTab = .messages
    public var activeRegisterBank: RegisterBankTab = .registers
    public var showFindBar: Bool = false
    public var findQuery: String = ""
    public var replaceQuery: String = ""
    public var findCaseSensitive: Bool = false
    public var findTriggerToken: Int = 0
    public var findDirectionForward: Bool = true
    public var replaceTriggerToken: Int = 0
    public var replaceAllTriggerToken: Int = 0

    // Sheets, Popovers & Windows
    public var showDumpMemorySheet: Bool = false
    public var showAboutSheet: Bool = false
    public var showGoToLineSheet: Bool = false
    public var showTemplateSheet: Bool = false
    public var showOnboardingTour: Bool = false
    public var onboardingStep: Int = 0
    public var showSpeedPopover: Bool = false
    public var showScalePopover: Bool = false
    public var showThemeFXPopover: Bool = false
    public var activeNativeTool: NativeToolKind? = nil

    // Documents & Workspace Folder
    public var documents: [MarsDocument] = []
    public var activeDocumentId: UUID? = nil
    public var workspaceFolderURL: URL? = nil
    public var workspaceFiles: [URL] = []
    public var recentFileURLs: [URL] = []
    public var autoSaveStatusText: String = ""

    // Smart IDE Live Diagnostics
    public var liveDiagnostics: [MipsLiveDiagnostic] = []

    // Assembly & Execution State
    public var textSegment: [TextSegmentRow] = []
    public var labels: [LabelSymbol] = []
    public var errors: [AssemblerErrorItem] = []
    public var breakpoints: Set<Int> = []
    public var breakpointsEnabled: Bool = true
    public var programArgumentsText: String = ""
    public var runSpeedIndex: Int = MarsRunSpeed.maxIndex
    public var isTerminated: Bool = false
    public var requestedTextScrollAddress: Int? = nil
    public var requestedTextScrollToken: Int = 0

    public var executionState: ExecutionStateSnapshot = ExecutionStateSnapshot()
    public var statusHeadline: String = "Ready"
    public var statusBadgeColor: Color = .secondary

    // Data Segment Inspector State
    public var dataSegmentPreset: DataSegmentPreset = .data
    public var dataSegmentBaseAddress: Int = 0x10010000
    public var dataSegmentWords: [MemoryWord] = []
    public var dataSegmentAscii: Bool = false
    public var highlightedDataAddress: Int? = nil

    // Console Logs
    public var marsMessages: String = ""
    public var runIOOutput: String = ""
    public var inlineInputRequest: PendingInputRequest? = nil
    public var popupInputRequest: PendingInputRequest? = nil
    public var activeDialogRequest: PendingDialogRequest? = nil

    // Metadata & Reference Docs
    public var settings: MarsSettingsModel = MarsSettingsModel()
    public var memoryConfigurations: [MemoryConfigInfo] = []
    public var dumpSegments: [DumpSegmentInfo] = []
    public var dumpFormats: [DumpFormatInfo] = []
    public var basicInstructions: [InstructionDoc] = []
    public var extendedInstructions: [InstructionDoc] = []
    public var directives: [DirectiveDoc] = []
    public var classicTools: [ClassicToolInfo] = []

    // Native Tool Live State
    public var bitmapPixels: [Int] = []
    public var bitmapCGImage: CGImage? = nil
    public var bitmapBaseAddress: Int = 0x10008000
    public var bitmapUnitWidth: Int = 8
    public var bitmapUnitHeight: Int = 8
    public var bitmapDisplayWidth: Int = 512
    public var bitmapDisplayHeight: Int = 512
    public var bitmapConnected: Bool = false

    public var mmioConnected: Bool = false
    public var mmioDisplayText: String = ""

    public var digitalLabConnected: Bool = false

    public var cacheConnected: Bool = false
    public var cachePlacement: Int = 0
    public var cacheReplacement: Int = 0
    public var cacheSetSize: Int = 2
    public var cacheNumBlocks: Int = 8
    public var cacheBlockSizeWords: Int = 4

    public var memVisConnected: Bool = false
    public var memVisBaseAddress: Int = 0x10010000
    public var memVisCounts: [Int] = Array(repeating: 0, count: 256)

    private var eventTask: Task<Void, Never>?
    private var autoSaveTask: Task<Void, Never>?
    private var liveAnalysisTask: Task<Void, Never>?
    private var analysisGeneration: Int = 0
    private var cachedBasicOpcodes: Set<String> = []
    private var cachedAllOpcodes: Set<String> = []
    private var pendingRunIOBuffer: String = ""
    private var runIOFlushTask: Task<Void, Never>?
    private var lastTickRefreshTime: CFTimeInterval = 0
    private var pendingAssembleOnReady: Bool = false
    private var untitledCounter: Int = 1

    public var activeDocument: MarsDocument? {
        documents.first(where: { $0.id == activeDocumentId })
    }

    public var activeTheme: MarsTheme {
        MarsTheme.resolved(id: settings.themeId)
    }

    public var uiScale: CGFloat {
        CGFloat(max(0.85, min(1.50, settings.uiScale)))
    }

    public var uiScalePercentText: String {
        "\(Int((settings.uiScale * 100.0).rounded()))%"
    }

    public var canRunOrStep: Bool {
        executionState.assembled && !executionState.running && !isTerminated
    }

    public var hasPendingStop: Bool {
        executionState.running || inlineInputRequest != nil || popupInputRequest != nil || activeDialogRequest != nil
    }

    public func monoFont(_ baseSize: CGFloat, weight: Font.Weight = .regular) -> Font {
        MarsFonts.swiftUIMonoFont(family: settings.editorFontFamily, size: baseSize * uiScale, weight: weight)
    }

    public func uiFont(_ baseSize: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: baseSize * uiScale, weight: weight)
    }

    public func setUIScale(_ newValue: Double) {
        let clamped = max(0.85, min(1.50, (newValue * 20.0).rounded() / 20.0))
        settings.uiScale = clamped
        syncBackendSettings()
    }

    public func zoomIn() { setUIScale(settings.uiScale + 0.10) }
    public func zoomOut() { setUIScale(settings.uiScale - 0.10) }
    public func resetZoom() { setUIScale(1.0) }

    public var allInstructions: [InstructionDoc] {
        basicInstructions + extendedInstructions
    }

    public var knownOpcodeSet: Set<String> {
        settings.extendedAssembler ? cachedAllOpcodes : cachedBasicOpcodes
    }

    private func rebuildCachedOpcodeSets() {
        cachedBasicOpcodes = Set(basicInstructions.map { $0.name.lowercased() })
        cachedAllOpcodes = cachedBasicOpcodes.union(extendedInstructions.map { $0.name.lowercased() })
    }

    private init() {
        loadEditorDefaults()
        loadRecentFiles()
        let starter = MipsTemplate.all[0]
        let doc = MarsDocument(title: starter.filename, fileURL: nil, content: starter.code, isDirty: false)
        documents = [doc]
        activeDocumentId = doc.id
        let isAutomatedQA = ProcessInfo.processInfo.environment["MARS_QA_SHOTS"] != nil
            || CommandLine.arguments.contains("--qa-screenshots")
        if !isAutomatedQA && !UserDefaults.standard.bool(forKey: "mars.hasCompletedOnboarding") {
            showOnboardingTour = true
        }
        bootBackend()
    }

    public func completeOnboarding() {
        showOnboardingTour = false
        UserDefaults.standard.set(true, forKey: "mars.hasCompletedOnboarding")
    }

    public func startOnboardingTour() {
        onboardingStep = 0
        showOnboardingTour = true
    }

    // MARK: - Backend Lifecycle

    public func bootBackend() {
        backendError = nil
        eventTask?.cancel()
        eventTask = Task { [weak self] in
            guard let self else { return }
            do {
                let stream = try await self.engine.start()
                for await event in stream {
                    await self.handleBackendEvent(event)
                }
            } catch {
                self.backendError = error.localizedDescription
                self.appendMarsMessage("Backend startup error: \(error.localizedDescription)\n")
            }
        }
    }

    private func rpc(_ method: String, params: [String: Any] = [:]) async throws -> SendableJSON {
        try await engine.call(method, params: SendableJSON(params))
    }

    public func shutdown() {
        eventTask?.cancel()
        autoSaveTask?.cancel()
        liveAnalysisTask?.cancel()
        runIOFlushTask?.cancel()
        Task {
            await engine.stopProcess()
        }
    }

    private func flushPendingRunIO() {
        runIOFlushTask?.cancel()
        runIOFlushTask = nil
        guard !pendingRunIOBuffer.isEmpty else { return }
        runIOOutput.append(pendingRunIOBuffer)
        pendingRunIOBuffer.removeAll(keepingCapacity: true)
        if runIOOutput.count > 250_000 {
            runIOOutput = String(runIOOutput.suffix(200_000))
        }
    }

    private func enqueueRunIO(_ text: String) {
        pendingRunIOBuffer.append(text)
        guard runIOFlushTask == nil else { return }
        runIOFlushTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 16_000_000) // 60Hz console coalescing
            self?.flushPendingRunIO()
        }
    }

    private func handleBackendEvent(_ event: MarsBackendEvent) async {
        switch event {
        case .ready(let ver):
            backendVersion = ver
            await initializeFromBackend()
        case .runIO(let text):
            enqueueRunIO(text)
        case .marsMessage(let text):
            appendMarsMessage(text)
        case .stateTick(let state, let updatedText):
            applyExecutionState(state)
            if let updatedText {
                self.textSegment = updatedText
            }
            let now = CACurrentMediaTime()
            if now - lastTickRefreshTime >= 0.033 {
                lastTickRefreshTime = now
                await refreshDataSegment()
                await refreshActiveToolsIfConnected(onlyIfDirty: true)
            }
        case .runFinished(let done, let reason, let errorMsg, let state, let updatedText):
            flushPendingRunIO()
            applyExecutionState(state)
            if let updatedText {
                self.textSegment = updatedText
            }
            if let errorMsg, !errorMsg.isEmpty {
                appendMarsMessage(errorMsg + "\n")
                activeConsoleTab = .messages
                showConsole = true
            }
            switch reason {
            case "NORMAL_TERMINATION":
                isTerminated = true
                appendRunIO("\n-- program is finished running --\n")
                statusHeadline = "Finished"
                statusBadgeColor = .green
            case "BREAKPOINT":
                isTerminated = false
                statusHeadline = "Paused at Breakpoint"
                statusBadgeColor = .orange
            case "PAUSED":
                isTerminated = false
                statusHeadline = "Paused"
                statusBadgeColor = .yellow
            case "STOPPED":
                isTerminated = false
                appendRunIO("\n-- program execution terminated by user --\n")
                statusHeadline = "Stopped"
                statusBadgeColor = .secondary
            case "EXCEPTION":
                isTerminated = true
                activeRegisterBank = .cp0
                appendRunIO("\n-- program is finished running (dropped off / exception) --\n")
                statusHeadline = "Runtime Exception"
                statusBadgeColor = .red
            default:
                isTerminated = done
                statusHeadline = done ? "Finished" : "Paused"
                statusBadgeColor = done ? .green : .secondary
            }
            await refreshDataSegment()
            await refreshActiveToolsIfConnected(onlyIfDirty: false)
        case .inputRequest(let req):
            flushPendingRunIO()
            showConsole = true
            activeConsoleTab = .runIO
            if req.popup {
                popupInputRequest = req
            } else {
                inlineInputRequest = req
            }
            statusHeadline = "Waiting for Input"
            statusBadgeColor = .blue
        case .dialogRequest(let req):
            flushPendingRunIO()
            activeDialogRequest = req
            statusHeadline = "Waiting for Dialog"
            statusBadgeColor = .blue
        case .mmioDisplay(let charCode, let clear):
            if clear {
                mmioDisplayText = ""
            } else if let scalar = UnicodeScalar(charCode) {
                mmioDisplayText.append(Character(scalar))
            }
        case .terminated(let status):
            backendReady = false
            if status != 0 {
                backendError = "MARS backend exited unexpectedly (code \(status))."
            }
        }
    }

    private func initializeFromBackend() async {
        do {
            let res = try await rpc("init")
            backendReady = true
            backendError = nil
            if let sDict = res["settings"] as? [String: Any] {
                applyBackendSettings(sDict)
            }
            if let cfgs = res["memoryConfigurations"] as? [[String: Any]] {
                memoryConfigurations = cfgs.map { c in
                    let items = ((c["items"] as? [[String: Any]]) ?? []).map { it in
                        MemoryConfigAddressItem(name: (it["name"] as? String) ?? "", address: (it["address"] as? Int) ?? 0)
                    }
                    return MemoryConfigInfo(id: (c["id"] as? String) ?? "", name: (c["name"] as? String) ?? "", items: items)
                }
            }
            if let mm = res["currentMemoryConfig"] as? [String: Any] {
                executionState.memoryMap = MarsEngineClient.parseMemoryMap(mm)
                dataSegmentBaseAddress = executionState.memoryMap.dataBase
                bitmapBaseAddress = executionState.memoryMap.globalPointer
                memVisBaseAddress = executionState.memoryMap.dataBase
            }
            if let dumps = res["dumpFormats"] as? [[String: Any]] {
                dumpFormats = dumps.map { d in
                    DumpFormatInfo(
                        name: (d["name"] as? String) ?? "",
                        commandDescriptor: (d["commandDescriptor"] as? String) ?? "",
                        description: (d["description"] as? String) ?? "",
                        fileExtension: (d["fileExtension"] as? String) ?? ""
                    )
                }
            }
            if let basics = res["basicInstructions"] as? [[String: Any]] {
                basicInstructions = basics.map { d in
                    InstructionDoc(name: (d["name"] as? String) ?? "", example: (d["example"] as? String) ?? "", description: (d["description"] as? String) ?? "", isBasic: true)
                }
            }
            if let exts = res["extendedInstructions"] as? [[String: Any]] {
                extendedInstructions = exts.map { d in
                    InstructionDoc(name: (d["name"] as? String) ?? "", example: (d["example"] as? String) ?? "", description: (d["description"] as? String) ?? "", isBasic: false)
                }
            }
            rebuildCachedOpcodeSets()
            if let dirs = res["directives"] as? [[String: Any]] {
                directives = dirs.map { d in
                    DirectiveDoc(name: (d["name"] as? String) ?? "", description: (d["description"] as? String) ?? "")
                }
            }
            if let tools = res["classicTools"] as? [[String: Any]] {
                classicTools = tools.map { d in
                    ClassicToolInfo(className: (d["className"] as? String) ?? "", name: (d["name"] as? String) ?? "", description: (d["description"] as? String) ?? "")
                }
            }
            let stDict = try await rpc("get_state")
            applyExecutionState(MarsEngineClient.parseState(stDict.dict))
            await refreshDataSegment()
            runLiveAnalysisNow()
            appendMarsMessage("MARS \(backendVersion) engine ready — native macOS Liquid Glass edition.\n")

            if pendingAssembleOnReady {
                pendingAssembleOnReady = false
                await assembleActiveDocument()
            }
        } catch {
            backendError = error.localizedDescription
            appendMarsMessage("Initialization failed: \(error.localizedDescription)\n")
        }
    }

    // MARK: - Live Smart IDE Analyzer & Auto-Save

    public func notifyActiveDocumentEdited() {
        scheduleLiveAnalysis()
        scheduleAutoSaveIfNeeded()
    }

    public func scheduleLiveAnalysis() {
        liveAnalysisTask?.cancel()
        guard settings.suggestionMode == .smart else {
            liveDiagnostics = []
            return
        }
        analysisGeneration &+= 1
        let gen = analysisGeneration
        guard let doc = activeDocument else { liveDiagnostics = []; return }
        let source = doc.content
        let opcodes = knownOpcodeSet
        let ext = settings.extendedAssembler
        liveAnalysisTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 140_000_000)
            guard !Task.isCancelled else { return }
            let results = await Task.detached(priority: .userInitiated) {
                MipsStaticAnalyzer.analyze(source: source, knownOpcodes: opcodes, extendedEnabled: ext)
            }.value
            guard !Task.isCancelled, let self, self.analysisGeneration == gen else { return }
            self.liveDiagnostics = results
        }
    }

    public func runLiveAnalysisNow() {
        liveAnalysisTask?.cancel()
        analysisGeneration &+= 1
        guard settings.suggestionMode == .smart, let doc = activeDocument else {
            liveDiagnostics = []
            return
        }
        liveDiagnostics = MipsStaticAnalyzer.analyze(
            source: doc.content,
            knownOpcodes: knownOpcodeSet,
            extendedEnabled: settings.extendedAssembler
        )
    }

    public func applyQuickFix(_ diag: MipsLiveDiagnostic) {
        guard let doc = activeDocument, let replacement = diag.replacementToken else { return }
        var lines = doc.content.components(separatedBy: "\n")
        let idx = diag.line - 1
        guard idx >= 0 && idx < lines.count else { return }
        let line = lines[idx]
        let ns = line as NSString
        let start = max(0, min(ns.length, diag.column - 1))
        let len = max(0, min(ns.length - start, diag.length))
        guard len > 0 else { return }
        lines[idx] = ns.replacingCharacters(in: NSRange(location: start, length: len), with: replacement)
        doc.content = lines.joined(separator: "\n")
        doc.isDirty = true
        notifyActiveDocumentEdited()
    }

    private func scheduleAutoSaveIfNeeded() {
        autoSaveTask?.cancel()
        guard settings.autoSaveEnabled, let doc = activeDocument, doc.fileURL != nil, doc.isDirty else { return }
        let targetId = doc.id
        autoSaveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_100_000_000)
            guard !Task.isCancelled, let self else { return }
            guard self.settings.autoSaveEnabled,
                  let target = self.documents.first(where: { $0.id == targetId }),
                  let url = target.fileURL,
                  target.isDirty else { return }
            do {
                try target.content.write(to: url, atomically: true, encoding: .utf8)
                target.isDirty = false
                self.autoSaveStatusText = "Auto-saved"
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    if self.autoSaveStatusText == "Auto-saved" {
                        self.autoSaveStatusText = ""
                    }
                }
            } catch {}
        }
    }

    // MARK: - Document Operations

    public func newDocument(from template: MipsTemplate? = nil) {
        let tpl = template ?? MipsTemplate.all.last!
        let name = template != nil ? tpl.filename : "untitled\(untitledCounter).asm"
        if template == nil { untitledCounter += 1 }
        let doc = MarsDocument(title: name, fileURL: nil, content: tpl.code, isDirty: false)
        documents.append(doc)
        activeDocumentId = doc.id
        mode = .edit
        runLiveAnalysisNow()
    }

    public func openFilePanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.plainText, .sourceCode]
        panel.allowsOtherFileTypes = true
        panel.title = "Open MIPS Assembly File"
        if panel.runModal() == .OK {
            for url in panel.urls {
                openFile(url: url)
            }
        }
    }

    public func openFolderPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.title = "Open MIPS Project Folder"
        if panel.runModal() == .OK, let url = panel.url {
            setWorkspaceFolder(url)
        }
    }

    public func setWorkspaceFolder(_ url: URL) {
        workspaceFolderURL = url
        refreshWorkspaceFolder()
    }

    public func refreshWorkspaceFolder() {
        guard let folder = workspaceFolderURL else { workspaceFiles = []; return }
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) else {
            workspaceFiles = []
            return
        }
        workspaceFiles = items
            .filter { url in
                let ext = url.pathExtension.lowercased()
                return ext == "asm" || ext == "s" || ext == "mips" || ext == "txt"
            }
            .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
    }

    public func openFile(url: URL) {
        if let existing = documents.first(where: { $0.fileURL == url }) {
            activeDocumentId = existing.id
            runLiveAnalysisNow()
            triggerAssembleOnOpenIfNeeded()
            return
        }
        do {
            let text = try String(contentsOf: url, encoding: .utf8)
            let doc = MarsDocument(title: url.lastPathComponent, fileURL: url, content: text, isDirty: false)
            documents.append(doc)
            activeDocumentId = doc.id
            recordRecentFile(url)
            if workspaceFolderURL == nil {
                setWorkspaceFolder(url.deletingLastPathComponent())
            }
            runLiveAnalysisNow()
            triggerAssembleOnOpenIfNeeded()
        } catch {
            appendMarsMessage("Could not open \(url.path): \(error.localizedDescription)\n")
        }
    }

    private func triggerAssembleOnOpenIfNeeded() {
        guard settings.assembleOnOpen else { return }
        if backendReady {
            Task { await assembleActiveDocument() }
        } else {
            pendingAssembleOnReady = true
        }
    }

    @discardableResult
    public func saveDocument(_ doc: MarsDocument? = nil) -> Bool {
        guard let target = doc ?? activeDocument else { return false }
        if let url = target.fileURL {
            do {
                try target.content.write(to: url, atomically: true, encoding: .utf8)
                target.isDirty = false
                recordRecentFile(url)
                refreshWorkspaceFolder()
                return true
            } catch {
                appendMarsMessage("Failed to save \(url.path): \(error.localizedDescription)\n")
                return false
            }
        } else {
            return saveDocumentAs(target)
        }
    }

    @discardableResult
    public func saveDocumentAs(_ doc: MarsDocument? = nil) -> Bool {
        guard let target = doc ?? activeDocument else { return false }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = target.displayName.hasSuffix(".asm") || target.displayName.hasSuffix(".s")
            ? target.displayName
            : (target.displayName + ".asm")
        panel.title = "Save MIPS Assembly File"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try target.content.write(to: url, atomically: true, encoding: .utf8)
                target.fileURL = url
                target.title = url.lastPathComponent
                target.isDirty = false
                recordRecentFile(url)
                if workspaceFolderURL == nil {
                    setWorkspaceFolder(url.deletingLastPathComponent())
                } else {
                    refreshWorkspaceFolder()
                }
                return true
            } catch {
                appendMarsMessage("Failed to save \(url.path): \(error.localizedDescription)\n")
            }
        }
        return false
    }

    public func saveAllDocuments() {
        for doc in documents where doc.isDirty {
            _ = saveDocument(doc)
        }
    }

    @discardableResult
    public func closeDocument(_ doc: MarsDocument? = nil) -> Bool {
        guard let target = doc ?? activeDocument else { return true }
        if target.isDirty {
            let alert = NSAlert()
            alert.messageText = "Save changes to \"\(target.displayName)\"?"
            alert.informativeText = "Your changes will be lost if you close without saving."
            alert.addButton(withTitle: "Save")
            alert.addButton(withTitle: "Don't Save")
            alert.addButton(withTitle: "Cancel")
            let resp = alert.runModal()
            if resp == .alertFirstButtonReturn {
                if !saveDocument(target) { return false }
            } else if resp == .alertThirdButtonReturn {
                return false
            }
        }
        if let idx = documents.firstIndex(where: { $0.id == target.id }) {
            documents.remove(at: idx)
            if activeDocumentId == target.id {
                activeDocumentId = documents.indices.contains(max(0, idx - 1)) ? documents[max(0, idx - 1)].id : documents.first?.id
            }
        }
        runLiveAnalysisNow()
        return true
    }

    @discardableResult
    public func closeAllDocuments() -> Bool {
        let copy = documents
        for doc in copy {
            if !closeDocument(doc) {
                return false
            }
        }
        return true
    }

    public func confirmCloseAllForQuit() -> Bool {
        let dirtyDocs = documents.filter(\.isDirty)
        guard !dirtyDocs.isEmpty else { return true }
        for doc in dirtyDocs {
            if !closeDocument(doc) {
                return false
            }
        }
        return true
    }

    public func printActiveDocument() {
        guard let doc = activeDocument else { return }
        let printInfo = NSPrintInfo.shared
        let printableWidth = max(460, printInfo.paperSize.width - printInfo.leftMargin - printInfo.rightMargin)
        let tv = NSTextView(frame: NSRect(x: 0, y: 0, width: printableWidth, height: 720))
        tv.string = doc.content
        tv.font = MarsFonts.nsMonoFont(family: settings.editorFontFamily, size: CGFloat(max(9.0, min(14.0, settings.editorFontSize * 0.85))))
        tv.sizeToFit()
        let op = NSPrintOperation(view: tv, printInfo: printInfo)
        op.jobTitle = doc.displayName
        op.run()
    }

    // MARK: - Assemble & Execute Actions

    public func assembleActiveDocument() async {
        guard backendReady else {
            appendMarsMessage("MARS backend is not ready.\n")
            return
        }
        guard let doc = activeDocument else {
            appendMarsMessage("Open or create a MIPS assembly file before assembling.\n")
            return
        }

        let assemblePath: String
        if let url = doc.fileURL {
            if doc.isDirty {
                try? doc.content.write(to: url, atomically: true, encoding: .utf8)
                doc.isDirty = false
            }
            assemblePath = url.path
        } else {
            // Isolated per-document scratch directory so AssembleAll never pulls stale files!
            let tmpDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("MARS_Scratch_\(doc.id.uuidString)", isDirectory: true)
            try? FileManager.default.removeItem(at: tmpDir)
            try? FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            let tmpFile = tmpDir.appendingPathComponent(doc.displayName.hasSuffix(".asm") ? doc.displayName : "\(doc.displayName).asm")
            try? doc.content.write(to: tmpFile, atomically: true, encoding: .utf8)
            assemblePath = tmpFile.path
        }

        do {
            let res = try await rpc("assemble", params: [
                "filePath": assemblePath,
                "programArgs": programArgumentsText
            ])
            let msg = (res["messages"] as? String) ?? ""
            appendMarsMessage(msg + "\n")

            let errs = ((res["errors"] as? [[String: Any]]) ?? []).map { d in
                AssemblerErrorItem(
                    filename: (d["filename"] as? String) ?? "",
                    line: (d["line"] as? Int) ?? 0,
                    position: (d["position"] as? Int) ?? 0,
                    message: (d["message"] as? String) ?? "",
                    isWarning: (d["isWarning"] as? Bool) ?? false
                )
            }
            errors = errs

            let success = (res["success"] as? Bool) ?? false
            if success {
                textSegment = MarsEngineClient.parseTextSegment((res["textSegment"] as? [[String: Any]]) ?? [])
                labels = MarsEngineClient.parseLabels((res["labels"] as? [[String: Any]]) ?? [])
                breakpoints.removeAll()
                breakpointsEnabled = true
                isTerminated = false
                if let stDict = res["state"] as? [String: Any] {
                    applyExecutionState(MarsEngineClient.parseState(stDict))
                }
                mode = .execute
                statusHeadline = "Assembled"
                statusBadgeColor = .green
                selectDataSegmentPreset(.data)
                await refreshDataSegment()
                await refreshActiveToolsIfConnected()
            } else {
                isTerminated = false
                statusHeadline = "Assemble Failed"
                statusBadgeColor = .red
                showConsole = true
                activeConsoleTab = .messages
                if let firstErr = errs.first(where: { !$0.isWarning && $0.line > 0 }) {
                    jumpToError(firstErr)
                }
            }
        } catch {
            appendMarsMessage("Assemble error: \(error.localizedDescription)\n")
            statusHeadline = "Assemble Error"
            statusBadgeColor = .red
        }
    }

    public func runProgram() async {
        guard canRunOrStep else { return }
        let activeBps = breakpointsEnabled ? Array(breakpoints) : []
        executionState.running = true
        statusHeadline = "Running"
        statusBadgeColor = .blue
        showConsole = true
        activeConsoleTab = .runIO

        do {
            _ = try await rpc("run", params: [
                "breakpoints": activeBps,
                "speed": MarsRunSpeed.speed(for: runSpeedIndex),
                "programArgs": programArgumentsText
            ])
        } catch {
            executionState.running = false
            appendMarsMessage("Run error: \(error.localizedDescription)\n")
        }
    }

    public func stepForward() async {
        guard canRunOrStep else { return }
        do {
            let res = try await rpc("step", params: [
                "count": 1,
                "programArgs": programArgumentsText
            ])
            if let stDict = res["state"] as? [String: Any] {
                applyExecutionState(MarsEngineClient.parseState(stDict))
            }
            if let updated = res["textSegment"] as? [[String: Any]] {
                textSegment = MarsEngineClient.parseTextSegment(updated)
            }
            if let errMsg = res["errorMessage"] as? String, !errMsg.isEmpty {
                isTerminated = true
                activeRegisterBank = .cp0
                appendMarsMessage(errMsg + "\n")
                showConsole = true
                activeConsoleTab = .messages
                statusHeadline = "Runtime Exception"
                statusBadgeColor = .red
            } else if (res["done"] as? Bool) == true {
                isTerminated = true
                appendRunIO("\n-- program is finished running --\n")
                statusHeadline = "Finished"
                statusBadgeColor = .green
            } else {
                isTerminated = false
                statusHeadline = "Stepping"
                statusBadgeColor = .blue
            }
            await refreshDataSegment()
            await refreshActiveToolsIfConnected()
        } catch {
            appendMarsMessage("Step error: \(error.localizedDescription)\n")
        }
    }

    public func stepBackward() async {
        guard executionState.assembled, !executionState.running, executionState.canBackstep else { return }
        do {
            let res = try await rpc("backstep")
            if let stDict = res["state"] as? [String: Any] {
                applyExecutionState(MarsEngineClient.parseState(stDict))
            }
            if let updated = res["textSegment"] as? [[String: Any]] {
                textSegment = MarsEngineClient.parseTextSegment(updated)
            }
            isTerminated = false
            statusHeadline = "Backstepped"
            statusBadgeColor = .purple
            await refreshDataSegment()
            await refreshActiveToolsIfConnected()
        } catch {
            appendMarsMessage("Backstep error: \(error.localizedDescription)\n")
        }
    }

    public func pauseExecution() async {
        guard executionState.running else { return }
        _ = try? await rpc("pause")
    }

    public func stopExecution() async {
        inlineInputRequest = nil
        popupInputRequest = nil
        activeDialogRequest = nil
        _ = try? await rpc("stop")
    }

    public func resetSimulator() async {
        guard executionState.assembled else { return }
        inlineInputRequest = nil
        popupInputRequest = nil
        activeDialogRequest = nil
        do {
            let res = try await rpc("reset", params: [
                "programArgs": programArgumentsText
            ])
            if let seg = res["textSegment"] as? [[String: Any]] {
                textSegment = MarsEngineClient.parseTextSegment(seg)
            }
            if let stDict = res["state"] as? [String: Any] {
                applyExecutionState(MarsEngineClient.parseState(stDict))
            }
            isTerminated = false
            highlightedDataAddress = nil
            appendRunIO("\nReset: reset completed.\n\n")
            statusHeadline = "Reset"
            statusBadgeColor = .secondary
            await refreshDataSegment()
            await refreshActiveToolsIfConnected()
        } catch {
            appendMarsMessage("Reset error: \(error.localizedDescription)\n")
        }
    }

    public func updateRunSpeed(_ newIndex: Int) {
        runSpeedIndex = max(0, min(MarsRunSpeed.maxIndex, newIndex))
        let spd = MarsRunSpeed.speed(for: runSpeedIndex)
        Task {
            _ = try? await rpc("set_speed", params: ["speed": spd])
        }
    }

    // MARK: - Breakpoints

    public func toggleBreakpoint(at address: Int) {
        if breakpoints.contains(address) {
            breakpoints.remove(address)
        } else {
            breakpoints.insert(address)
        }
    }

    public func clearAllBreakpoints() {
        breakpoints.removeAll()
    }

    public func toggleAllBreakpointsEnabled() {
        breakpointsEnabled.toggle()
    }

    public func scrollToTextAddress(_ address: Int) {
        mode = .execute
        requestedTextScrollAddress = address
        requestedTextScrollToken &+= 1
    }

    // MARK: - Memory & Registers Editing

    public func selectDataSegmentPreset(_ preset: DataSegmentPreset) {
        dataSegmentPreset = preset
        let addr = preset.address(memoryMap: executionState.memoryMap, gpr: executionState.gpr)
        dataSegmentBaseAddress = addr & ~0x1F
        Task { await refreshDataSegment() }
    }

    public func pageDataSegment(deltaRows: Int) {
        let deltaBytes = deltaRows * 32
        dataSegmentBaseAddress = Int(Int32(truncatingIfNeeded: dataSegmentBaseAddress &+ deltaBytes)) & ~0x1F
        Task { await refreshDataSegment() }
    }

    public func jumpToMemoryAddress(_ address: Int) {
        highlightedDataAddress = address & ~3
        dataSegmentBaseAddress = address & ~0x1F
        Task { await refreshDataSegment() }
    }

    public func refreshDataSegment() async {
        guard backendReady else { return }
        do {
            let res = try await rpc("get_memory", params: [
                "startAddress": dataSegmentBaseAddress,
                "wordCount": 128
            ])
            let words = ((res["words"] as? [[String: Any]]) ?? []).map { w in
                MemoryWord(address: (w["address"] as? Int) ?? 0, value: (w["value"] as? Int) ?? 0)
            }
            dataSegmentWords = words
        } catch {}
    }

    public func writeMemoryWord(address: Int, value: Int) async {
        do {
            let res = try await rpc("set_memory_word", params: [
                "address": address,
                "value": value
            ])
            if let seg = res["textSegment"] as? [[String: Any]] {
                textSegment = MarsEngineClient.parseTextSegment(seg)
            }
            if let stDict = try? await rpc("get_state") {
                applyExecutionState(MarsEngineClient.parseState(stDict.dict))
            }
            await refreshDataSegment()
        } catch {
            appendMarsMessage("Memory write error: \(error.localizedDescription)\n")
        }
    }

    public func updateRegister(bank: String, id: Int, valueString: String) async {
        do {
            let stDict = try await rpc("set_register", params: [
                "bank": bank,
                "id": id,
                "value": valueString
            ])
            applyExecutionState(MarsEngineClient.parseState(stDict.dict))
        } catch {
            appendMarsMessage("Register edit error: \(error.localizedDescription)\n")
        }
    }

    // MARK: - Interactive Input & Syscall Dialog Replies

    public func submitInput(requestId: Int, value: String?, cancelled: Bool = false) {
        if inlineInputRequest?.requestId == requestId {
            if !cancelled, let v = value {
                appendRunIO(v + "\n")
            }
            inlineInputRequest = nil
        }
        if popupInputRequest?.requestId == requestId {
            popupInputRequest = nil
        }
        Task {
            _ = try? await rpc("input_response", params: [
                "requestId": requestId,
                "value": value as Any,
                "cancelled": cancelled,
                "buttonIndex": 0
            ])
        }
    }

    public func submitDialog(requestId: Int, value: String? = nil, cancelled: Bool = false, buttonIndex: Int = 0) {
        if activeDialogRequest?.requestId == requestId {
            activeDialogRequest = nil
        }
        Task {
            _ = try? await rpc("input_response", params: [
                "requestId": requestId,
                "value": value as Any,
                "cancelled": cancelled,
                "buttonIndex": buttonIndex
            ])
        }
    }

    // MARK: - Memory Dump

    public func prepareDumpMemory() async {
        do {
            let res = try await rpc("get_dump_info")
            dumpSegments = ((res["segments"] as? [[String: Any]]) ?? []).map { d in
                DumpSegmentInfo(
                    name: (d["name"] as? String) ?? "",
                    baseAddress: (d["baseAddress"] as? Int) ?? 0,
                    highAddress: (d["highAddress"] as? Int) ?? 0
                )
            }
            if let formats = res["formats"] as? [[String: Any]], !formats.isEmpty {
                dumpFormats = formats.map { d in
                    DumpFormatInfo(
                        name: (d["name"] as? String) ?? "",
                        commandDescriptor: (d["commandDescriptor"] as? String) ?? "",
                        description: (d["description"] as? String) ?? "",
                        fileExtension: (d["fileExtension"] as? String) ?? ""
                    )
                }
            }
            showDumpMemorySheet = true
        } catch {
            appendMarsMessage("Dump Memory error: \(error.localizedDescription)\n")
        }
    }

    public func performDumpMemory(segment: DumpSegmentInfo, format: DumpFormatInfo, outputURL: URL) async -> String? {
        do {
            _ = try await rpc("dump_memory", params: [
                "firstAddress": segment.baseAddress,
                "lastAddress": segment.highAddress,
                "formatDescriptor": format.commandDescriptor,
                "outputPath": outputURL.path
            ])
            appendMarsMessage("Dump Memory: saved \(segment.name) (\(format.name)) to \(outputURL.path)\n")
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    // MARK: - Settings Sync

    public func syncBackendSettings() {
        saveEditorDefaults()
        scheduleLiveAnalysis()
        guard backendReady else { return }
        let params: [String: Any] = [
            "extendedAssembler": settings.extendedAssembler,
            "assembleOnOpen": settings.assembleOnOpen,
            "assembleAll": settings.assembleAll,
            "labelWindowVisibility": settings.labelWindowVisibility,
            "displayAddressesInHex": settings.displayAddressesInHex,
            "displayValuesInHex": settings.displayValuesInHex,
            "exceptionHandlerEnabled": settings.exceptionHandlerEnabled,
            "exceptionHandlerPath": settings.exceptionHandlerPath,
            "delayedBranching": settings.delayedBranching,
            "warningsAreErrors": settings.warningsAreErrors,
            "programArguments": settings.programArguments,
            "dataSegmentHighlighting": settings.dataSegmentHighlighting,
            "registersHighlighting": settings.registersHighlighting,
            "startAtMain": settings.startAtMain,
            "popupSyscallInput": settings.popupSyscallInput,
            "selfModifyingCode": settings.selfModifyingCode,
            "memoryConfiguration": settings.memoryConfiguration
        ]
        Task {
            if let res = try? await rpc("update_settings", params: params) {
                if let mm = res["currentMemoryConfig"] as? [String: Any] {
                    let oldId = executionState.memoryMap.id
                    executionState.memoryMap = MarsEngineClient.parseMemoryMap(mm)
                    if oldId != executionState.memoryMap.id {
                        breakpoints.removeAll()
                        selectDataSegmentPreset(.data)
                    }
                }
                if let updatedText = res["textSegment"] as? [[String: Any]] {
                    textSegment = MarsEngineClient.parseTextSegment(updatedText)
                }
                if let updatedLabels = res["labels"] as? [[String: Any]] {
                    labels = MarsEngineClient.parseLabels(updatedLabels)
                }
                if let updatedState = res["state"] as? [String: Any] {
                    applyExecutionState(MarsEngineClient.parseState(updatedState))
                }
            }
        }
    }

    private func applyBackendSettings(_ d: [String: Any]) {
        if let v = d["extendedAssembler"] as? Bool { settings.extendedAssembler = v }
        if let v = d["assembleOnOpen"] as? Bool { settings.assembleOnOpen = v }
        if let v = d["assembleAll"] as? Bool { settings.assembleAll = v }
        if let v = d["labelWindowVisibility"] as? Bool { settings.labelWindowVisibility = v }
        if let v = d["displayAddressesInHex"] as? Bool { settings.displayAddressesInHex = v }
        if let v = d["displayValuesInHex"] as? Bool { settings.displayValuesInHex = v }
        if let v = d["exceptionHandlerEnabled"] as? Bool { settings.exceptionHandlerEnabled = v }
        if let v = d["exceptionHandlerPath"] as? String { settings.exceptionHandlerPath = v }
        if let v = d["delayedBranching"] as? Bool { settings.delayedBranching = v }
        if let v = d["warningsAreErrors"] as? Bool { settings.warningsAreErrors = v }
        if let v = d["programArguments"] as? Bool { settings.programArguments = v }
        if let v = d["dataSegmentHighlighting"] as? Bool { settings.dataSegmentHighlighting = v }
        if let v = d["registersHighlighting"] as? Bool { settings.registersHighlighting = v }
        if let v = d["startAtMain"] as? Bool { settings.startAtMain = v }
        if let v = d["popupSyscallInput"] as? Bool { settings.popupSyscallInput = v }
        if let v = d["selfModifyingCode"] as? Bool { settings.selfModifyingCode = v }
        if let v = d["memoryConfiguration"] as? String, !v.isEmpty { settings.memoryConfiguration = v }
    }

    // MARK: - Native & Classic Tools

    public func syncToolConfiguration() async {
        guard backendReady else { return }
        let cols = max(1, bitmapDisplayWidth / max(1, bitmapUnitWidth))
        let rows = max(1, bitmapDisplayHeight / max(1, bitmapUnitHeight))
        let bitmapWords = min(262_144, cols * rows)
        do {
            let res = try await rpc("configure_tools", params: [
                "statsEnabled": true,
                "mmioDisplayEnabled": mmioConnected,
                "digitalLabEnabled": digitalLabConnected,
                "bitmapEnabled": bitmapConnected,
                "bitmapBase": bitmapBaseAddress,
                "bitmapWords": bitmapWords,
                "bitmapFormat": "rgba_base64",
                "cacheEnabled": cacheConnected,
                "cachePlacement": cachePlacement,
                "cacheReplacement": cacheReplacement,
                "cacheSetSize": cacheSetSize,
                "cacheNumBlocks": cacheNumBlocks,
                "cacheBlockSizeWords": cacheBlockSizeWords,
                "memVisEnabled": memVisConnected,
                "memVisBase": memVisBaseAddress,
                "memVisWords": 256,
                "includeBitmap": bitmapConnected,
                "includeMemVis": memVisConnected
            ])
            applyToolSnapshot(res.dict)
        } catch {}
    }

    public func refreshActiveToolsIfConnected(onlyIfDirty: Bool = false) async {
        guard backendReady else { return }
        guard bitmapConnected || memVisConnected || cacheConnected || mmioConnected || digitalLabConnected || activeNativeTool != nil else { return }
        let cols = max(1, bitmapDisplayWidth / max(1, bitmapUnitWidth))
        let rows = max(1, bitmapDisplayHeight / max(1, bitmapUnitHeight))
        do {
            let res = try await rpc("get_tool_snapshot", params: [
                "includeBitmap": bitmapConnected,
                "bitmapBase": bitmapBaseAddress,
                "bitmapWords": min(262_144, cols * rows),
                "bitmapFormat": "rgba_base64",
                "onlyIfDirty": onlyIfDirty,
                "includeMemVis": memVisConnected
            ])
            applyToolSnapshot(res.dict)
        } catch {}
    }

    private func applyToolSnapshot(_ res: [String: Any]) {
        executionState.telemetry = MarsEngineClient.parseTelemetry(res)
        if let b64 = res["bitmapBase64"] as? String, let rgbaData = Data(base64Encoded: b64) {
            let cols = max(1, bitmapDisplayWidth / max(1, bitmapUnitWidth))
            let rows = max(1, bitmapDisplayHeight / max(1, bitmapUnitHeight))
            let expectedBytes = cols * rows * 4
            if rgbaData.count >= expectedBytes,
               let provider = CGDataProvider(data: rgbaData as CFData) {
                bitmapCGImage = CGImage(
                    width: cols,
                    height: rows,
                    bitsPerComponent: 8,
                    bitsPerPixel: 32,
                    bytesPerRow: cols * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                    provider: provider,
                    decode: nil,
                    shouldInterpolate: false,
                    intent: .defaultIntent
                )
            }
        } else if let px = res["bitmapPixels"] as? [Int] {
            bitmapPixels = px
            let cols = max(1, bitmapDisplayWidth / max(1, bitmapUnitWidth))
            let rows = max(1, bitmapDisplayHeight / max(1, bitmapUnitHeight))
            let total = cols * rows
            var rgba = Data(count: total * 4)
            rgba.withUnsafeMutableBytes { buf in
                let ptr = buf.bindMemory(to: UInt8.self)
                let count = min(total, px.count)
                for i in 0..<count {
                    let v = UInt32(bitPattern: Int32(truncatingIfNeeded: px[i]))
                    let off = i &<< 2
                    ptr[off] = UInt8((v &>> 16) & 0xFF)
                    ptr[off &+ 1] = UInt8((v &>> 8) & 0xFF)
                    ptr[off &+ 2] = UInt8(v & 0xFF)
                    ptr[off &+ 3] = 255
                }
            }
            if let provider = CGDataProvider(data: rgba as CFData) {
                bitmapCGImage = CGImage(
                    width: cols,
                    height: rows,
                    bitsPerComponent: 8,
                    bitsPerPixel: 32,
                    bytesPerRow: cols * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                    provider: provider,
                    decode: nil,
                    shouldInterpolate: false,
                    intent: .defaultIntent
                )
            }
        }
        if let counts = res["memVisCounts"] as? [Int] {
            memVisCounts = counts
        }
        if let txt = res["mmioDisplayText"] as? String, mmioConnected {
            mmioDisplayText = txt
        }
    }

    public func sendMMIOKey(_ charCode: Int) {
        Task {
            _ = try? await rpc("mmio_key_press", params: ["charCode": charCode])
        }
    }

    public func pressDigitalLabKey(_ keyIndex: Int) {
        Task {
            _ = try? await rpc("digital_lab_key", params: ["keyIndex": keyIndex])
        }
    }

    public func resetToolsTelemetry() {
        mmioDisplayText = ""
        memVisCounts = Array(repeating: 0, count: 256)
        Task {
            _ = try? await rpc("reset_tools")
            await refreshActiveToolsIfConnected()
        }
    }

    public func launchClassicTool(_ className: String) {
        Task {
            do {
                _ = try await rpc("launch_classic_tool", params: ["className": className])
            } catch {
                appendMarsMessage("Could not launch classic tool \(className): \(error.localizedDescription)\n")
            }
        }
    }

    public func loadHelpHTML(filename: String) async -> String {
        do {
            let res = try await rpc("get_help_html", params: ["filename": filename])
            return (res["content"] as? String) ?? ""
        } catch {
            return "<html><body><p>Could not load \(filename): \(error.localizedDescription)</p></body></html>"
        }
    }

    // MARK: - Navigation Helpers

    public func jumpToError(_ err: AssemblerErrorItem) {
        mode = .edit
        if !err.filename.isEmpty {
            let url = URL(fileURLWithPath: err.filename)
            if let existing = documents.first(where: { $0.fileURL?.path == url.path }) {
                activeDocumentId = existing.id
                existing.jumpTo(line: err.line)
                return
            } else if FileManager.default.fileExists(atPath: err.filename) {
                openFile(url: url)
                activeDocument?.jumpTo(line: err.line)
                return
            }
        }
        activeDocument?.jumpTo(line: err.line)
    }

    public func jumpToLabel(_ label: LabelSymbol) {
        mode = .execute
        if label.isData {
            jumpToMemoryAddress(label.address)
        } else {
            scrollToTextAddress(label.address)
        }
    }

    public func appendMarsMessage(_ text: String) {
        marsMessages.append(text)
        if marsMessages.count > 250_000 {
            marsMessages = String(marsMessages.suffix(200_000))
        }
    }

    public func appendRunIO(_ text: String) {
        runIOOutput.append(text)
    }

    private func applyExecutionState(_ state: ExecutionStateSnapshot) {
        executionState = state
        if settings.dataSegmentHighlighting, let written = state.lastWrittenDataAddress {
            let aligned = written & ~3
            highlightedDataAddress = aligned
            // Auto-page Data Segment to keep newly written cell visible just like MARS!
            let windowEnd = dataSegmentBaseAddress &+ (128 * 4)
            if aligned < dataSegmentBaseAddress || aligned >= windowEnd {
                dataSegmentBaseAddress = aligned & ~0x1F
            }
        }
    }

    // MARK: - Persistence

    private func saveEditorDefaults() {
        let ud = UserDefaults.standard
        ud.set(settings.editorFontFamily, forKey: "mars.editorFontFamily")
        ud.set(settings.editorFontSize, forKey: "mars.editorFontSize")
        ud.set(settings.editorTabSize, forKey: "mars.editorTabSize")
        ud.set(settings.showLineNumbers, forKey: "mars.showLineNumbers")
        ud.set(settings.highlightCurrentLine, forKey: "mars.highlightCurrentLine")
        ud.set(settings.autoIndent, forKey: "mars.autoIndent")
        ud.set(settings.popupInstructionGuidance, forKey: "mars.popupInstructionGuidance")
        ud.set(settings.popupPrefixLength, forKey: "mars.popupPrefixLength")
        ud.set(settings.uiScale, forKey: "mars.uiScale")
        ud.set(settings.suggestionMode.rawValue, forKey: "mars.suggestionMode")
        ud.set(settings.autoSaveEnabled, forKey: "mars.autoSaveEnabled")
        ud.set(settings.themeId, forKey: "mars.themeId")
        ud.set(settings.cursorStyle.rawValue, forKey: "mars.cursorStyle")
        ud.set(settings.cursorBlinkMode.rawValue, forKey: "mars.cursorBlinkMode")
        ud.set(settings.typingEffectsEnabled, forKey: "mars.typingEffectsEnabled")
        ud.set(settings.smoothCursorEnabled, forKey: "mars.smoothCursorEnabled")
        ud.set(settings.cursorTrailEnabled, forKey: "mars.cursorTrailEnabled")
        ud.set(settings.keystrokeGlowEnabled, forKey: "mars.keystrokeGlowEnabled")
        ud.set(settings.activeLineGlowEnabled, forKey: "mars.activeLineGlowEnabled")
    }

    private func loadEditorDefaults() {
        let ud = UserDefaults.standard
        if let fam = ud.string(forKey: "mars.editorFontFamily"), !fam.isEmpty {
            settings.editorFontFamily = fam
        }
        if ud.object(forKey: "mars.editorFontSize") != nil {
            settings.editorFontSize = ud.double(forKey: "mars.editorFontSize")
            settings.editorTabSize = max(1, ud.integer(forKey: "mars.editorTabSize"))
            settings.showLineNumbers = ud.bool(forKey: "mars.showLineNumbers")
            settings.highlightCurrentLine = ud.bool(forKey: "mars.highlightCurrentLine")
            settings.autoIndent = ud.bool(forKey: "mars.autoIndent")
            settings.popupInstructionGuidance = ud.bool(forKey: "mars.popupInstructionGuidance")
            settings.popupPrefixLength = max(1, ud.integer(forKey: "mars.popupPrefixLength"))
        }
        if ud.object(forKey: "mars.uiScale") != nil {
            let s = ud.double(forKey: "mars.uiScale")
            if s >= 0.85 && s <= 1.50 { settings.uiScale = s }
        }
        if let sm = ud.string(forKey: "mars.suggestionMode"), let mode = MipsSuggestionMode(rawValue: sm) {
            settings.suggestionMode = mode
        }
        if ud.object(forKey: "mars.autoSaveEnabled") != nil {
            settings.autoSaveEnabled = ud.bool(forKey: "mars.autoSaveEnabled")
        }
        if let tid = ud.string(forKey: "mars.themeId") {
            settings.themeId = tid
        }
        if let cs = ud.string(forKey: "mars.cursorStyle"), let style = MarsCursorStyle(rawValue: cs) {
            settings.cursorStyle = style
        }
        if let bm = ud.string(forKey: "mars.cursorBlinkMode"), let mode = MarsCursorBlinkMode(rawValue: bm) {
            settings.cursorBlinkMode = mode
        }
        if ud.object(forKey: "mars.typingEffectsEnabled") != nil {
            settings.typingEffectsEnabled = ud.bool(forKey: "mars.typingEffectsEnabled")
            settings.smoothCursorEnabled = ud.bool(forKey: "mars.smoothCursorEnabled")
            settings.cursorTrailEnabled = ud.bool(forKey: "mars.cursorTrailEnabled")
            settings.keystrokeGlowEnabled = ud.bool(forKey: "mars.keystrokeGlowEnabled")
            settings.activeLineGlowEnabled = ud.bool(forKey: "mars.activeLineGlowEnabled")
        }
    }

    private func recordRecentFile(_ url: URL) {
        recentFileURLs.removeAll(where: { $0 == url })
        recentFileURLs.insert(url, at: 0)
        if recentFileURLs.count > 12 { recentFileURLs = Array(recentFileURLs.prefix(12)) }
        UserDefaults.standard.set(recentFileURLs.map(\.path), forKey: "mars.recentFiles")
    }

    private func loadRecentFiles() {
        let paths = UserDefaults.standard.stringArray(forKey: "mars.recentFiles") ?? []
        recentFileURLs = paths.map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
    }
}
