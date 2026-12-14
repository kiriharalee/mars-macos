import Foundation
import SwiftUI
import AppKit
import QuartzCore
import UniformTypeIdentifiers

// MARK: - Editor Command Notifications

public extension Notification.Name {
    static let marsToggleComment = Notification.Name("edu.mars.mips.toggleComment")
    static let marsIndentSelection = Notification.Name("edu.mars.mips.indentSelection")
    static let marsOutdentSelection = Notification.Name("edu.mars.mips.outdentSelection")
}

// MARK: - Quick Fix & Source Breakpoint Models

public struct PendingQuickFixRequest: Equatable, Sendable {
    public let token: Int
    public let diagnostic: MipsLiveDiagnostic

    public init(token: Int, diagnostic: MipsLiveDiagnostic) {
        self.token = token
        self.diagnostic = diagnostic
    }
}

public struct SourceBreakpointKey: Hashable, Sendable {
    public let fileKey: String
    public let line: Int

    public init(fileKey: String, line: Int) {
        self.fileKey = fileKey
        self.line = line
    }
}

public struct MarsThemeImportError: LocalizedError, Equatable, Sendable {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }

    public var errorDescription: String? { message }
}

@MainActor
@Observable
public final class MarsWorkspace {
    public static let shared = MarsWorkspace()

    // MARK: - Engine
    private let engine = MarsEngineClient()
    public var backendReady: Bool = false
    public var backendVersion: String = "4.5"
    public var backendError: String? = nil

    // MARK: - Layout & Modes
    public var mode: WorkspaceMode = .edit {
        didSet {
            guard mode != oldValue else { return }
            if mode == .edit, activeBeginnerTip?.isExecuteTip == true {
                activeBeginnerTip = nil
            } else if mode == .execute, activeBeginnerTip?.isEditorTip == true {
                activeBeginnerTip = nil
            }
        }
    }
    public var showInspector: Bool = true {
        didSet {
            guard !isRestoringSession else { return }
            UserDefaults.standard.set(showInspector, forKey: Self.udShowInspectorKey)
        }
    }
    public var showConsole: Bool = true {
        didSet {
            guard !isRestoringSession else { return }
            UserDefaults.standard.set(showConsole, forKey: Self.udShowConsoleKey)
        }
    }
    public var activeConsoleTab: ConsoleTab = .messages
    public var activeRegisterBank: RegisterBankTab = .registers
    public var showFindBar: Bool = false
    public var findQuery: String = ""
    public var replaceQuery: String = ""
    public var findCaseSensitive: Bool = false
    public var findTriggerToken: Int = 0
    public var findFocusToken: Int = 0
    public var helpFindFocusToken: Int = 0
    public var findDirectionForward: Bool = true
    public var replaceTriggerToken: Int = 0
    public var replaceAllTriggerToken: Int = 0
    public var formatTriggerToken: Int = 0
    public var formatStatusText: String = ""
    public var recentlyFormatted: Bool = false

    // MARK: - Sheets, Popovers & Windows
    public var showDumpMemorySheet: Bool = false
    public var showAboutSheet: Bool = false
    public var showGoToLineSheet: Bool = false
    public var showTemplateSheet: Bool = false
    public var showOnboardingTour: Bool = false
    public var onboardingStep: Int = 0 {
        didSet { tourInstruction = 0 }
    }
    var tourInstruction = 0

    public var beginnerTipsEnabled: Bool = true
    public var activeBeginnerTip: MarsBeginnerTip? = nil
    public var activeBeginnerTipShowIndex: Int = 1
    public var showSpeedPopover: Bool = false
    public var showScalePopover: Bool = false
    public var showThemeFXPopover: Bool = false
    public var activeNativeTool: NativeToolKind? = nil
    public var isToolsWindowOpen: Bool = false
    public var requestedSettingsTab: String? = nil

    // MARK: - Theme Studio & Custom Theme Store
    public var themeStore: MarsThemeStore = MarsThemeStore()
    public var activeThemeRevision: Int = 0

    // MARK: - Documents & Workspace Folder
    public var documents: [MarsDocument] = []
    public var activeDocumentId: UUID? = nil
    public var workspaceFolderURL: URL? = nil
    private(set) var folderRevealRequest = 0
    public var workspaceFiles: [URL] = []
    public var recentFileURLs: [URL] = []
    public var autoSaveStatusText: String = ""
    public var scratchPathToDocumentId: [String: UUID] = [:]

    // MARK: - Smart IDE Live Diagnostics & Quick Fixes
    public var liveDiagnostics: [MipsLiveDiagnostic] = []
    public var liveDiagnosticCounts: (errors: Int, warnings: Int, hints: Int) = (0, 0, 0)
    public var pendingQuickFix: PendingQuickFixRequest? = nil

    // MARK: - Assembly & Execution State
    public var textSegment: [TextSegmentRow] = []
    public var labels: [LabelSymbol] = []
    public var errors: [AssemblerErrorItem] = []
    public var breakpoints: Set<Int> = []
    public var sourceBreakpoints: Set<SourceBreakpointKey> = []
    public var breakpointsEnabled: Bool = true
    public var programArgumentsText: String = ""
    public var runSpeedIndex: Int = MarsRunSpeed.maxIndex
    public var isTerminated: Bool = false
    public var isSimulatorCommandInFlight: Bool = false
    public var isStepping: Bool = false
    public var requestedTextScrollAddress: Int? = nil
    public var requestedTextScrollToken: Int = 0
    public var assembledDocumentId: UUID? = nil

    public var executionState: ExecutionStateSnapshot = ExecutionStateSnapshot()
    public var statusHeadline: String = "Ready"
    public var statusBadgeColor: Color = .secondary

    // MARK: - Data Segment Inspector State
    public var dataSegmentPreset: DataSegmentPreset = .data
    public var dataSegmentBaseAddress: Int = 0x10010000
    public var dataSegmentWords: [MemoryWord] = []
    public var dataSegmentAscii: Bool = false
    public var selectedDataAddress: Int? = nil
    public var changedDataAddresses: Set<Int> = []

    // MARK: - Structured Console Logs (O(1) Amortized Trimming & On-Demand String Mirrors)
    public var marsMessageEntries: [ConsoleEntry] = []
    public var runIOEntries: [ConsoleEntry] = []
    public var marsMessagesRevision: Int = 0
    public var runIORevision: Int = 0
    public var inlineInputRequest: PendingInputRequest? = nil
    public var popupInputRequest: PendingInputRequest? = nil
    public var activeDialogRequest: PendingDialogRequest? = nil

    public var marsMessages: String {
        marsMessageEntries.map(\.text).joined()
    }

    public var runIOOutput: String {
        runIOEntries.map(\.text).joined()
    }

    // MARK: - Metadata & Reference Docs
    public var settings: MarsSettingsModel = MarsSettingsModel()
    public var memoryConfigurations: [MemoryConfigInfo] = []
    public var dumpSegments: [DumpSegmentInfo] = []
    public var dumpFormats: [DumpFormatInfo] = []
    public var basicInstructions: [InstructionDoc] = []
    public var extendedInstructions: [InstructionDoc] = []
    public var directives: [DirectiveDoc] = []
    public var classicTools: [ClassicToolInfo] = []

    // MARK: - Native Tool Live State
    public var bitmapPixels: [Int] = []
    public var bitmapCGImage: CGImage? = nil
    public var bitmapBaseAddress: Int = 0x10008000
    public var bitmapUnitWidth: Int = 8
    public var bitmapUnitHeight: Int = 8
    public var bitmapDisplayWidth: Int = 512
    public var bitmapDisplayHeight: Int = 512
    public var bitmapConnected: Bool = false
    public var bitmapMemoryWarning: String? = nil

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

    // MARK: - Private Runtime & Bookkeeping State
    private var eventTask: Task<Void, Never>?
    private var autoSaveTasks: [UUID: Task<Void, Never>] = [:]
    private var autoSaveBadgeClearTask: Task<Void, Never>?
    private var formatBadgeClearTask: Task<Void, Never>?
    private var liveAnalysisTask: Task<Void, Never>?
    private var periodicRefreshTask: Task<Void, Never>?
    private var analysisGeneration: Int = 0
    private var quickFixTokenCounter: Int = 0
    private var cachedBasicOpcodes: Set<String> = []
    private var cachedAllOpcodes: Set<String> = []
    private var pendingRunIOBuffer: String = ""
    private var runIOFlushTask: Task<Void, Never>?
    private var lastTickRefreshTime: CFTimeInterval = 0
    private var pendingAssembleOnReady: Bool = false
    private var untitledCounter: Int = 1
    private var scratchDirsByDocumentId: [UUID: URL] = [:]
    private var assembledContentSnapshot: String? = nil
    private var isShuttingDown: Bool = false
    private var isRestoringSession: Bool = false
    private var isAutomatedQARun: Bool = false
    private var beginnerTipsTracker = MarsBeginnerTipsTracker()
    private var sawMissingJavaMessage: Bool = false
    private var highestSeenRunId: Int = 0
    private var minimumAcceptedRunId: Int = 0
    private var lastCompletedRunId: Int = 0
    private var stoppedRequestIds: Set<Int> = []
    private var marsMessagesUTF8Bytes: Int = 0
    private var runIOUTF8Bytes: Int = 0
    private var lastAnalyzedSuggestionMode: MipsSuggestionMode = .smart
    private var lastAnalyzedExtendedAssembler: Bool = true
    private var mmioKeyQueue: [Int] = []
    private var mmioKeyTask: Task<Void, Never>?

    // MARK: - Persistence Keys & Caps
    private static let udThemeStoreKey = "mars.themeStoreJSON"
    private static let udSessionOpenFilesKey = "mars.session.openFiles"
    private static let udSessionActiveFileKey = "mars.session.activeFile"
    private static let udSessionWorkspaceFolderKey = "mars.session.workspaceFolder"
    private static let udShowInspectorKey = "mars.ui.showInspector"
    private static let udShowConsoleKey = "mars.ui.showConsole"
    private static let udRunSpeedIndexKey = "mars.runSpeedIndex"
    private static let udBeginnerTipsEnabledKey = "mars.tips.enabled"
    private static let udBeginnerTipsCountsKey = "mars.tips.shownCounts"
    private static let maxConsoleEntries = 2_000
    private static let maxConsoleChars = 250_000
    private static let trimmedConsoleChars = 200_000
    private static let maxMMIODisplayChars = 65_536

    // MARK: - Computed Properties

    public var activeDocument: MarsDocument? {
        documents.first(where: { $0.id == activeDocumentId })
    }

    public var allThemes: [MarsTheme] {
        themeStore.allThemes
    }

    public var builtInThemes: [MarsTheme] {
        MarsTheme.builtIn.map { themeStore.resolved(id: $0.id) }
    }

    public var customThemes: [MarsTheme] {
        themeStore.customThemes
    }

    public var activeTheme: MarsTheme {
        themeStore.resolved(id: settings.themeId)
    }

    public var uiScale: CGFloat {
        CGFloat(max(0.85, min(1.50, settings.uiScale)))
    }

    public var uiScalePercentText: String {
        "\(Int((settings.uiScale * 100.0).rounded()))%"
    }

    public var canRunOrStep: Bool {
        executionState.assembled && !executionState.running && !isTerminated && !isSimulatorCommandInFlight
    }

    public var hasPendingStop: Bool {
        executionState.running || isStepping || inlineInputRequest != nil || popupInputRequest != nil || activeDialogRequest != nil
    }

    public var isAssembledSourceStale: Bool {
        guard executionState.assembled, let assembledId = assembledDocumentId else { return false }
        guard let doc = documents.first(where: { $0.id == assembledId }) else { return true }
        return doc.content != assembledContentSnapshot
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
        saveEditorPreferences(rerunLiveAnalysis: false)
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

    // MARK: - Canonical URL Helpers

    public static func canonicalURL(_ url: URL) -> URL {
        url.standardizedFileURL.resolvingSymlinksInPath()
    }

    public static func isSameFile(_ a: URL, _ b: URL) -> Bool {
        let ca = canonicalURL(a)
        let cb = canonicalURL(b)
        if ca == cb { return true }
        if let ra = try? ca.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier as? NSObject,
           let rb = try? cb.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier as? NSObject {
            return ra.isEqual(rb)
        }
        return ca.path == cb.path
    }

    private static func fileModificationDate(_ url: URL) -> Date? {
        MarsDocument.fileModificationDate(url)
    }

    private static func readFileString(from url: URL) throws -> String {
        try MarsDocument.readFileString(from: url)
    }

    // MARK: - Initialization

    private init() {
        isRestoringSession = true
        loadSavedSettings()
        loadRecentFiles()

        let isAutomatedQA: Bool = {
            #if DEBUG || MARS_QA_BUILD
            return ProcessInfo.processInfo.environment["MARS_QA_SHOTS"] != nil
                || CommandLine.arguments.contains("--qa-screenshots")
            #else
            return false
            #endif
        }()

        isAutomatedQARun = isAutomatedQA
        loadBeginnerTipsState()

        if !isAutomatedQA {
            restoreSessionState()
        }

        if documents.isEmpty {
            let starter = MipsTemplate.all[0]
            let doc = MarsDocument(
                title: starter.filename,
                fileURL: nil,
                content: starter.code,
                isDirty: false,
                isStarter: true
            )
            documents = [doc]
            activeDocumentId = doc.id
        }

        if !isAutomatedQA {
            openCommandLinePaths()
        }

        isRestoringSession = false

        if !isAutomatedQA && !UserDefaults.standard.bool(forKey: "mars.hasCompletedOnboarding") {
            showOnboardingTour = true
        } else if !isAutomatedQA {
            presentContextualBeginnerTipForCurrentState()
        }

        lastAnalyzedSuggestionMode = settings.suggestionMode
        lastAnalyzedExtendedAssembler = settings.extendedAssembler
        bootBackend()
    }

    private func openCommandLinePaths() {
        let args = Array(CommandLine.arguments.dropFirst())
        let valueTakingFlags: Set<String> = [
            "--qa-screenshots",
            "-NSDocumentRevisionsDebugMode",
            "-AppleLanguages",
            "-AppleLocale"
        ]
        var skipNext = false
        var urlsToOpen: [URL] = []
        let fm = FileManager.default

        for arg in args {
            if skipNext {
                skipNext = false
                continue
            }
            if arg.hasPrefix("-") {
                if valueTakingFlags.contains(arg) {
                    skipNext = true
                }
                continue
            }
            let expanded = (arg as NSString).expandingTildeInPath
            let url = URL(fileURLWithPath: expanded)
            if fm.fileExists(atPath: url.path) {
                urlsToOpen.append(url)
            }
        }

        if !urlsToOpen.isEmpty {
            handleDroppedURLs(urlsToOpen)
        }
    }

    public var beginnerTipsMaxShows: Int {
        beginnerTipsTracker.maxShowsPerTip
    }

    private func loadBeginnerTipsState() {
        let ud = UserDefaults.standard
        let enabled = ud.object(forKey: Self.udBeginnerTipsEnabledKey) == nil
            ? true
            : ud.bool(forKey: Self.udBeginnerTipsEnabledKey)
        var counts: [String: Int] = [:]
        if let raw = ud.dictionary(forKey: Self.udBeginnerTipsCountsKey) {
            for (k, v) in raw {
                if let n = v as? Int {
                    counts[k] = n
                } else if let n = v as? NSNumber {
                    counts[k] = n.intValue
                }
            }
        }
        beginnerTipsTracker = MarsBeginnerTipsTracker(isEnabled: enabled, shownCounts: counts)
        beginnerTipsEnabled = beginnerTipsTracker.isEnabled
    }

    private func saveBeginnerTipsState() {
        let ud = UserDefaults.standard
        ud.set(beginnerTipsTracker.isEnabled, forKey: Self.udBeginnerTipsEnabledKey)
        ud.set(beginnerTipsTracker.shownCounts, forKey: Self.udBeginnerTipsCountsKey)
    }

    public func triggerBeginnerTip(_ tip: MarsBeginnerTip) {
        guard !isAutomatedQARun, !showOnboardingTour, beginnerTipsTracker.isEnabled else { return }
        if activeBeginnerTip == tip { return }
        guard let showIdx = beginnerTipsTracker.recordTrigger(for: tip) else { return }
        activeBeginnerTip = tip
        activeBeginnerTipShowIndex = showIdx
        saveBeginnerTipsState()
    }

    public func presentContextualBeginnerTipForCurrentState() {
        guard !isAutomatedQARun, !showOnboardingTour, beginnerTipsTracker.isEnabled else { return }
        switch mode {
        case .edit:
            triggerBeginnerTip(.editorBasics)
        case .execute:
            if isTerminated {
                triggerBeginnerTip(.afterProgramRun)
            } else if executionState.assembled && !executionState.running {
                triggerBeginnerTip(.readyToRun)
            }
        }
    }

    public func dismissActiveBeginnerTip() {
        activeBeginnerTip = nil
    }

    public func disableBeginnerTips() {
        beginnerTipsTracker.disableAll()
        beginnerTipsEnabled = false
        activeBeginnerTip = nil
        saveBeginnerTipsState()
    }

    public func setBeginnerTipsEnabled(_ enabled: Bool) {
        beginnerTipsTracker.setEnabled(enabled, resetIfExhausted: true)
        beginnerTipsEnabled = enabled
        saveBeginnerTipsState()
        if enabled {
            presentContextualBeginnerTipForCurrentState()
        } else {
            activeBeginnerTip = nil
        }
    }

    // The toolbar, Run menu and function keys share one destination. Practicing in
    // the tour must never save a document or change the user's simulator state.
    enum ProgramAction { case assemble, run, step, backstep, reset }

    func canPerform(_ action: ProgramAction) -> Bool {
        if showOnboardingTour {
            switch action {
            case .assemble: return true
            case .run: return onboardingStep == 1
            case .step: return onboardingStep == 1 && tourInstruction < MipsTemplate.tourInstructionCount
            case .backstep: return onboardingStep == 1 && tourInstruction > 0
            case .reset: return onboardingStep != 0
            }
        }
        switch action {
        case .assemble: return backendReady && activeDocument != nil && !executionState.running && !isSimulatorCommandInFlight
        case .run, .step: return canRunOrStep
        case .backstep: return executionState.canBackstep && canPerform(.reset)
        case .reset: return executionState.assembled && !executionState.running && !isSimulatorCommandInFlight
        }
    }

    @discardableResult
    func perform(_ action: ProgramAction) -> Bool {
        guard canPerform(action) else { return false }
        if showOnboardingTour {
            switch action {
            case .assemble, .reset: onboardingStep = 1
            case .run: onboardingStep = 2
            case .step: tourInstruction += 1
            case .backstep: tourInstruction -= 1
            }
        } else {
            Task {
                switch action {
                case .assemble: await assembleActiveDocument()
                case .run: await runProgram()
                case .step: await stepForward()
                case .backstep: await stepBackward()
                case .reset: await resetSimulator()
                }
            }
        }
        return true
    }

    public func completeOnboarding() {
        showOnboardingTour = false
        UserDefaults.standard.set(true, forKey: "mars.hasCompletedOnboarding")
        presentContextualBeginnerTipForCurrentState()
    }

    public func startOnboardingTour() {
        activeBeginnerTip = nil
        onboardingStep = 0
        showOnboardingTour = true
    }

    public func restartTutorialAndResetTips() {
        UserDefaults.standard.set(false, forKey: "mars.hasCompletedOnboarding")
        beginnerTipsTracker.resetAllAndEnable()
        beginnerTipsEnabled = true
        activeBeginnerTip = nil
        saveBeginnerTipsState()
        onboardingStep = 0
        showOnboardingTour = true
    }

    // MARK: - Theme Studio & Custom Theme Store Actions

    public func selectTheme(id: String) {
        let resolved = themeStore.resolved(id: id)
        settings.themeId = resolved.id
        activeThemeRevision &+= 1
        saveEditorPreferences(rerunLiveAnalysis: false)
    }

    public func updateThemeColor(themeId: String, role: MarsThemeColorRole, hex: UInt32) {
        var updated = themeStore.resolved(id: themeId)
        updated.setHex(hex, for: role)
        themeStore.upsert(updated)
        activeThemeRevision &+= 1
        saveEditorPreferences(rerunLiveAnalysis: false)
    }

    public func updateCustomThemeMetadata(themeId: String, name: String, tagline: String, trim: Bool = true) {
        guard var existing = themeStore.customThemes.first(where: { $0.id == themeId }) else { return }
        let finalName = trim ? name.trimmingCharacters(in: .whitespacesAndNewlines) : name
        let finalTagline = trim ? tagline.trimmingCharacters(in: .whitespacesAndNewlines) : tagline
        existing.name = finalName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? existing.name : finalName
        existing.tagline = finalTagline
        themeStore.upsert(existing)
        activeThemeRevision &+= 1
        saveEditorPreferences(rerunLiveAnalysis: false)
    }

    @discardableResult
    public func createCustomTheme(from baseId: String? = nil, name: String) -> MarsTheme {
        let base = themeStore.resolved(id: baseId ?? settings.themeId)
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "\(base.name) Custom" : trimmed
        let created = base.duplicatedAsCustom(name: finalName)
        themeStore.upsert(created)
        settings.themeId = created.id
        activeThemeRevision &+= 1
        saveEditorPreferences(rerunLiveAnalysis: false)
        return created
    }

    public func deleteCustomTheme(id: String) {
        themeStore.deleteCustomTheme(id: id)
        if settings.themeId == id {
            settings.themeId = MarsTheme.builtIn[0].id
        }
        activeThemeRevision &+= 1
        saveEditorPreferences(rerunLiveAnalysis: false)
    }

    public func resetBuiltInTheme(id: String) {
        themeStore.resetBuiltInOverride(id: id)
        activeThemeRevision &+= 1
        saveEditorPreferences(rerunLiveAnalysis: false)
    }

    public func isBuiltInThemeModified(_ id: String) -> Bool {
        themeStore.isBuiltInOverridden(id)
    }

    public func exportThemeJSON(id: String) -> String? {
        let theme = themeStore.resolved(id: id)
        return try? MarsThemeStore.encodeThemeJSON(theme)
    }

    public func importCustomThemeJSON(_ json: String) -> Result<MarsTheme, MarsThemeImportError> {
        do {
            var decoded = try MarsThemeStore.decodeThemeJSON(json)
            let trimmedName = decoded.name.trimmingCharacters(in: .whitespacesAndNewlines)
            decoded.name = trimmedName.isEmpty ? "Imported Theme" : trimmedName
            decoded.isCustom = true
            let idConflict = themeStore.isBuiltIn(decoded.id)
                || themeStore.customThemes.contains(where: { $0.id == decoded.id })
                || decoded.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if idConflict {
                decoded.id = "custom_\(UUID().uuidString.lowercased().prefix(12))"
            }
            themeStore.upsert(decoded)
            settings.themeId = decoded.id
            activeThemeRevision &+= 1
            saveEditorPreferences(rerunLiveAnalysis: false)
            return .success(decoded)
        } catch {
            return .failure(MarsThemeImportError(error.localizedDescription))
        }
    }

    // MARK: - Backend Lifecycle

    public func bootBackend() {
        isShuttingDown = false
        sawMissingJavaMessage = false
        backendError = nil
        highestSeenRunId = 0
        minimumAcceptedRunId = 0
        lastCompletedRunId = 0
        isSimulatorCommandInFlight = false
        isStepping = false
        executionState.running = false
        inlineInputRequest = nil
        popupInputRequest = nil
        activeDialogRequest = nil
        stoppedRequestIds.removeAll()
        eventTask?.cancel()
        eventTask = Task { [weak self] in
            guard let self else { return }
            do {
                let stream = try await self.engine.start()
                for await event in stream {
                    await self.handleBackendEvent(event)
                }
            } catch {
                self.backendReady = false
                self.executionState.running = false
                self.backendError = error.localizedDescription
                self.appendMarsMessage("Backend startup error: \(error.localizedDescription)\n", kind: .stderr)
            }
        }
    }

    private func rpc(_ method: String, params: [String: Any] = [:]) async throws -> SendableJSON {
        try await engine.call(method, params: SendableJSON(params))
    }

    public func shutdown() {
        isShuttingDown = true
        saveSessionState()
        saveEditorPreferences(rerunLiveAnalysis: false)
        cancelAllBackgroundTasks()
        cleanupAllScratchDirectories()
        Task {
            await engine.stopProcess()
        }
    }

    public func terminateBackendSynchronouslyForAppExit() {
        isShuttingDown = true
        saveSessionState()
        saveEditorPreferences(rerunLiveAnalysis: false)
        cancelAllBackgroundTasks()
        cleanupAllScratchDirectories()
        engine.terminateImmediatelyForAppExit()
    }

    private func cancelAllBackgroundTasks() {
        eventTask?.cancel()
        eventTask = nil
        for (_, task) in autoSaveTasks {
            task.cancel()
        }
        autoSaveTasks.removeAll()
        autoSaveBadgeClearTask?.cancel()
        autoSaveBadgeClearTask = nil
        formatBadgeClearTask?.cancel()
        formatBadgeClearTask = nil
        liveAnalysisTask?.cancel()
        liveAnalysisTask = nil
        runIOFlushTask?.cancel()
        runIOFlushTask = nil
        periodicRefreshTask?.cancel()
        periodicRefreshTask = nil
        mmioKeyTask?.cancel()
        mmioKeyTask = nil
        mmioKeyQueue.removeAll()
    }

    private func cleanupScratchDirectory(for docId: UUID) {
        if let dir = scratchDirsByDocumentId.removeValue(forKey: docId) {
            try? FileManager.default.removeItem(at: dir)
        }
        scratchPathToDocumentId = scratchPathToDocumentId.filter { $0.value != docId }
    }

    private func cleanupAllScratchDirectories() {
        let fm = FileManager.default
        for (_, dir) in scratchDirsByDocumentId {
            try? fm.removeItem(at: dir)
        }
        scratchDirsByDocumentId.removeAll()
        scratchPathToDocumentId.removeAll()
    }

    // MARK: - Run I/O Coalescing & Event Dispatch

    private func flushPendingRunIO() {
        runIOFlushTask?.cancel()
        runIOFlushTask = nil
        guard !pendingRunIOBuffer.isEmpty else { return }
        let chunk = pendingRunIOBuffer
        pendingRunIOBuffer.removeAll(keepingCapacity: true)
        appendRunIO(chunk, kind: .stdout)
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
        case .clearRunIO:
            clearRunIO()
        case .marsMessage(let text):
            let kind: ConsoleLineKind = text.localizedCaseInsensitiveContains("error") ? .stderr : .info
            appendMarsMessage(text, kind: kind)
        case .stateTick(let state, let updatedText, let runId):
            if let rid = runId, (rid < minimumAcceptedRunId || rid <= lastCompletedRunId) {
                return
            }
            // Ignore stale ticks after execution has stopped or been reset
            guard executionState.running else { return }
            applyExecutionState(state)
            if let updatedText {
                self.textSegment = updatedText
            }
            let now = CACurrentMediaTime()
            if periodicRefreshTask == nil && now - lastTickRefreshTime >= 0.033 {
                lastTickRefreshTime = now
                periodicRefreshTask = Task { [weak self] in
                    guard let self else { return }
                    defer { self.periodicRefreshTask = nil }
                    await self.refreshDataSegment()
                    await self.refreshActiveToolsIfConnected(onlyIfDirty: true)
                }
            }
        case .runProgress(let totalInstructions, let runId):
            if let rid = runId, (rid < minimumAcceptedRunId || rid <= lastCompletedRunId) {
                return
            }
            guard executionState.running else { return }
            executionState.telemetry.totalInstructions = totalInstructions
        case .runFinished(let done, let reason, let errorMsg, let state, let updatedText, let exitCode, let runId):
            if let rid = runId {
                if rid < minimumAcceptedRunId || rid <= lastCompletedRunId {
                    return
                }
                lastCompletedRunId = max(lastCompletedRunId, rid)
                highestSeenRunId = max(highestSeenRunId, rid)
            }
            inlineInputRequest = nil
            popupInputRequest = nil
            activeDialogRequest = nil
            flushPendingRunIO()
            applyExecutionState(state)
            if let updatedText {
                self.textSegment = updatedText
            }
            if let errorMsg, !errorMsg.isEmpty {
                appendMarsMessage(errorMsg + "\n", kind: .stderr)
                activeConsoleTab = .messages
                showConsole = true
            }
            applyTerminationReason(reason: reason, done: done, exitCode: exitCode)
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
        case .mmioDisplay(let text, let clear):
            if clear {
                mmioDisplayText = ""
            }
            if !text.isEmpty {
                mmioDisplayText.append(text)
                clampMMIODisplayText()
            }
        case .terminated(let status):
            backendReady = false
            executionState.running = false
            isStepping = false
            inlineInputRequest = nil
            popupInputRequest = nil
            activeDialogRequest = nil
            isSimulatorCommandInFlight = false
            periodicRefreshTask?.cancel()
            periodicRefreshTask = nil

            if !isShuttingDown {
                if sawMissingJavaMessage {
                    backendError = "Java Runtime (JRE 8+) could not be located on this Mac. Install a Java Runtime (e.g., OpenJDK 17 or 21) and restart MARS."
                } else if status == 0 {
                    backendError = "MARS backend exited unexpectedly."
                } else {
                    backendError = "MARS backend exited unexpectedly (code \(status))."
                }
                statusHeadline = "Engine Offline"
                statusBadgeColor = .red
            }
        }
    }

    private func applyTerminationReason(reason: String, done: Bool, exitCode: Int?) {
        switch reason {
        case "CLIFF_TERMINATION":
            isTerminated = true
            appendRunIO("\n-- program is finished running (dropped off bottom) --\n", kind: .systemBanner)
            statusHeadline = "Finished"
            statusBadgeColor = .green
            triggerBeginnerTip(.cliffTermination)
        case "NORMAL_TERMINATION":
            isTerminated = true
            if let code = exitCode, code != 0 {
                appendRunIO("\n-- program is finished running (exit code \(code)) --\n", kind: .systemBanner)
                statusHeadline = "Finished (exit \(code))"
            } else {
                appendRunIO("\n-- program is finished running --\n", kind: .systemBanner)
                statusHeadline = "Finished"
            }
            statusBadgeColor = .green
            triggerBeginnerTip(.afterProgramRun)
        case "BREAKPOINT":
            isTerminated = false
            statusHeadline = "Paused at Breakpoint"
            statusBadgeColor = .orange
            triggerBeginnerTip(.breakpointPaused)
        case "PAUSED":
            isTerminated = false
            statusHeadline = "Paused"
            statusBadgeColor = .yellow
        case "STOPPED":
            isTerminated = false
            appendRunIO("\n-- program execution terminated by user --\n", kind: .systemBanner)
            statusHeadline = "Stopped"
            statusBadgeColor = .secondary
        case "EXCEPTION":
            isTerminated = true
            activeRegisterBank = .cp0
            appendRunIO("\n-- program is finished running (runtime exception) --\n", kind: .stderr)
            statusHeadline = "Runtime Exception"
            statusBadgeColor = .red
            triggerBeginnerTip(.runtimeException)
        default:
            isTerminated = done
            if done {
                if let code = exitCode, code != 0 {
                    appendRunIO("\n-- program is finished running (exit code \(code)) --\n", kind: .systemBanner)
                } else {
                    appendRunIO("\n-- program is finished running --\n", kind: .systemBanner)
                }
                triggerBeginnerTip(.afterProgramRun)
            }
            statusHeadline = done ? "Finished" : "Paused"
            statusBadgeColor = done ? .green : .secondary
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
            lastAnalyzedSuggestionMode = settings.suggestionMode
            lastAnalyzedExtendedAssembler = settings.extendedAssembler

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
            // Push saved run speed to engine on startup
            _ = try? await rpc("set_speed", params: ["speed": MarsRunSpeed.speed(for: runSpeedIndex)])

            let stDict = try await rpc("get_state")
            applyExecutionState(MarsEngineClient.parseState(stDict.dict))
            await refreshDataSegment()
            runLiveAnalysisNow()
            appendMarsMessage("MARS \(backendVersion) engine ready.\n", kind: .systemBanner)

            if pendingAssembleOnReady {
                pendingAssembleOnReady = false
                await assembleActiveDocument()
            }
        } catch {
            backendError = error.localizedDescription
            appendMarsMessage("Initialization failed: \(error.localizedDescription)\n", kind: .stderr)
        }
    }

    // MARK: - Live Smart IDE Analyzer, Quick Fix & Per-Document Auto-Save

    public func notifyActiveDocumentEdited() {
        scheduleLiveAnalysis()
        if let doc = activeDocument {
            scheduleAutoSaveIfNeeded(for: doc)
        }
    }

    private func setLiveDiagnostics(_ diags: [MipsLiveDiagnostic]) {
        liveDiagnostics = diags
        var errCount = 0
        var warnCount = 0
        var hintCount = 0
        for d in diags {
            switch d.severity {
            case .error: errCount += 1
            case .warning: warnCount += 1
            case .hint: hintCount += 1
            }
        }
        liveDiagnosticCounts = (errors: errCount, warnings: warnCount, hints: hintCount)
    }

    public func scheduleLiveAnalysis() {
        liveAnalysisTask?.cancel()
        guard settings.suggestionMode == .smart else {
            setLiveDiagnostics([])
            return
        }
        analysisGeneration &+= 1
        let gen = analysisGeneration
        guard let doc = activeDocument else {
            setLiveDiagnostics([])
            return
        }
        let source = doc.content
        let opcodes = knownOpcodeSet
        let ext = settings.extendedAssembler
        let sourceDir = doc.fileURL?.deletingLastPathComponent()
        let assembleAll = settings.assembleAll
        liveAnalysisTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 140_000_000)
            guard !Task.isCancelled else { return }
            let results = await Task.detached(priority: .userInitiated) {
                MipsStaticAnalyzer.analyze(
                    source: source,
                    knownOpcodes: opcodes,
                    extendedEnabled: ext,
                    sourceDirectoryURL: sourceDir,
                    assembleAll: assembleAll
                )
            }.value
            guard !Task.isCancelled, let self, self.analysisGeneration == gen else { return }
            self.setLiveDiagnostics(results)
        }
    }

    public func runLiveAnalysisNow() {
        liveAnalysisTask?.cancel()
        analysisGeneration &+= 1
        guard settings.suggestionMode == .smart, let doc = activeDocument else {
            setLiveDiagnostics([])
            return
        }
        let results = MipsStaticAnalyzer.analyze(
            source: doc.content,
            knownOpcodes: knownOpcodeSet,
            extendedEnabled: settings.extendedAssembler,
            sourceDirectoryURL: doc.fileURL?.deletingLastPathComponent(),
            assembleAll: settings.assembleAll
        )
        setLiveDiagnostics(results)
    }

    public func requestQuickFix(_ diagnostic: MipsLiveDiagnostic) {
        quickFixTokenCounter &+= 1
        pendingQuickFix = PendingQuickFixRequest(token: quickFixTokenCounter, diagnostic: diagnostic)
    }

    public func requestFormatActiveDocument() {
        guard activeDocument != nil, mode == .edit, !executionState.running else { return }
        formatTriggerToken &+= 1
    }

    public func recordFormatFeedback(didChange: Bool) {
        let text = didChange ? "Formatted" : "Already formatted"
        formatStatusText = text
        recentlyFormatted = didChange
        formatBadgeClearTask?.cancel()
        formatBadgeClearTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled, let self else { return }
            if self.formatStatusText == text {
                self.formatStatusText = ""
            }
            self.recentlyFormatted = false
        }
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
        if let expected = diag.expectedToken, !expected.isEmpty {
            let current = ns.substring(with: NSRange(location: start, length: len))
            guard current == expected else { return }
        }
        lines[idx] = ns.replacingCharacters(in: NSRange(location: start, length: len), with: replacement)
        doc.content = lines.joined(separator: "\n")
        doc.isDirty = true
        notifyActiveDocumentEdited()
    }

    private func cancelAutoSave(for docId: UUID) {
        autoSaveTasks[docId]?.cancel()
        autoSaveTasks.removeValue(forKey: docId)
    }

    private func setTransientAutoSaveStatus(_ text: String, clearAfterSeconds: UInt64 = 2) {
        autoSaveStatusText = text
        autoSaveBadgeClearTask?.cancel()
        autoSaveBadgeClearTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: clearAfterSeconds * 1_000_000_000)
            guard !Task.isCancelled, let self else { return }
            if self.autoSaveStatusText == text {
                self.autoSaveStatusText = ""
            }
        }
    }

    private func scheduleAutoSaveIfNeeded(for doc: MarsDocument) {
        let targetId = doc.id
        cancelAutoSave(for: targetId)
        guard settings.autoSaveEnabled, doc.fileURL != nil, doc.isDirty, !doc.externalModificationDetected else { return }
        autoSaveTasks[targetId] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_100_000_000)
            guard !Task.isCancelled, let self else { return }
            defer { self.autoSaveTasks.removeValue(forKey: targetId) }
            guard self.settings.autoSaveEnabled,
                  let target = self.documents.first(where: { $0.id == targetId }),
                  let url = target.fileURL,
                  target.isDirty else { return }

            // Never clobber externally modified files on disk
            if target.externalModificationDetected {
                return
            }
            switch target.evaluateExternalChange() {
            case .unchanged, .initialized:
                break
            case .touchedWithoutContentChange(let diskDate):
                target.lastKnownModificationDate = diskDate
            case .matchesLocalContent(let diskDate, let diskContent):
                target.isDirty = false
                target.externalModificationDetected = false
                target.lastKnownModificationDate = diskDate
                target.lastKnownDiskContent = diskContent
                return
            case .modified:
                target.externalModificationDetected = true
                self.setTransientAutoSaveStatus("External change detected", clearAfterSeconds: 4)
                return
            }

            do {
                try target.content.write(to: url, atomically: true, encoding: .utf8)
                target.isDirty = false
                target.externalModificationDetected = false
                target.lastKnownModificationDate = Self.fileModificationDate(url)
                target.lastKnownDiskContent = target.content
                self.setTransientAutoSaveStatus("Auto-saved", clearAfterSeconds: 2)
            } catch {
                self.setTransientAutoSaveStatus("Auto-save failed", clearAfterSeconds: 4)
                self.appendMarsMessage("Auto-save failed for \(url.path): \(error.localizedDescription)\n", kind: .stderr)
            }
        }
    }

    // MARK: - External File Change Detection & Conflict Resolution

    public func checkExternalFileChanges() {
        for doc in documents {
            guard let url = doc.fileURL else { continue }
            switch doc.evaluateExternalChange() {
            case .unchanged:
                break
            case .initialized(let diskDate):
                doc.lastKnownModificationDate = diskDate
                if doc.lastKnownDiskContent == nil {
                    doc.lastKnownDiskContent = try? Self.readFileString(from: url)
                }
            case .touchedWithoutContentChange(let diskDate):
                doc.lastKnownModificationDate = diskDate
                if doc.lastKnownDiskContent == nil, !doc.isDirty {
                    doc.lastKnownDiskContent = doc.content
                }
                if doc.externalModificationDetected {
                    doc.externalModificationDetected = false
                    scheduleAutoSaveIfNeeded(for: doc)
                }
            case .matchesLocalContent(let diskDate, let diskContent):
                doc.isDirty = false
                doc.externalModificationDetected = false
                doc.lastKnownModificationDate = diskDate
                doc.lastKnownDiskContent = diskContent
                cancelAutoSave(for: doc.id)
            case .modified:
                if !doc.isDirty {
                    reloadDocumentFromDisk(doc)
                } else {
                    doc.externalModificationDetected = true
                    cancelAutoSave(for: doc.id)
                }
            }
        }
    }

    public func reloadDocumentFromDisk(_ doc: MarsDocument) {
        guard let url = doc.fileURL else { return }
        cancelAutoSave(for: doc.id)
        do {
            let modDate = Self.fileModificationDate(url)
            let text = try Self.readFileString(from: url)
            doc.content = text
            doc.isDirty = false
            doc.externalModificationDetected = false
            doc.lastKnownModificationDate = modDate
            doc.lastKnownDiskContent = text
            if doc.id == activeDocumentId {
                runLiveAnalysisNow()
            }
        } catch {
            appendMarsMessage("Could not reload \(url.path): \(error.localizedDescription)\n", kind: .stderr)
        }
    }

    public func keepLocalChangesForExternalConflict(_ doc: MarsDocument) {
        doc.acknowledgeExternalDiskState()
        scheduleAutoSaveIfNeeded(for: doc)
    }

    public func revertActiveDocumentToSaved() {
        guard let doc = activeDocument, doc.fileURL != nil else { return }
        if doc.isDirty {
            let alert = NSAlert()
            alert.messageText = "Revert \"\(doc.displayName)\" to the last saved version?"
            alert.informativeText = "All unsaved changes in this tab will be discarded."
            alert.addButton(withTitle: "Revert")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() != .alertFirstButtonReturn {
                return
            }
        }
        reloadDocumentFromDisk(doc)
    }

    // MARK: - Document & Workspace Folder Operations

    public func selectDocument(_ id: UUID) {
        guard documents.contains(where: { $0.id == id }) else { return }
        activeDocumentId = id
        saveSessionState()
        runLiveAnalysisNow()
    }

    public func selectNextTab() {
        guard documents.count > 1,
              let curId = activeDocumentId,
              let idx = documents.firstIndex(where: { $0.id == curId }) else { return }
        let nextIdx = (idx + 1) % documents.count
        selectDocument(documents[nextIdx].id)
    }

    public func selectPreviousTab() {
        guard documents.count > 1,
              let curId = activeDocumentId,
              let idx = documents.firstIndex(where: { $0.id == curId }) else { return }
        let prevIdx = (idx - 1 + documents.count) % documents.count
        selectDocument(documents[prevIdx].id)
    }

    public func newDocument(from template: MipsTemplate? = nil) {
        let tpl = template ?? MipsTemplate.all.last!
        let name = template != nil ? tpl.filename : "untitled\(untitledCounter).asm"
        if template == nil { untitledCounter += 1 }
        let doc = MarsDocument(title: name, fileURL: nil, content: tpl.code, isDirty: false, isStarter: false)
        documents.append(doc)
        activeDocumentId = doc.id
        mode = .edit
        saveSessionState()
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

    public func setWorkspaceFolder(_ url: URL, reveal: Bool = true) {
        if reveal { folderRevealRequest += 1 }
        workspaceFolderURL = Self.canonicalURL(url)
        refreshWorkspaceFolder()
        saveSessionState()
    }

    public func refreshWorkspaceFolder() {
        guard let folder = workspaceFolderURL else { workspaceFiles = []; return }
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
            workspaceFiles = []
            return
        }
        workspaceFiles = items
            .filter { url in
                let ext = url.pathExtension.lowercased()
                guard ["asm", "s", "mips", "inc", "txt"].contains(ext) else { return false }
                return (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == false
            }
            .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
    }

    public func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    @discardableResult
    public func createNewFileInWorkspaceFolder(named name: String) -> MarsDocument? {
        guard let folder = workspaceFolderURL else { return nil }
        var cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        cleaned = cleaned.replacingOccurrences(of: "/", with: "")
            .replacingOccurrences(of: ":", with: "")
        guard !cleaned.isEmpty else { return nil }
        if !cleaned.contains(".") {
            cleaned += ".asm"
        }
        let targetURL = Self.canonicalURL(folder.appendingPathComponent(cleaned))
        if FileManager.default.fileExists(atPath: targetURL.path) {
            openFile(url: targetURL)
            mode = .edit
            return activeDocument
        }
        let skeleton = MipsTemplate.all.last?.code ?? ".data\n\n.text\n.globl main\nmain:\n    li $v0, 10\n    syscall\n"
        do {
            try skeleton.write(to: targetURL, atomically: true, encoding: .utf8)
            refreshWorkspaceFolder()
            openFile(url: targetURL)
            mode = .edit
            return activeDocument
        } catch {
            appendMarsMessage("Could not create \(targetURL.path): \(error.localizedDescription)\n", kind: .stderr)
            return nil
        }
    }

    public func handleDroppedURLs(_ urls: [URL]) {
        for url in urls {
            let canon = Self.canonicalURL(url)
            let isDir = (try? canon.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDir {
                setWorkspaceFolder(canon)
            } else {
                openFile(url: canon)
            }
        }
    }

    public func openFile(url: URL, fromProject: Bool = false) {
        let canon = Self.canonicalURL(url)
        if let existing = documents.first(where: { $0.fileURL.map { Self.isSameFile($0, canon) } == true }) {
            selectDocument(existing.id)
            // Selecting a project row works like its tab. Reassembly could save dirty buffers.
            if !fromProject { triggerAssembleOnOpenIfNeeded() }
            return
        }
        do {
            let modDate = Self.fileModificationDate(canon)
            let text = try Self.readFileString(from: canon)
            let doc = MarsDocument(
                title: canon.lastPathComponent,
                fileURL: canon,
                content: text,
                isDirty: false,
                lastKnownModificationDate: modDate,
                lastKnownDiskContent: text,
                isStarter: false,
                externalModificationDetected: false
            )
            // Replace untouched starter tab cleanly when opening a real file on disk
            if documents.count == 1,
               documents[0].isStarter,
               !documents[0].isDirty,
               documents[0].fileURL == nil {
                let starterId = documents[0].id
                cancelAutoSave(for: starterId)
                cleanupScratchDirectory(for: starterId)
                documents = [doc]
            } else {
                documents.append(doc)
            }
            activeDocumentId = doc.id
            recordRecentFile(canon)
            if workspaceFolderURL == nil {
                setWorkspaceFolder(canon.deletingLastPathComponent(), reveal: false)
            } else {
                saveSessionState()
            }
            runLiveAnalysisNow()
            triggerAssembleOnOpenIfNeeded()
        } catch {
            appendMarsMessage("Could not open \(canon.path): \(error.localizedDescription)\n", kind: .stderr)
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
            cancelAutoSave(for: target.id)
            do {
                try target.content.write(to: url, atomically: true, encoding: .utf8)
                target.isDirty = false
                target.isStarter = false
                target.externalModificationDetected = false
                target.lastKnownModificationDate = Self.fileModificationDate(url)
                target.lastKnownDiskContent = target.content
                recordRecentFile(url)
                refreshWorkspaceFolder()
                saveSessionState()
                return true
            } catch {
                appendMarsMessage("Failed to save \(url.path): \(error.localizedDescription)\n", kind: .stderr)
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
        if panel.runModal() == .OK, let rawURL = panel.url {
            let url = Self.canonicalURL(rawURL)
            cancelAutoSave(for: target.id)
            do {
                try target.content.write(to: url, atomically: true, encoding: .utf8)

                // Deduplicate if another open tab already points to the destination file
                let duplicateTabs = documents.filter { other in
                    other.id != target.id && other.fileURL.map { Self.isSameFile($0, url) } == true
                }
                for dup in duplicateTabs {
                    cancelAutoSave(for: dup.id)
                    cleanupScratchDirectory(for: dup.id)
                    documents.removeAll(where: { $0.id == dup.id })
                }

                // Migrate source breakpoints if doc was untitled or renamed
                let oldKey = sourceFileKey(for: target)
                let newKey = url.path
                if oldKey != newKey {
                    let migrated = sourceBreakpoints.map { bp in
                        bp.fileKey == oldKey ? SourceBreakpointKey(fileKey: newKey, line: bp.line) : bp
                    }
                    sourceBreakpoints = Set(migrated)
                }

                cleanupScratchDirectory(for: target.id)
                target.fileURL = url
                target.title = url.lastPathComponent
                target.isDirty = false
                target.isStarter = false
                target.externalModificationDetected = false
                target.lastKnownModificationDate = Self.fileModificationDate(url)
                target.lastKnownDiskContent = target.content
                recordRecentFile(url)
                if workspaceFolderURL == nil {
                    setWorkspaceFolder(url.deletingLastPathComponent(), reveal: false)
                } else {
                    refreshWorkspaceFolder()
                    saveSessionState()
                }
                return true
            } catch {
                appendMarsMessage("Failed to save \(url.path): \(error.localizedDescription)\n", kind: .stderr)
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
        cancelAutoSave(for: target.id)
        cleanupScratchDirectory(for: target.id)
        if let idx = documents.firstIndex(where: { $0.id == target.id }) {
            documents.remove(at: idx)
            if activeDocumentId == target.id {
                activeDocumentId = documents.indices.contains(max(0, idx - 1)) ? documents[max(0, idx - 1)].id : documents.first?.id
            }
        }
        saveSessionState()
        runLiveAnalysisNow()
        return true
    }

    @discardableResult
    public func closeOtherDocuments(keeping id: UUID) -> Bool {
        let others = documents.filter { $0.id != id }
        for doc in others {
            if !closeDocument(doc) {
                return false
            }
        }
        if documents.contains(where: { $0.id == id }) {
            activeDocumentId = id
        }
        saveSessionState()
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
        saveSessionState()
        return true
    }

    /// Safe quit confirmation: prompts per dirty document WITHOUT mutating/removing tabs on Don't Save or Cancel.
    public func confirmCloseAllForQuit() -> Bool {
        let dirtyDocs = documents.filter(\.isDirty)
        guard !dirtyDocs.isEmpty else { return true }
        for doc in dirtyDocs {
            let alert = NSAlert()
            alert.messageText = "Save changes to \"\(doc.displayName)\"?"
            alert.informativeText = "Your changes will be lost if you quit without saving."
            alert.addButton(withTitle: "Save")
            alert.addButton(withTitle: "Don't Save")
            alert.addButton(withTitle: "Cancel")
            let resp = alert.runModal()
            if resp == .alertFirstButtonReturn {
                if !saveDocument(doc) {
                    return false
                }
            } else if resp == .alertSecondButtonReturn {
                continue
            } else {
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
        guard !isSimulatorCommandInFlight else { return }
        guard backendReady else {
            appendMarsMessage("MARS backend is not ready.\n", kind: .stderr)
            return
        }
        guard let doc = activeDocument else {
            appendMarsMessage("Open or create a MIPS assembly file before assembling.\n", kind: .stderr)
            return
        }

        isSimulatorCommandInFlight = true
        defer { isSimulatorCommandInFlight = false }

        let assemblePath: String
        if let url = doc.fileURL {
            if doc.isDirty {
                cancelAutoSave(for: doc.id)
                do {
                    try doc.content.write(to: url, atomically: true, encoding: .utf8)
                    doc.isDirty = false
                    doc.externalModificationDetected = false
                    doc.lastKnownModificationDate = Self.fileModificationDate(url)
                    doc.lastKnownDiskContent = doc.content
                } catch {
                    doc.isDirty = true
                    appendMarsMessage("Assemble aborted: could not save \(url.path): \(error.localizedDescription)\n", kind: .stderr)
                    statusHeadline = "Save Failed"
                    statusBadgeColor = .red
                    showConsole = true
                    activeConsoleTab = .messages
                    return
                }
            }

            // Flush all dirty open tabs in the same canonical directory when Assemble All is enabled
            if settings.assembleAll {
                let targetDir = Self.canonicalURL(url).deletingLastPathComponent()
                for other in documents where other.id != doc.id && other.isDirty {
                    guard let otherURL = other.fileURL else { continue }
                    let otherDir = Self.canonicalURL(otherURL).deletingLastPathComponent()
                    guard Self.isSameFile(otherDir, targetDir) else { continue }
                    cancelAutoSave(for: other.id)
                    do {
                        try other.content.write(to: otherURL, atomically: true, encoding: .utf8)
                        other.isDirty = false
                        other.externalModificationDetected = false
                        other.lastKnownModificationDate = Self.fileModificationDate(otherURL)
                        other.lastKnownDiskContent = other.content
                    } catch {
                        other.isDirty = true
                        appendMarsMessage("Assemble aborted: could not save sibling file \(otherURL.path): \(error.localizedDescription)\n", kind: .stderr)
                        statusHeadline = "Save Failed"
                        statusBadgeColor = .red
                        showConsole = true
                        activeConsoleTab = .messages
                        return
                    }
                }
            }

            assemblePath = url.path
        } else {
            // Isolated per-document scratch directory so AssembleAll never pulls stale files!
            cleanupScratchDirectory(for: doc.id)
            let tmpDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("MARS_Scratch_\(doc.id.uuidString)", isDirectory: true)
            let safeName = doc.displayName.hasSuffix(".asm") || doc.displayName.hasSuffix(".s")
                ? doc.displayName
                : "\(doc.displayName).asm"
            let tmpFile = tmpDir.appendingPathComponent(safeName)
            do {
                if FileManager.default.fileExists(atPath: tmpDir.path) {
                    try FileManager.default.removeItem(at: tmpDir)
                }
                try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
                try doc.content.write(to: tmpFile, atomically: true, encoding: .utf8)
            } catch {
                appendMarsMessage("Assemble aborted: failed to write temporary scratch file: \(error.localizedDescription)\n", kind: .stderr)
                statusHeadline = "Assemble Failed"
                statusBadgeColor = .red
                showConsole = true
                activeConsoleTab = .messages
                return
            }

            scratchDirsByDocumentId[doc.id] = tmpDir
            scratchPathToDocumentId[tmpFile.path] = doc.id
            scratchPathToDocumentId[Self.canonicalURL(tmpFile).path] = doc.id
            assemblePath = tmpFile.path
        }

        // Reject any lingering async events from prior runs
        minimumAcceptedRunId = max(minimumAcceptedRunId, highestSeenRunId + 1)

        do {
            let res = try await rpc("assemble", params: [
                "filePath": assemblePath,
                "programArgs": programArgumentsText
            ])
            let msg = (res["messages"] as? String) ?? ""
            let success = (res["success"] as? Bool) ?? false
            // Show the tab name for unsaved programs, keeping real file paths and error locations intact.
            let displayMessage = scratchPathToDocumentId[assemblePath] == doc.id
                ? msg.replacingOccurrences(of: assemblePath, with: doc.displayName)
                : msg
            appendMarsMessage(displayMessage + "\n", kind: success ? .info : .stderr)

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

            if success {
                textSegment = MarsEngineClient.parseTextSegment((res["textSegment"] as? [[String: Any]]) ?? [])
                labels = MarsEngineClient.parseLabels((res["labels"] as? [[String: Any]]) ?? [])
                assembledDocumentId = doc.id
                assembledContentSnapshot = doc.content
                reResolveSourceBreakpoints()
                isTerminated = false
                selectedDataAddress = nil
                changedDataAddresses = []
                if let stDict = res["state"] as? [String: Any] {
                    applyExecutionState(MarsEngineClient.parseState(stDict))
                }
                mode = .execute
                statusHeadline = "Assembled"
                statusBadgeColor = .green
                selectDataSegmentPreset(.data)
                await refreshDataSegment()
                await refreshActiveToolsIfConnected()
                triggerBeginnerTip(.readyToRun)
            } else {
                assembledDocumentId = nil
                assembledContentSnapshot = nil
                textSegment = []
                labels = []
                breakpoints.removeAll()
                isTerminated = false
                if let stDict = res["state"] as? [String: Any] {
                    applyExecutionState(MarsEngineClient.parseState(stDict))
                } else {
                    executionState.assembled = false
                }
                statusHeadline = "Assemble Failed"
                statusBadgeColor = .red
                showConsole = true
                activeConsoleTab = .messages
                if let firstErr = errs.first(where: { !$0.isWarning && $0.line > 0 }) {
                    jumpToError(firstErr)
                }
                triggerBeginnerTip(.assembleError)
            }
        } catch {
            appendMarsMessage("Assemble error: \(error.localizedDescription)\n", kind: .stderr)
            statusHeadline = "Assemble Error"
            statusBadgeColor = .red
        }
    }

    public func runProgram() async {
        guard canRunOrStep else { return }
        let activeBps = breakpointsEnabled ? Array(breakpoints) : []
        executionState.running = true
        activeBeginnerTip = nil
        statusHeadline = "Running"
        statusBadgeColor = .blue
        showConsole = true
        activeConsoleTab = .runIO

        do {
            let res = try await rpc("run", params: [
                "breakpoints": activeBps,
                "speed": MarsRunSpeed.speed(for: runSpeedIndex),
                "programArgs": programArgumentsText
            ])
            if let rid = res["runId"] as? Int {
                highestSeenRunId = max(highestSeenRunId, rid)
            }
            if (res["started"] as? Bool) == false {
                if (res["reason"] as? String) != "already_running" {
                    executionState.running = false
                    statusHeadline = "Ready"
                    statusBadgeColor = .secondary
                }
            }
        } catch {
            executionState.running = false
            statusHeadline = "Run Error"
            statusBadgeColor = .red
            appendMarsMessage("Run error: \(error.localizedDescription)\n", kind: .stderr)
        }
    }

    public func stepForward() async {
        guard canRunOrStep else { return }
        isSimulatorCommandInFlight = true
        isStepping = true
        defer {
            isStepping = false
            isSimulatorCommandInFlight = false
        }
        do {
            let res = try await rpc("step", params: [
                "count": 1,
                "programArgs": programArgumentsText
            ])
            flushPendingRunIO()
            if let stDict = res["state"] as? [String: Any] {
                applyExecutionState(MarsEngineClient.parseState(stDict))
            }
            if let updated = res["textSegment"] as? [[String: Any]] {
                textSegment = MarsEngineClient.parseTextSegment(updated)
            }
            let reason = (res["reason"] as? String) ?? ""
            let exitCode = res["exitCode"] as? Int
            if let errMsg = res["errorMessage"] as? String, !errMsg.isEmpty {
                inlineInputRequest = nil
                popupInputRequest = nil
                activeDialogRequest = nil
                isTerminated = true
                activeRegisterBank = .cp0
                appendMarsMessage(errMsg + "\n", kind: .stderr)
                showConsole = true
                activeConsoleTab = .messages
                statusHeadline = "Runtime Exception"
                statusBadgeColor = .red
                triggerBeginnerTip(.runtimeException)
            } else if (res["done"] as? Bool) == true {
                inlineInputRequest = nil
                popupInputRequest = nil
                activeDialogRequest = nil
                applyTerminationReason(
                    reason: reason.isEmpty ? "NORMAL_TERMINATION" : reason,
                    done: true,
                    exitCode: exitCode
                )
            } else if reason == "STOPPED" {
                inlineInputRequest = nil
                popupInputRequest = nil
                activeDialogRequest = nil
                applyTerminationReason(reason: "STOPPED", done: false, exitCode: exitCode)
            } else {
                isTerminated = false
                statusHeadline = "Stepping"
                statusBadgeColor = .blue
            }
            await refreshDataSegment()
            await refreshActiveToolsIfConnected()
        } catch {
            inlineInputRequest = nil
            popupInputRequest = nil
            activeDialogRequest = nil
            appendMarsMessage("Step error: \(error.localizedDescription)\n", kind: .stderr)
        }
    }

    public func stepBackward() async {
        guard !isSimulatorCommandInFlight else { return }
        guard executionState.assembled, !executionState.running, executionState.canBackstep else { return }
        isSimulatorCommandInFlight = true
        defer { isSimulatorCommandInFlight = false }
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
            appendMarsMessage("Backstep error: \(error.localizedDescription)\n", kind: .stderr)
        }
    }

    private func suppressActivePromptRequestsForStop() {
        if let id = inlineInputRequest?.requestId { stoppedRequestIds.insert(id) }
        if let id = popupInputRequest?.requestId { stoppedRequestIds.insert(id) }
        if let id = activeDialogRequest?.requestId { stoppedRequestIds.insert(id) }
        if stoppedRequestIds.count > 64 {
            stoppedRequestIds = Set(stoppedRequestIds.sorted().suffix(32))
        }
        inlineInputRequest = nil
        popupInputRequest = nil
        activeDialogRequest = nil
    }

    public func pauseExecution() async {
        guard executionState.running else { return }
        do {
            let res = try await rpc("pause")
            if (res["wasRunning"] as? Bool) == false {
                flushPendingRunIO()
                if let stDict = res["state"] as? [String: Any] {
                    applyExecutionState(MarsEngineClient.parseState(stDict))
                } else {
                    executionState.running = false
                }
                statusHeadline = "Paused"
                statusBadgeColor = .yellow
                await refreshDataSegment()
                await refreshActiveToolsIfConnected(onlyIfDirty: false)
            }
        } catch {
            executionState.running = false
            statusHeadline = "Paused"
            statusBadgeColor = .yellow
        }
    }

    public func stopExecution() async {
        suppressActivePromptRequestsForStop()
        let wasLocallyRunning = executionState.running
        if wasLocallyRunning {
            statusHeadline = "Stopping…"
            statusBadgeColor = .orange
        }
        do {
            let res = try await rpc("stop")
            if (res["wasRunning"] as? Bool) == false {
                flushPendingRunIO()
                if let stDict = res["state"] as? [String: Any] {
                    applyExecutionState(MarsEngineClient.parseState(stDict))
                } else {
                    executionState.running = false
                }
                isStepping = false
                if wasLocallyRunning {
                    applyTerminationReason(reason: "STOPPED", done: false, exitCode: nil)
                } else {
                    statusHeadline = "Stopped"
                    statusBadgeColor = .secondary
                }
                await refreshDataSegment()
                await refreshActiveToolsIfConnected(onlyIfDirty: false)
            }
        } catch {
            flushPendingRunIO()
            executionState.running = false
            isStepping = false
            isSimulatorCommandInFlight = false
            statusHeadline = "Stopped"
            statusBadgeColor = .secondary
        }
    }

    public func resetSimulator() async {
        guard !isSimulatorCommandInFlight else { return }
        guard executionState.assembled else { return }
        isSimulatorCommandInFlight = true
        defer { isSimulatorCommandInFlight = false }

        suppressActivePromptRequestsForStop()
        minimumAcceptedRunId = max(minimumAcceptedRunId, highestSeenRunId + 1)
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
            if activeBeginnerTip == .afterProgramRun
                || activeBeginnerTip == .cliffTermination
                || activeBeginnerTip == .runtimeException {
                activeBeginnerTip = nil
            }
            selectedDataAddress = nil
            changedDataAddresses = []
            appendRunIO("\nReset: reset completed.\n\n", kind: .systemBanner)
            statusHeadline = "Reset"
            statusBadgeColor = .secondary
            await refreshDataSegment()
            await refreshActiveToolsIfConnected()
        } catch {
            appendMarsMessage("Reset error: \(error.localizedDescription)\n", kind: .stderr)
        }
    }

    public func updateRunSpeed(_ newIndex: Int) {
        runSpeedIndex = MarsRunSpeed.clampedIndex(newIndex)
        UserDefaults.standard.set(runSpeedIndex, forKey: Self.udRunSpeedIndexKey)
        let spd = MarsRunSpeed.speed(for: runSpeedIndex)
        Task {
            _ = try? await rpc("set_speed", params: ["speed": spd])
        }
    }

    // MARK: - Breakpoints (Persistent Source + .text Address Sync)

    public func sourceFileKey(for doc: MarsDocument) -> String {
        if let url = doc.fileURL {
            return Self.canonicalURL(url).path
        }
        return "doc:\(doc.id.uuidString)"
    }

    private func sourceFileKey(forSourceFile path: String) -> String {
        if !path.isEmpty {
            if let docId = scratchPathToDocumentId[path] {
                return "doc:\(docId.uuidString)"
            }
            let canonPath = Self.canonicalURL(URL(fileURLWithPath: path)).path
            if let docId = scratchPathToDocumentId[canonPath] {
                return "doc:\(docId.uuidString)"
            }
            return canonPath
        }
        if let assembledId = assembledDocumentId,
           let doc = documents.first(where: { $0.id == assembledId }) {
            return sourceFileKey(for: doc)
        }
        return ""
    }

    public func sourceBreakpointLines(for doc: MarsDocument) -> Set<Int> {
        let key = sourceFileKey(for: doc)
        return Set(sourceBreakpoints.filter { $0.fileKey == key }.map(\.line))
    }

    public func setSourceBreakpointLines(_ lines: Set<Int>, for doc: MarsDocument, undoManager: UndoManager? = nil) {
        let key = sourceFileKey(for: doc)
        guard !key.isEmpty else { return }
        let previous = Set(sourceBreakpoints.filter { $0.fileKey == key }.map(\.line))
        guard previous != lines else { return }

        sourceBreakpoints = sourceBreakpoints.filter { $0.fileKey != key }
        for line in lines where line > 0 {
            sourceBreakpoints.insert(SourceBreakpointKey(fileKey: key, line: line))
        }
        if executionState.assembled {
            reResolveSourceBreakpoints()
        }

        undoManager?.registerUndo(withTarget: self) { [weak doc, weak undoManager] ws in
            MainActor.assumeIsolated {
                guard let doc else { return }
                ws.setSourceBreakpointLines(previous, for: doc, undoManager: undoManager)
            }
        }
    }

    public func remapSourceBreakpoints(for doc: MarsDocument, using result: MipsFormatResult, undoManager: UndoManager?) {
        let oldLines = sourceBreakpointLines(for: doc)
        guard !oldLines.isEmpty else { return }
        let newLines = Set(oldLines.map { result.mappedLine(for: $0, preferFirst: false) })
        setSourceBreakpointLines(newLines, for: doc, undoManager: undoManager)
    }

    public func toggleBreakpointAtSourceLine(_ line: Int) {
        guard let doc = activeDocument, line > 0 else { return }
        let fileKey = sourceFileKey(for: doc)
        let bpKey = SourceBreakpointKey(fileKey: fileKey, line: line)
        let added: Bool
        if sourceBreakpoints.contains(bpKey) {
            sourceBreakpoints.remove(bpKey)
            added = false
        } else {
            sourceBreakpoints.insert(bpKey)
            added = true
        }

        if executionState.assembled {
            if let row = textSegment.first(where: {
                $0.sourceLine == line && sourceFileKey(forSourceFile: $0.sourceFile) == fileKey
            }) {
                if added {
                    breakpoints.insert(row.address)
                } else {
                    breakpoints.remove(row.address)
                }
            }
        }
    }

    private func reResolveSourceBreakpoints() {
        var resolved: Set<Int> = []
        for bp in sourceBreakpoints {
            if let row = textSegment.first(where: {
                $0.sourceLine == bp.line && sourceFileKey(forSourceFile: $0.sourceFile) == bp.fileKey
            }) {
                resolved.insert(row.address)
            }
        }
        breakpoints = resolved
    }

    public func toggleBreakpoint(at address: Int) {
        let added: Bool
        if breakpoints.contains(address) {
            breakpoints.remove(address)
            added = false
        } else {
            breakpoints.insert(address)
            added = true
        }
        if let row = textSegment.first(where: { $0.address == address }), row.sourceLine > 0 {
            let key = sourceFileKey(forSourceFile: row.sourceFile)
            if !key.isEmpty {
                let bpKey = SourceBreakpointKey(fileKey: key, line: row.sourceLine)
                if added {
                    sourceBreakpoints.insert(bpKey)
                } else {
                    sourceBreakpoints.remove(bpKey)
                }
            }
        }
    }

    public func clearAllBreakpoints() {
        breakpoints.removeAll()
        sourceBreakpoints.removeAll()
    }

    public func toggleAllBreakpointsEnabled() {
        breakpointsEnabled.toggle()
    }

    public func scrollToTextAddress(_ address: Int) {
        mode = .execute
        requestedTextScrollAddress = address
        requestedTextScrollToken &+= 1
    }

    // MARK: - Memory, Jump Target & Registers Editing

    public func resolveJumpTarget(_ input: String) -> Int? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()

        // 1. Register names ($sp, $gp, $fp, $pc, $ra, $t0, $0..$31, pc, hi, lo)
        if lower.hasPrefix("$") || lower == "pc" || lower == "hi" || lower == "lo" {
            let regName = lower.hasPrefix("$") ? lower : "$\(lower)"
            if let reg = executionState.gpr.first(where: { $0.name.lowercased() == regName }) {
                return reg.value
            }
            // Match numeric $0..$31 against gpr numbers
            if regName.hasPrefix("$"), let num = Int(regName.dropFirst()), num >= 0, num <= 31 {
                if let reg = executionState.gpr.first(where: { $0.number == num }) {
                    return reg.value
                }
            }
            // Special aliases & memoryMap fallbacks
            switch regName {
            case "$pc": return executionState.pc
            case "$sp": return executionState.gpr.first(where: { $0.number == 29 })?.value ?? executionState.memoryMap.stackPointer
            case "$gp": return executionState.gpr.first(where: { $0.number == 28 })?.value ?? executionState.memoryMap.globalPointer
            case "$fp": return executionState.gpr.first(where: { $0.number == 30 })?.value ?? executionState.memoryMap.stackBase
            case "$zero": return 0
            default: break
            }
        }

        // 2. Numeric address (hex 0x..., decimal, binary)
        if case .success(let int32Val) = MarsFormat.parseInt32Strict(trimmed) {
            return Int(int32Val)
        }

        // 3. Symbol labels: case-insensitive exact match, then prefix match
        if let exact = labels.first(where: { $0.name.lowercased() == lower }) {
            return exact.address
        }
        if let prefix = labels.first(where: { $0.name.lowercased().hasPrefix(lower) }) {
            return prefix.address
        }

        return nil
    }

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
        let aligned = address & ~3
        selectedDataAddress = aligned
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
        if let err = await updateMemoryWordValidating(address: address, value: value) {
            appendMarsMessage("Memory write error: \(err)\n", kind: .stderr)
        }
    }

    public func updateMemoryWordValidating(address: Int, value: Int) async -> String? {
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
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    public func updateTextSegmentWordValidating(address: Int, value: Int) async -> String? {
        guard settings.selfModifyingCode else {
            return "Enable 'Self-modifying code' in Settings to edit text segment machine code."
        }
        return await updateMemoryWordValidating(address: address, value: value)
    }

    public func updateRegister(bank: String, id: Int, valueString: String) async {
        if let err = await updateRegisterValidating(bank: bank, id: id, valueString: valueString) {
            appendMarsMessage("Register edit error: \(err)\n", kind: .stderr)
        }
    }

    public func updateRegisterValidating(bank: String, id: Int, valueString: String) async -> String? {
        do {
            let stDict = try await rpc("set_register", params: [
                "bank": bank,
                "id": id,
                "value": valueString
            ])
            applyExecutionState(MarsEngineClient.parseState(stDict.dict))
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    public func updateRegisterValidating(kind: String, id: Int, value: String) async -> String? {
        await updateRegisterValidating(bank: kind, id: id, valueString: value)
    }

    // MARK: - Interactive Input & Syscall Dialog Replies

    public func submitInput(requestId: Int, value: String?, cancelled: Bool = false) {
        guard !stoppedRequestIds.contains(requestId) else { return }
        if let req = inlineInputRequest, req.requestId == requestId {
            if !cancelled, let v = value {
                let echoed = (req.kind == "char") ? v : (v + "\n")
                appendRunIO(echoed, kind: .stdinEcho)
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

    public func submitInlineInput(requestId: Int, value: String?, cancelled: Bool = false) {
        submitInput(requestId: requestId, value: value, cancelled: cancelled)
    }

    public func submitDialog(requestId: Int, value: String? = nil, cancelled: Bool = false, buttonIndex: Int = 0) {
        guard !stoppedRequestIds.contains(requestId) else { return }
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
            appendMarsMessage("Dump Memory error: \(error.localizedDescription)\n", kind: .stderr)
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
            appendMarsMessage("Dump Memory: saved \(segment.name) (\(format.name)) to \(outputURL.path)\n", kind: .systemBanner)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    // MARK: - Decoupled Editor Preferences vs Backend Settings Sync

    public func saveEditorPreferences(rerunLiveAnalysis: Bool = false) {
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
        ud.set(settings.glassStyle.rawValue, forKey: "mars.glassStyle")
        ud.set(settings.cursorStyle.rawValue, forKey: "mars.cursorStyle")
        ud.set(settings.cursorBlinkMode.rawValue, forKey: "mars.cursorBlinkMode")
        ud.set(settings.cursorTrailStyle.rawValue, forKey: "mars.cursorTrailStyle")
        ud.set(settings.keystrokeFXStyle.rawValue, forKey: "mars.keystrokeFXStyle")
        ud.set(settings.cursorGlowIntensity.rawValue, forKey: "mars.cursorGlowIntensity")
        ud.set(settings.typingEffectsEnabled, forKey: "mars.typingEffectsEnabled")
        ud.set(settings.smoothCursorEnabled, forKey: "mars.smoothCursorEnabled")
        ud.set(settings.cursorTrailEnabled, forKey: "mars.cursorTrailEnabled")
        ud.set(settings.keystrokeGlowEnabled, forKey: "mars.keystrokeGlowEnabled")
        ud.set(settings.activeLineGlowEnabled, forKey: "mars.activeLineGlowEnabled")
        ud.set(settings.cursorJumpPingEnabled, forKey: "mars.cursorJumpPingEnabled")
        ud.set(settings.syntaxAdaptiveCaretEnabled, forKey: "mars.syntaxAdaptiveCaretEnabled")
        if let json = try? themeStore.encodeJSON() {
            ud.set(json, forKey: Self.udThemeStoreKey)
        }
        if rerunLiveAnalysis {
            lastAnalyzedSuggestionMode = settings.suggestionMode
            lastAnalyzedExtendedAssembler = settings.extendedAssembler
            scheduleLiveAnalysis()
        }
    }

    public func syncBackendSettings() {
        saveEditorPreferences(rerunLiveAnalysis: false)

        if settings.suggestionMode != lastAnalyzedSuggestionMode
            || settings.extendedAssembler != lastAnalyzedExtendedAssembler {
            lastAnalyzedSuggestionMode = settings.suggestionMode
            lastAnalyzedExtendedAssembler = settings.extendedAssembler
            scheduleLiveAnalysis()
        }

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
                var memoryConfigChanged = false
                if let mm = res["currentMemoryConfig"] as? [String: Any] {
                    let oldId = executionState.memoryMap.id
                    executionState.memoryMap = MarsEngineClient.parseMemoryMap(mm)
                    if oldId != executionState.memoryMap.id {
                        memoryConfigChanged = true
                        breakpoints.removeAll()
                        selectDataSegmentPreset(.data)
                        bitmapBaseAddress = executionState.memoryMap.globalPointer
                        memVisBaseAddress = executionState.memoryMap.dataBase
                    }
                }
                if let updatedText = res["textSegment"] as? [[String: Any]] {
                    textSegment = MarsEngineClient.parseTextSegment(updatedText)
                    if !textSegment.isEmpty {
                        reResolveSourceBreakpoints()
                    }
                }
                if let updatedLabels = res["labels"] as? [[String: Any]] {
                    labels = MarsEngineClient.parseLabels(updatedLabels)
                }
                if let updatedState = res["state"] as? [String: Any] {
                    let parsed = MarsEngineClient.parseState(updatedState)
                    applyExecutionState(parsed)
                    isTerminated = false
                    if !parsed.assembled {
                        assembledDocumentId = nil
                        assembledContentSnapshot = nil
                    }
                }
                if memoryConfigChanged && (bitmapConnected || memVisConnected) {
                    await syncToolConfiguration()
                }
            }
        }
    }

    public func resetSettingsToDefaults() {
        settings = MarsSettingsModel()
        activeThemeRevision &+= 1
        syncBackendSettings()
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

    private func updateBitmapMemoryWarning(cols: Int, rows: Int) {
        let total = cols * rows
        if total > 262_144 {
            bitmapMemoryWarning = "Bitmap size (\(cols)×\(rows) = \(total) units) exceeds the 262,144-unit limit; extra pixels are truncated."
        } else {
            bitmapMemoryWarning = nil
        }
    }

    public func syncToolConfiguration() async {
        guard backendReady else { return }
        let cols = max(1, bitmapDisplayWidth / max(1, bitmapUnitWidth))
        let rows = max(1, bitmapDisplayHeight / max(1, bitmapUnitHeight))
        updateBitmapMemoryWarning(cols: cols, rows: rows)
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

    public func refreshActiveToolsIfConnected(onlyIfDirty: Bool = false, force: Bool = false) async {
        guard backendReady else { return }
        guard isToolsWindowOpen || force else { return }
        guard bitmapConnected || memVisConnected || cacheConnected || mmioConnected || digitalLabConnected || activeNativeTool != nil else { return }
        let cols = max(1, bitmapDisplayWidth / max(1, bitmapUnitWidth))
        let rows = max(1, bitmapDisplayHeight / max(1, bitmapUnitHeight))
        updateBitmapMemoryWarning(cols: cols, rows: rows)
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
        let cols = max(1, bitmapDisplayWidth / max(1, bitmapUnitWidth))
        let rows = max(1, bitmapDisplayHeight / max(1, bitmapUnitHeight))
        updateBitmapMemoryWarning(cols: cols, rows: rows)

        if let b64 = res["bitmapBase64"] as? String, let decodedData = Data(base64Encoded: b64) {
            let expectedBytes = cols * rows * 4
            var rgbaData = decodedData
            if rgbaData.count < expectedBytes {
                rgbaData.append(Data(count: expectedBytes - rgbaData.count))
            }
            if let provider = CGDataProvider(data: rgbaData as CFData) {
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
            clampMMIODisplayText()
        }
    }

    private func clampMMIODisplayText() {
        if mmioDisplayText.count > Self.maxMMIODisplayChars {
            mmioDisplayText = String(mmioDisplayText.suffix(Self.maxMMIODisplayChars))
        }
    }

    public func clearMMIODisplay() {
        mmioDisplayText = ""
        Task {
            _ = try? await rpc("clear_mmio_display")
        }
    }

    public func sendMMIOKey(_ charCode: Int) {
        mmioKeyQueue.append(charCode)
        guard mmioKeyTask == nil else { return }
        mmioKeyTask = Task { [weak self] in
            guard let self else { return }
            defer { self.mmioKeyTask = nil }
            while !self.mmioKeyQueue.isEmpty && !Task.isCancelled {
                let nextCode = self.mmioKeyQueue.removeFirst()
                _ = try? await self.rpc("mmio_key_press", params: ["charCode": nextCode])
            }
            if !self.executionState.running && !Task.isCancelled {
                await self.refreshActiveToolsIfConnected(onlyIfDirty: true, force: true)
            }
        }
    }

    public func pressDigitalLabKey(_ keyIndex: Int) {
        Task {
            _ = try? await rpc("digital_lab_key", params: ["keyIndex": keyIndex])
        }
    }

    public func resetTools(scope: String = "all") {
        let lower = scope.lowercased()
        if lower == "all" || lower == "mmio" {
            mmioDisplayText = ""
        }
        if lower == "all" || lower == "memvis" || lower == "memory" {
            memVisCounts = Array(repeating: 0, count: 256)
        }
        Task {
            _ = try? await rpc("reset_tools", params: ["scope": scope])
            await refreshActiveToolsIfConnected(onlyIfDirty: false, force: true)
        }
    }

    public func resetToolsTelemetry() {
        resetTools(scope: "all")
    }

    public func launchClassicTool(_ className: String) {
        Task {
            do {
                _ = try await rpc("launch_classic_tool", params: ["className": className])
            } catch {
                appendMarsMessage("Could not launch classic tool \(className): \(error.localizedDescription)\n", kind: .stderr)
            }
        }
    }

    public func loadHelpHTML(filename: String) async -> String {
        do {
            let res = try await rpc("get_help_html", params: ["filename": filename])
            return (res["content"] as? String) ?? ""
        } catch is CancellationError {
            return ""
        } catch {
            return "<html><body><p>Could not load \(filename): \(error.localizedDescription)</p></body></html>"
        }
    }

    // MARK: - Navigation & Error Matching Helpers

    public func documentMatchesSourcePath(_ doc: MarsDocument, path: String) -> Bool {
        if path.isEmpty {
            if let assembledId = assembledDocumentId {
                return doc.id == assembledId
            }
            return doc.id == activeDocumentId
        }
        let targetURL = Self.canonicalURL(URL(fileURLWithPath: path))
        if let scratchDocId = scratchPathToDocumentId[path] ?? scratchPathToDocumentId[targetURL.path] {
            return doc.id == scratchDocId
        }
        if path.contains("MARS_Scratch_") {
            if let dir = scratchDirsByDocumentId[doc.id] {
                let canonDir = Self.canonicalURL(dir).path
                return targetURL.path.hasPrefix(canonDir + "/")
            }
            return false
        }
        if let docURL = doc.fileURL {
            return Self.isSameFile(docURL, targetURL)
        }
        return false
    }

    public func documentMatchesError(_ doc: MarsDocument, error: AssemblerErrorItem) -> Bool {
        documentMatchesSourcePath(doc, path: error.filename)
    }

    /// Returns the 1-based editor source line for the current Program Counter if `doc` matches the assembled program.
    public func activePCSourceLine(for doc: MarsDocument) -> Int? {
        guard executionState.assembled, !isAssembledSourceStale else { return nil }
        guard let row = textSegment.first(where: { $0.address == executionState.pc }),
              row.sourceLine > 0,
              documentMatchesSourcePath(doc, path: row.sourceFile) else {
            return nil
        }
        return row.sourceLine
    }

    /// Whether a native hardware simulator tool is currently connected to the MARS memory bus.
    public func isToolConnected(_ kind: NativeToolKind) -> Bool {
        switch kind {
        case .bitmapDisplay: return bitmapConnected
        case .keyboardDisplay: return mmioConnected
        case .digitalLabSim: return digitalLabConnected
        case .cacheSimulator: return cacheConnected
        case .memoryVisualization: return memVisConnected
        case .floatRepresentation, .instructionStats: return false
        }
    }

    public func jumpToError(_ err: AssemblerErrorItem) {
        mode = .edit
        if !err.filename.isEmpty {
            let errURL = Self.canonicalURL(URL(fileURLWithPath: err.filename))
            // 1. Resolve scratch map first (never open a MARS_Scratch_ file in a duplicate tab!)
            if let scratchDocId = scratchPathToDocumentId[err.filename] ?? scratchPathToDocumentId[errURL.path],
               let existing = documents.first(where: { $0.id == scratchDocId }) {
                selectDocument(existing.id)
                existing.jumpTo(line: err.line)
                return
            }
            if err.filename.contains("MARS_Scratch_") {
                if let matched = documents.first(where: { doc in
                    guard let dir = scratchDirsByDocumentId[doc.id] else { return false }
                    return errURL.path.hasPrefix(Self.canonicalURL(dir).path + "/")
                }) {
                    selectDocument(matched.id)
                    matched.jumpTo(line: err.line)
                    return
                }
                activeDocument?.jumpTo(line: err.line)
                return
            }
            // 2. Canonical URL match against open documents
            if let existing = documents.first(where: { $0.fileURL.map { Self.isSameFile($0, errURL) } == true }) {
                selectDocument(existing.id)
                existing.jumpTo(line: err.line)
                return
            }
            // 3. Open saved file from disk if it exists
            if FileManager.default.fileExists(atPath: errURL.path) {
                openFile(url: errURL)
                activeDocument?.jumpTo(line: err.line)
                return
            }
        }
        activeDocument?.jumpTo(line: err.line)
    }

    public func jumpToSource(file: String, line: Int) {
        mode = .edit
        let targetLine = max(1, line)
        if !file.isEmpty {
            let fileURL = Self.canonicalURL(URL(fileURLWithPath: file))
            if let scratchDocId = scratchPathToDocumentId[file] ?? scratchPathToDocumentId[fileURL.path],
               let existing = documents.first(where: { $0.id == scratchDocId }) {
                selectDocument(existing.id)
                existing.jumpTo(line: targetLine)
                return
            }
            if file.contains("MARS_Scratch_") {
                if let matched = documents.first(where: { doc in
                    guard let dir = scratchDirsByDocumentId[doc.id] else { return false }
                    return fileURL.path.hasPrefix(Self.canonicalURL(dir).path + "/")
                }) {
                    selectDocument(matched.id)
                    matched.jumpTo(line: targetLine)
                    return
                }
            } else if let existing = documents.first(where: { $0.fileURL.map { Self.isSameFile($0, fileURL) } == true }) {
                selectDocument(existing.id)
                existing.jumpTo(line: targetLine)
                return
            } else if FileManager.default.fileExists(atPath: fileURL.path) {
                openFile(url: fileURL)
                activeDocument?.jumpTo(line: targetLine)
                return
            }
        }
        if let assembledId = assembledDocumentId,
           let doc = documents.first(where: { $0.id == assembledId }) {
            selectDocument(doc.id)
            doc.jumpTo(line: targetLine)
            return
        }
        activeDocument?.jumpTo(line: targetLine)
    }

    public func jumpToLabel(_ label: LabelSymbol) {
        mode = .execute
        if label.isData {
            jumpToMemoryAddress(label.address)
        } else {
            scrollToTextAddress(label.address)
        }
    }

    // MARK: - Structured Console Helpers

    private static func utf8Tail(_ text: String, maxBytes: Int) -> String {
        let utf8 = text.utf8
        guard utf8.count > maxBytes else { return text }
        var idx = utf8.index(utf8.endIndex, offsetBy: -maxBytes)
        while idx < text.endIndex && idx.samePosition(in: text) == nil {
            idx = utf8.index(after: idx)
        }
        return String(text[idx...])
    }

    private static func splitConsoleChunk(_ text: String, maxSegmentBytes: Int = 1536) -> [String] {
        guard text.utf8.count > maxSegmentBytes else { return [text] }
        var segments: [String] = []
        let utf8 = text.utf8
        var start = text.startIndex
        while start < text.endIndex {
            let remaining = utf8.distance(from: start, to: text.endIndex)
            if remaining <= maxSegmentBytes {
                segments.append(String(text[start...]))
                break
            }
            var end = utf8.index(start, offsetBy: maxSegmentBytes)
            while end > start && end.samePosition(in: text) == nil {
                end = utf8.index(before: end)
            }
            if end == start {
                end = text.index(after: start)
            }
            // Prefer splitting right after the last newline in the window for clean rows
            if let nl = text[start..<end].lastIndex(of: "\n") {
                let afterNl = text.index(after: nl)
                if afterNl > start {
                    end = afterNl
                }
            }
            segments.append(String(text[start..<end]))
            start = end
        }
        return segments
    }

    private static func trimConsoleEntries(
        _ entries: inout [ConsoleEntry],
        totalUTF8Bytes: inout Int,
        maxEntries: Int,
        maxBytes: Int,
        trimmedTargetBytes: Int
    ) {
        var dropCount = 0
        let count = entries.count
        if count > maxEntries {
            dropCount = count - maxEntries
            for i in 0..<dropCount {
                totalUTF8Bytes -= entries[i].text.utf8.count
            }
        }
        if totalUTF8Bytes > maxBytes {
            while count - dropCount > 1 && totalUTF8Bytes > trimmedTargetBytes {
                totalUTF8Bytes -= entries[dropCount].text.utf8.count
                dropCount += 1
            }
        }
        if dropCount > 0 {
            entries.removeFirst(dropCount)
        }
        if totalUTF8Bytes < 0 {
            totalUTF8Bytes = entries.reduce(0) { $0 + $1.text.utf8.count }
        }
    }

    public func appendMarsMessage(_ text: String, kind: ConsoleLineKind = .info) {
        guard !text.isEmpty else { return }
        if text.contains("Unable to locate a Java Runtime") {
            sawMissingJavaMessage = true
        }
        let bounded = Self.utf8Tail(text, maxBytes: Self.maxConsoleChars)
        for seg in Self.splitConsoleChunk(bounded) {
            marsMessageEntries.append(ConsoleEntry(kind: kind, text: seg))
            marsMessagesUTF8Bytes += seg.utf8.count
        }
        Self.trimConsoleEntries(
            &marsMessageEntries,
            totalUTF8Bytes: &marsMessagesUTF8Bytes,
            maxEntries: Self.maxConsoleEntries,
            maxBytes: Self.maxConsoleChars,
            trimmedTargetBytes: Self.trimmedConsoleChars
        )
        marsMessagesRevision &+= 1
    }

    public func clearMarsMessages(clearErrors: Bool = false) {
        marsMessageEntries.removeAll()
        marsMessagesUTF8Bytes = 0
        marsMessagesRevision &+= 1
        if clearErrors {
            errors = []
        }
    }

    public func appendRunIO(_ text: String, kind: ConsoleLineKind = .stdout) {
        guard !text.isEmpty else { return }
        let bounded = Self.utf8Tail(text, maxBytes: Self.maxConsoleChars)
        let segments = (kind == .stdout) ? Self.splitConsoleChunk(bounded) : [bounded]

        for seg in segments where !seg.isEmpty {
            let segBytes = seg.utf8.count
            if kind == .stdout,
               let last = runIOEntries.last,
               last.kind == .stdout,
               !last.text.hasSuffix("\n"),
               last.text.utf8.count + segBytes <= 1536 {
                runIOEntries[runIOEntries.count - 1] = ConsoleEntry(id: last.id, kind: .stdout, text: last.text + seg)
            } else {
                runIOEntries.append(ConsoleEntry(kind: kind, text: seg))
            }
            runIOUTF8Bytes += segBytes
        }

        Self.trimConsoleEntries(
            &runIOEntries,
            totalUTF8Bytes: &runIOUTF8Bytes,
            maxEntries: Self.maxConsoleEntries,
            maxBytes: Self.maxConsoleChars,
            trimmedTargetBytes: Self.trimmedConsoleChars
        )
        runIORevision &+= 1
    }

    public func clearRunIO() {
        runIOFlushTask?.cancel()
        runIOFlushTask = nil
        pendingRunIOBuffer.removeAll(keepingCapacity: false)
        runIOEntries.removeAll()
        runIOUTF8Bytes = 0
        runIORevision &+= 1
    }

    // MARK: - Execution State Application

    private func applyExecutionState(_ state: ExecutionStateSnapshot) {
        executionState = state
        if let written = state.lastWrittenDataAddress {
            let aligned = written & ~3
            changedDataAddresses = [aligned]
            if settings.dataSegmentHighlighting {
                // Unsigned 32-bit comparison so high kernel/MMIO addresses auto-page cleanly
                let uAligned = UInt32(bitPattern: Int32(truncatingIfNeeded: aligned))
                let uBase = UInt32(bitPattern: Int32(truncatingIfNeeded: dataSegmentBaseAddress))
                let (uEnd, overflow) = uBase.addingReportingOverflow(128 * 4)
                let inWindow = overflow ? (uAligned >= uBase) : (uAligned >= uBase && uAligned < uEnd)
                if !inWindow {
                    dataSegmentBaseAddress = aligned & ~0x1F
                }
            }
        } else {
            changedDataAddresses = []
        }
    }

    // MARK: - Persistence (Settings, Theme Store, Session & Recent Files)

    private func loadSavedSettings() {
        let ud = UserDefaults.standard

        if let storeJSON = ud.string(forKey: Self.udThemeStoreKey) {
            themeStore = MarsThemeStore.decodeJSON(storeJSON)
        }

        if let fam = ud.string(forKey: "mars.editorFontFamily"), !fam.isEmpty {
            settings.editorFontFamily = fam
        }
        if ud.object(forKey: "mars.editorFontSize") != nil {
            let fs = ud.double(forKey: "mars.editorFontSize")
            if fs >= 8.0 && fs <= 36.0 {
                settings.editorFontSize = fs
            }
        }
        if ud.object(forKey: "mars.editorTabSize") != nil {
            settings.editorTabSize = max(1, min(16, ud.integer(forKey: "mars.editorTabSize")))
        }
        if ud.object(forKey: "mars.showLineNumbers") != nil {
            settings.showLineNumbers = ud.bool(forKey: "mars.showLineNumbers")
        }
        if ud.object(forKey: "mars.highlightCurrentLine") != nil {
            settings.highlightCurrentLine = ud.bool(forKey: "mars.highlightCurrentLine")
        }
        if ud.object(forKey: "mars.autoIndent") != nil {
            settings.autoIndent = ud.bool(forKey: "mars.autoIndent")
        }
        if ud.object(forKey: "mars.popupInstructionGuidance") != nil {
            settings.popupInstructionGuidance = ud.bool(forKey: "mars.popupInstructionGuidance")
        }
        if ud.object(forKey: "mars.popupPrefixLength") != nil {
            settings.popupPrefixLength = max(1, min(8, ud.integer(forKey: "mars.popupPrefixLength")))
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
            settings.themeId = themeStore.resolved(id: tid).id
        }
        if let gs = ud.string(forKey: "mars.glassStyle"), let style = MarsGlassStyle(rawValue: gs) {
            settings.glassStyle = style
        }
        if let cs = ud.string(forKey: "mars.cursorStyle"), let style = MarsCursorStyle(rawValue: cs) {
            settings.cursorStyle = style
        }
        if let bm = ud.string(forKey: "mars.cursorBlinkMode"), let mode = MarsCursorBlinkMode(rawValue: bm) {
            settings.cursorBlinkMode = mode
        }
        if let ts = ud.string(forKey: "mars.cursorTrailStyle"), let style = MarsCursorTrailStyle(rawValue: ts) {
            settings.cursorTrailStyle = style
        }
        if let ks = ud.string(forKey: "mars.keystrokeFXStyle"), let style = MarsKeystrokeFXStyle(rawValue: ks) {
            settings.keystrokeFXStyle = style
        }
        if let gi = ud.string(forKey: "mars.cursorGlowIntensity"), let intensity = MarsCursorGlowIntensity(rawValue: gi) {
            settings.cursorGlowIntensity = intensity
        }
        if ud.object(forKey: "mars.typingEffectsEnabled") != nil {
            settings.typingEffectsEnabled = ud.bool(forKey: "mars.typingEffectsEnabled")
        }
        if ud.object(forKey: "mars.smoothCursorEnabled") != nil {
            settings.smoothCursorEnabled = ud.bool(forKey: "mars.smoothCursorEnabled")
        }
        if ud.object(forKey: "mars.cursorTrailEnabled") != nil {
            settings.cursorTrailEnabled = ud.bool(forKey: "mars.cursorTrailEnabled")
        }
        if ud.object(forKey: "mars.keystrokeGlowEnabled") != nil {
            settings.keystrokeGlowEnabled = ud.bool(forKey: "mars.keystrokeGlowEnabled")
        }
        if ud.object(forKey: "mars.activeLineGlowEnabled") != nil {
            settings.activeLineGlowEnabled = ud.bool(forKey: "mars.activeLineGlowEnabled")
        }
        if ud.object(forKey: "mars.cursorJumpPingEnabled") != nil {
            settings.cursorJumpPingEnabled = ud.bool(forKey: "mars.cursorJumpPingEnabled")
        }
        if ud.object(forKey: "mars.syntaxAdaptiveCaretEnabled") != nil {
            settings.syntaxAdaptiveCaretEnabled = ud.bool(forKey: "mars.syntaxAdaptiveCaretEnabled")
        }
        if ud.object(forKey: Self.udShowInspectorKey) != nil {
            showInspector = ud.bool(forKey: Self.udShowInspectorKey)
        }
        if ud.object(forKey: Self.udShowConsoleKey) != nil {
            showConsole = ud.bool(forKey: Self.udShowConsoleKey)
        }
        if ud.object(forKey: Self.udRunSpeedIndexKey) != nil {
            runSpeedIndex = MarsRunSpeed.clampedIndex(ud.integer(forKey: Self.udRunSpeedIndexKey))
        }
    }

    public func saveSessionState() {
        guard !isAutomatedQARun, !isRestoringSession else { return }
        let ud = UserDefaults.standard
        let savedPaths = documents.compactMap { $0.fileURL.map { Self.canonicalURL($0).path } }
        ud.set(savedPaths, forKey: Self.udSessionOpenFilesKey)
        if let activeURL = activeDocument?.fileURL {
            ud.set(Self.canonicalURL(activeURL).path, forKey: Self.udSessionActiveFileKey)
        } else {
            ud.removeObject(forKey: Self.udSessionActiveFileKey)
        }
        if let folder = workspaceFolderURL {
            ud.set(Self.canonicalURL(folder).path, forKey: Self.udSessionWorkspaceFolderKey)
        } else {
            ud.removeObject(forKey: Self.udSessionWorkspaceFolderKey)
        }
        ud.set(showInspector, forKey: Self.udShowInspectorKey)
        ud.set(showConsole, forKey: Self.udShowConsoleKey)
        ud.set(runSpeedIndex, forKey: Self.udRunSpeedIndexKey)
    }

    private func restoreSessionState() {
        let ud = UserDefaults.standard
        let fm = FileManager.default

        if let folderPath = ud.string(forKey: Self.udSessionWorkspaceFolderKey), !folderPath.isEmpty {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: folderPath, isDirectory: &isDir), isDir.boolValue {
                workspaceFolderURL = Self.canonicalURL(URL(fileURLWithPath: folderPath))
                refreshWorkspaceFolder()
            }
        }

        let savedPaths = ud.stringArray(forKey: Self.udSessionOpenFilesKey) ?? []
        var restoredDocs: [MarsDocument] = []
        for path in savedPaths {
            guard fm.fileExists(atPath: path) else { continue }
            let url = Self.canonicalURL(URL(fileURLWithPath: path))
            if restoredDocs.contains(where: { $0.fileURL.map { Self.isSameFile($0, url) } == true }) {
                continue
            }
            let modDate = Self.fileModificationDate(url)
            if let text = try? Self.readFileString(from: url) {
                let doc = MarsDocument(
                    title: url.lastPathComponent,
                    fileURL: url,
                    content: text,
                    isDirty: false,
                    lastKnownModificationDate: modDate,
                    lastKnownDiskContent: text,
                    isStarter: false,
                    externalModificationDetected: false
                )
                restoredDocs.append(doc)
            }
        }

        if !restoredDocs.isEmpty {
            documents = restoredDocs
            if let activePath = ud.string(forKey: Self.udSessionActiveFileKey) {
                let activeURL = Self.canonicalURL(URL(fileURLWithPath: activePath))
                if let match = restoredDocs.first(where: { $0.fileURL.map { Self.isSameFile($0, activeURL) } == true }) {
                    activeDocumentId = match.id
                } else {
                    activeDocumentId = restoredDocs.first?.id
                }
            } else {
                activeDocumentId = restoredDocs.first?.id
            }
        }
    }

    private func recordRecentFile(_ url: URL) {
        guard !isAutomatedQARun else { return }
        let canon = Self.canonicalURL(url)
        recentFileURLs.removeAll(where: { Self.isSameFile($0, canon) })
        recentFileURLs.insert(canon, at: 0)
        if recentFileURLs.count > 12 { recentFileURLs = Array(recentFileURLs.prefix(12)) }
        UserDefaults.standard.set(recentFileURLs.map(\.path), forKey: "mars.recentFiles")
        NSDocumentController.shared.noteNewRecentDocumentURL(canon)
    }

    public func clearRecentFiles() {
        recentFileURLs = []
        UserDefaults.standard.removeObject(forKey: "mars.recentFiles")
        NSDocumentController.shared.clearRecentDocuments(nil)
    }

    private func loadRecentFiles() {
        let paths = UserDefaults.standard.stringArray(forKey: "mars.recentFiles") ?? []
        var unique: [URL] = []
        for path in paths {
            guard FileManager.default.fileExists(atPath: path) else { continue }
            let canon = Self.canonicalURL(URL(fileURLWithPath: path))
            if !unique.contains(where: { Self.isSameFile($0, canon) }) {
                unique.append(canon)
            }
        }
        recentFileURLs = Array(unique.prefix(12))
    }
}
