import Foundation

public struct SendableJSON: @unchecked Sendable {
    public let dict: [String: Any]
    public init(_ dict: [String: Any] = [:]) { self.dict = dict }
    public subscript(_ key: String) -> Any? { dict[key] }
}

public enum MarsEngineError: LocalizedError, Sendable {
    case javaNotFound
    case backendJarNotFound(searched: [String])
    case notRunning
    case rpcFailure(String)
    case encodingError

    public var errorDescription: String? {
        switch self {
        case .javaNotFound:
            return "Java Runtime (JRE 8+) was not found. Install Java to run the MARS MIPS backend."
        case .backendJarNotFound(let paths):
            return "mars-backend.jar was not found. Searched: \(paths.joined(separator: ", "))"
        case .notRunning:
            return "MARS backend process is not running."
        case .rpcFailure(let msg):
            return msg
        case .encodingError:
            return "Failed to encode RPC request."
        }
    }
}

public enum MarsBackendEvent: Sendable {
    case ready(version: String)
    case runIO(String)
    case marsMessage(String)
    case stateTick(ExecutionStateSnapshot, textSegment: [TextSegmentRow]?)
    case runFinished(done: Bool, reason: String, errorMessage: String?, state: ExecutionStateSnapshot, textSegment: [TextSegmentRow]?)
    case inputRequest(PendingInputRequest)
    case dialogRequest(PendingDialogRequest)
    case mmioDisplay(charCode: Int, clear: Bool)
    case terminated(status: Int32)
}

/// Manages the real MARS 4.5 Java backend subprocess over private JSON-line stdio pipes.
public actor MarsEngineClient {
    private var process: Process?
    private var stdinHandle: FileHandle?
    private var nextId: Int = 1
    private var pendingRequests: [Int: CheckedContinuation<SendableJSON, Error>] = [:]
    private var eventContinuation: AsyncStream<MarsBackendEvent>.Continuation?
    private var readTask: Task<Void, Never>?

    public init() {}

    public func start() throws -> AsyncStream<MarsBackendEvent> {
        let javaPath = try Self.locateJavaBinary()
        let jarPath = try Self.locateBackendJar()

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: javaPath)
        proc.arguments = [
            "-Dapple.awt.UIElement=true",
            "-Xms64m",
            "-Xmx512m",
            "-jar",
            jarPath
        ]

        let inPipe = Pipe()
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        let stream = AsyncStream<MarsBackendEvent> { continuation in
            self.eventContinuation = continuation
        }

        try proc.run()
        self.process = proc
        self.stdinHandle = inPipe.fileHandleForWriting

        // Background stdout/stderr JSON-line readers on dedicated GCD queues
        // feeding FIFO AsyncStreams so Swift's cooperative pool is never blocked
        // and event ordering is strictly preserved.
        let outHandle = outPipe.fileHandleForReading
        let errHandle = errPipe.fileHandleForReading

        var lineCont: AsyncStream<Data>.Continuation!
        let lineStream = AsyncStream<Data> { lineCont = $0 }
        let capturedLineCont = lineCont!

        DispatchQueue(label: "edu.mars.mips.engine.stderr", qos: .utility).async { [weak self] in
            var errBuf = Data()
            while true {
                let chunk = errHandle.availableData
                if chunk.isEmpty { break }
                errBuf.append(chunk)
                if let text = String(data: errBuf, encoding: .utf8), text.contains("\n") {
                    errBuf.removeAll(keepingCapacity: true)
                    let captured = text
                    Task { await self?.emitEvent(.marsMessage(captured)) }
                }
            }
        }

        DispatchQueue(label: "edu.mars.mips.engine.stdout", qos: .userInitiated).async {
            var buffer = Data()
            while true {
                let chunk = outHandle.availableData
                if chunk.isEmpty { break }
                buffer.append(chunk)
                while let nlRange = buffer.range(of: Data([0x0A])) {
                    let lineData = buffer.subdata(in: 0..<nlRange.lowerBound)
                    buffer.removeSubrange(0..<nlRange.upperBound)
                    guard !lineData.isEmpty else { continue }
                    capturedLineCont.yield(lineData)
                }
            }
            capturedLineCont.finish()
        }

        self.readTask = Task { [weak self] in
            for await lineData in lineStream {
                await self?.handleLineData(lineData)
            }
            let status: Int32 = await withCheckedContinuation { cont in
                DispatchQueue.global(qos: .utility).async {
                    proc.waitUntilExit()
                    cont.resume(returning: proc.terminationStatus)
                }
            }
            await self?.handleTermination(status: status)
        }

        return stream
    }

    public func stopProcess() {
        if let proc = process, proc.isRunning {
            Task {
                _ = try? await call("shutdown", params: SendableJSON())
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) {
                if proc.isRunning { proc.terminate() }
            }
        }
        readTask?.cancel()
        readTask = nil
        process = nil
        stdinHandle = nil
    }

    public func call(_ method: String, params: SendableJSON = SendableJSON()) async throws -> SendableJSON {
        guard let stdinHandle, let proc = process, proc.isRunning else {
            throw MarsEngineError.notRunning
        }
        let reqId = nextId
        nextId += 1
        let payload: [String: Any] = [
            "id": reqId,
            "method": method,
            "params": params.dict
        ]
        guard let jsonData = try? JSONSerialization.data(withJSONObject: payload, options: []) else {
            throw MarsEngineError.encodingError
        }
        var lineData = jsonData
        lineData.append(0x0A)

        return try await withCheckedThrowingContinuation { continuation in
            pendingRequests[reqId] = continuation
            do {
                try stdinHandle.write(contentsOf: lineData)
            } catch {
                pendingRequests.removeValue(forKey: reqId)
                continuation.resume(throwing: error)
            }
        }
    }

    private func emitEvent(_ event: MarsBackendEvent) {
        eventContinuation?.yield(event)
    }

    private func handleTermination(status: Int32) {
        let pending = pendingRequests
        pendingRequests.removeAll()
        for (_, cont) in pending {
            cont.resume(throwing: MarsEngineError.notRunning)
        }
        eventContinuation?.yield(.terminated(status: status))
        eventContinuation?.finish()
    }

    private func handleLineData(_ data: Data) {
        guard let obj = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] else {
            return
        }

        // Response to a pending RPC request
        if let id = obj["id"] as? Int, let cont = pendingRequests.removeValue(forKey: id) {
            let ok = (obj["ok"] as? Bool) ?? false
            if ok {
                let res = (obj["result"] as? [String: Any]) ?? [:]
                cont.resume(returning: SendableJSON(res))
            } else {
                let msg = (obj["error"] as? String) ?? "MARS backend error"
                cont.resume(throwing: MarsEngineError.rpcFailure(msg))
            }
            return
        }

        // Unsolicited async event from MARS backend
        guard let evName = obj["event"] as? String else { return }
        switch evName {
        case "ready":
            emitEvent(.ready(version: (obj["version"] as? String) ?? "4.5"))
        case "run_io":
            emitEvent(.runIO((obj["text"] as? String) ?? ""))
        case "mars_message":
            emitEvent(.marsMessage((obj["text"] as? String) ?? ""))
        case "state_tick":
            if let stDict = obj["state"] as? [String: Any] {
                let textSeg = (obj["textSegment"] as? [[String: Any]]).map(Self.parseTextSegment)
                emitEvent(.stateTick(Self.parseState(stDict), textSegment: textSeg))
            }
        case "run_finished":
            let done = (obj["done"] as? Bool) ?? false
            let reason = (obj["reason"] as? String) ?? "NORMAL_TERMINATION"
            let errMsg = obj["errorMessage"] as? String
            let state = Self.parseState((obj["state"] as? [String: Any]) ?? [:])
            let textSeg = (obj["textSegment"] as? [[String: Any]]).map(Self.parseTextSegment)
            emitEvent(.runFinished(done: done, reason: reason, errorMessage: errMsg, state: state, textSegment: textSeg))
        case "input_request":
            let req = PendingInputRequest(
                requestId: (obj["requestId"] as? Int) ?? 0,
                kind: (obj["kind"] as? String) ?? "string",
                prompt: (obj["prompt"] as? String) ?? "Enter input:",
                maxLength: (obj["maxLength"] as? Int) ?? -1,
                popup: (obj["popup"] as? Bool) ?? false
            )
            emitEvent(.inputRequest(req))
        case "dialog_request":
            let req = PendingDialogRequest(
                requestId: (obj["requestId"] as? Int) ?? 0,
                kind: (obj["kind"] as? String) ?? "message",
                expectedKind: (obj["expectedKind"] as? String) ?? "string",
                message: (obj["message"] as? String) ?? "",
                messageType: (obj["messageType"] as? Int) ?? 1
            )
            emitEvent(.dialogRequest(req))
        case "mmio_display":
            let ch = (obj["charCode"] as? Int) ?? 0
            let clr = (obj["clear"] as? Bool) ?? false
            emitEvent(.mmioDisplay(charCode: ch, clear: clr))
        default:
            break
        }
    }

    // MARK: - Locators

    public static func locateJavaBinary() throws -> String {
        let fm = FileManager.default
        var candidates: [String] = []
        if let resURL = Bundle.main.resourceURL {
            candidates.append(resURL.appendingPathComponent("jre/Contents/Home/bin/java").path)
            candidates.append(resURL.appendingPathComponent("jre/bin/java").path)
        }
        if let envHome = ProcessInfo.processInfo.environment["JAVA_HOME"], !envHome.isEmpty {
            candidates.append(envHome + "/bin/java")
        }
        // Prefer native Apple Silicon (arm64) JVMs first (Homebrew ARM64, installed JVMs, JRE)
        candidates.append(contentsOf: [
            "/opt/homebrew/opt/openjdk/bin/java",
            "/opt/homebrew/opt/openjdk@21/bin/java",
            "/opt/homebrew/opt/openjdk@17/bin/java"
        ])
        if let jvms = try? fm.contentsOfDirectory(atPath: "/Library/Java/JavaVirtualMachines") {
            for jvm in jvms.sorted().reversed() {
                candidates.append("/Library/Java/JavaVirtualMachines/\(jvm)/Contents/Home/bin/java")
            }
        }
        candidates.append(contentsOf: [
            "/Library/Internet Plug-Ins/JavaAppletPlugin.plugin/Contents/Home/bin/java",
            "/usr/local/opt/openjdk/bin/java"
        ])
        candidates.append("/usr/bin/java")

        for path in candidates {
            if fm.isExecutableFile(atPath: path) {
                return path
            }
        }
        throw MarsEngineError.javaNotFound
    }

    public static func locateBackendJar() throws -> String {
        let fm = FileManager.default
        var searched: [String] = []
        if let resURL = Bundle.main.resourceURL {
            let p = resURL.appendingPathComponent("mars-backend.jar").path
            searched.append(p)
            if fm.fileExists(atPath: p) { return p }
        }
        let execDir = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
        let relativeCandidates = [
            execDir.appendingPathComponent("../Resources/mars-backend.jar").standardized.path,
            execDir.appendingPathComponent("mars-backend.jar").path,
            fm.currentDirectoryPath + "/MarsApp/Resources/mars-backend.jar",
            fm.currentDirectoryPath + "/Resources/mars-backend.jar"
        ]
        for p in relativeCandidates {
            searched.append(p)
            if fm.fileExists(atPath: p) { return p }
        }
        throw MarsEngineError.backendJarNotFound(searched: searched)
    }

    // MARK: - JSON Parsing Helpers

    public static func parseTextSegment(_ list: [[String: Any]]) -> [TextSegmentRow] {
        list.map { d in
            TextSegmentRow(
                address: (d["address"] as? Int) ?? 0,
                code: (d["code"] as? Int) ?? 0,
                basic: (d["basic"] as? String) ?? "",
                source: (d["source"] as? String) ?? "",
                sourceLine: (d["sourceLine"] as? Int) ?? 0,
                sourceFile: (d["sourceFile"] as? String) ?? ""
            )
        }
    }

    public static func parseLabels(_ list: [[String: Any]]) -> [LabelSymbol] {
        list.map { d in
            LabelSymbol(
                name: (d["name"] as? String) ?? "",
                address: (d["address"] as? Int) ?? 0,
                isData: (d["isData"] as? Bool) ?? false,
                scope: (d["scope"] as? String) ?? "global"
            )
        }
    }

    public static func parseMemoryMap(_ d: [String: Any]) -> ActiveMemoryMap {
        var m = ActiveMemoryMap()
        if let id = d["id"] as? String { m.id = id }
        if let name = d["name"] as? String { m.name = name }
        if let v = d["textBase"] as? Int { m.textBase = v }
        if let v = d["dataBase"] as? Int { m.dataBase = v }
        if let v = d["dataSegmentBase"] as? Int { m.dataSegmentBase = v }
        if let v = d["externBase"] as? Int { m.externBase = v }
        if let v = d["globalPointer"] as? Int { m.globalPointer = v }
        if let v = d["heapBase"] as? Int { m.heapBase = v }
        if let v = d["stackPointer"] as? Int { m.stackPointer = v }
        if let v = d["stackBase"] as? Int { m.stackBase = v }
        if let v = d["kernelTextBase"] as? Int { m.kernelTextBase = v }
        if let v = d["kernelDataBase"] as? Int { m.kernelDataBase = v }
        if let v = d["exceptionHandler"] as? Int { m.exceptionHandler = v }
        if let v = d["mmioBase"] as? Int { m.mmioBase = v }
        return m
    }

    public static func parseTelemetry(_ d: [String: Any]) -> TelemetrySnapshot {
        var t = TelemetrySnapshot()
        t.totalInstructions = (d["totalInstructions"] as? Int) ?? 0
        t.countR = (d["countR"] as? Int) ?? 0
        t.countI = (d["countI"] as? Int) ?? 0
        t.countJ = (d["countJ"] as? Int) ?? 0
        t.catAlu = (d["catAlu"] as? Int) ?? 0
        t.catJump = (d["catJump"] as? Int) ?? 0
        t.catBranch = (d["catBranch"] as? Int) ?? 0
        t.catMemory = (d["catMemory"] as? Int) ?? 0
        t.catOther = (d["catOther"] as? Int) ?? 0
        t.cacheAccesses = (d["cacheAccesses"] as? Int) ?? 0
        t.cacheHits = (d["cacheHits"] as? Int) ?? 0
        t.cacheMisses = (d["cacheMisses"] as? Int) ?? 0
        t.sevenSegLeft = (d["sevenSegLeft"] as? Int) ?? 0
        t.sevenSegRight = (d["sevenSegRight"] as? Int) ?? 0
        t.mmioDisplayText = (d["mmioDisplayText"] as? String) ?? ""
        return t
    }

    public static func parseState(_ d: [String: Any]) -> ExecutionStateSnapshot {
        var st = ExecutionStateSnapshot()
        st.assembled = (d["assembled"] as? Bool) ?? false
        st.running = (d["running"] as? Bool) ?? false
        st.started = (d["started"] as? Bool) ?? false
        st.reset = (d["reset"] as? Bool) ?? true
        st.pc = (d["pc"] as? Int) ?? 0x00400000
        st.lastExecutedPC = (d["lastExecutedPC"] as? Int) ?? -1
        st.inDelaySlot = (d["inDelaySlot"] as? Bool) ?? false
        st.canBackstep = (d["canBackstep"] as? Bool) ?? false
        st.lastWrittenDataAddress = d["lastWrittenDataAddress"] as? Int

        if let gprs = d["gpr"] as? [[String: Any]] {
            st.gpr = gprs.map { r in
                RegisterItem(
                    number: (r["number"] as? Int) ?? 0,
                    name: (r["name"] as? String) ?? "",
                    value: (r["value"] as? Int) ?? 0
                )
            }
        }
        if let cp0s = d["cp0"] as? [[String: Any]] {
            st.cp0 = cp0s.map { r in
                RegisterItem(
                    number: (r["number"] as? Int) ?? 0,
                    name: (r["name"] as? String) ?? "",
                    value: (r["value"] as? Int) ?? 0
                )
            }
        }
        if let cp1s = d["cp1"] as? [[String: Any]] {
            st.cp1 = cp1s.map { r in
                CP1RegisterItem(
                    number: (r["number"] as? Int) ?? 0,
                    name: (r["name"] as? String) ?? "",
                    rawInt: (r["rawInt"] as? Int) ?? 0,
                    floatValue: (r["floatValue"] as? String) ?? "0.0",
                    doubleRawHex: (r["doubleRawHex"] as? String) ?? "",
                    doubleValue: (r["doubleValue"] as? String) ?? ""
                )
            }
        }
        if let flags = d["cp1Flags"] as? [Bool] {
            st.cp1Flags = flags
        }
        if let cg = d["changedGpr"] as? [Int] { st.changedGpr = Set(cg) }
        if let c0 = d["changedCp0"] as? [Int] { st.changedCp0 = Set(c0) }
        if let c1 = d["changedCp1"] as? [Int] { st.changedCp1 = Set(c1) }
        if let mm = d["currentMemoryConfig"] as? [String: Any] { st.memoryMap = parseMemoryMap(mm) }
        if let tel = d["telemetry"] as? [String: Any] { st.telemetry = parseTelemetry(tel) }
        return st
    }
}
