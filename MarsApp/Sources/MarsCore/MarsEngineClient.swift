import Foundation
import Darwin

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
            return "MARS's bundled Java runtime is missing and no fallback Java Runtime (JRE 8+) was found on this Mac. Reinstall MARS.app or install Java to run the MARS MIPS backend."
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
    case clearRunIO
    case marsMessage(String)
    case stateTick(ExecutionStateSnapshot, textSegment: [TextSegmentRow]?, runId: Int?)
    case runProgress(totalInstructions: Int, runId: Int?)
    case runFinished(
        done: Bool,
        reason: String,
        errorMessage: String?,
        state: ExecutionStateSnapshot,
        textSegment: [TextSegmentRow]?,
        exitCode: Int?,
        runId: Int?
    )
    case inputRequest(PendingInputRequest)
    case dialogRequest(PendingDialogRequest)
    case mmioDisplay(text: String, clear: Bool)
    case terminated(status: Int32)
}

/// O(N) cursor-based newline framer for incremental pipe chunks (avoids O(N^2) head removals).
public struct NewlineByteFramer: Sendable {
    private var buffer = Data()
    private var readOffset: Int = 0
    private var scanOffset: Int = 0

    public init() {}

    public mutating func append(_ chunk: Data) -> [Data] {
        guard !chunk.isEmpty else { return [] }
        buffer.append(chunk)
        var lines: [Data] = []
        while scanOffset < buffer.count,
              let nlIdx = buffer[scanOffset...].firstIndex(of: 0x0A) {
            var lineEnd = nlIdx
            if lineEnd > readOffset && buffer[lineEnd - 1] == 0x0D {
                lineEnd -= 1
            }
            if lineEnd > readOffset {
                lines.append(Data(buffer[readOffset..<lineEnd]))
            }
            readOffset = nlIdx + 1
            scanOffset = readOffset
        }
        scanOffset = buffer.count

        if readOffset == buffer.count {
            buffer.removeAll(keepingCapacity: true)
            readOffset = 0
            scanOffset = 0
        } else if readOffset >= 65_536 && readOffset * 2 >= buffer.count {
            buffer.removeSubrange(0..<readOffset)
            scanOffset -= readOffset
            readOffset = 0
        }
        return lines
    }

    public mutating func flushRemaining() -> Data? {
        guard readOffset < buffer.count else {
            buffer.removeAll(keepingCapacity: false)
            readOffset = 0
            scanOffset = 0
            return nil
        }
        var end = buffer.count
        if end > readOffset && buffer[end - 1] == 0x0D {
            end -= 1
        }
        let trailing = end > readOffset ? Data(buffer[readOffset..<end]) : nil
        buffer.removeAll(keepingCapacity: false)
        readOffset = 0
        scanOffset = 0
        return trailing
    }
}

/// Pull-based bounded coalescing event queue bridging high-rate backend stdout
/// events to SwiftUI's `@MainActor` consumer without unbounded buffering or
/// head-of-line blocking of lifecycle events like `run_finished`.
public final class CoalescingEventRelay: @unchecked Sendable {
    private let lock = NSLock()
    private var queue: [MarsBackendEvent] = []
    private var waiter: CheckedContinuation<MarsBackendEvent?, Never>? = nil
    private var finished: Bool = false

    public let maxCoalescedRunIOBytes: Int
    public let maxCoalescedMMIOChars: Int

    public init(maxCoalescedRunIOBytes: Int = 300_000, maxCoalescedMMIOChars: Int = 65_536) {
        self.maxCoalescedRunIOBytes = max(1024, maxCoalescedRunIOBytes)
        self.maxCoalescedMMIOChars = max(256, maxCoalescedMMIOChars)
    }

    public func enqueue(_ event: MarsBackendEvent) {
        var immediateWaiter: CheckedContinuation<MarsBackendEvent?, Never>? = nil
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        if let cont = waiter {
            waiter = nil
            immediateWaiter = cont
            lock.unlock()
            immediateWaiter?.resume(returning: event)
            return
        }

        switch event {
        case .runIO(let newText):
            if let last = queue.last, case .runIO(let prevText) = last {
                let merged = Self.appendKeepingUTF8Tail(prevText, newText, maxBytes: maxCoalescedRunIOBytes)
                queue[queue.count - 1] = .runIO(merged)
            } else {
                let capped = Self.keepUTF8Tail(newText, maxBytes: maxCoalescedRunIOBytes)
                queue.append(.runIO(capped))
            }
        case .clearRunIO:
            while let last = queue.last, case .runIO = last {
                queue.removeLast()
            }
            queue.append(.clearRunIO)
        case .mmioDisplay(let newText, let clear):
            if clear {
                while let last = queue.last, case .mmioDisplay(_, false) = last {
                    queue.removeLast()
                }
                queue.append(.mmioDisplay(text: newText, clear: true))
            } else if let last = queue.last, case .mmioDisplay(let prevText, false) = last {
                var merged = prevText + newText
                if merged.count > maxCoalescedMMIOChars {
                    merged = String(merged.suffix(maxCoalescedMMIOChars))
                }
                queue[queue.count - 1] = .mmioDisplay(text: merged, clear: false)
            } else {
                var capped = newText
                if capped.count > maxCoalescedMMIOChars {
                    capped = String(capped.suffix(maxCoalescedMMIOChars))
                }
                queue.append(.mmioDisplay(text: capped, clear: false))
            }
        case .stateTick(let st, let textSeg, let runId):
            if textSeg == nil, let last = queue.last, case .stateTick(_, nil, _) = last {
                queue[queue.count - 1] = .stateTick(st, textSegment: nil, runId: runId)
            } else {
                queue.append(event)
            }
        case .runProgress:
            if let last = queue.last, case .runProgress = last {
                queue[queue.count - 1] = event
            } else {
                queue.append(event)
            }
        default:
            queue.append(event)
        }
        lock.unlock()
    }

    public func next() async -> MarsBackendEvent? {
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (cont: CheckedContinuation<MarsBackendEvent?, Never>) in
                lock.lock()
                if !queue.isEmpty {
                    let item = queue.removeFirst()
                    lock.unlock()
                    cont.resume(returning: item)
                    return
                }
                if finished || Task.isCancelled {
                    lock.unlock()
                    cont.resume(returning: nil)
                    return
                }
                waiter = cont
                lock.unlock()
            }
        } onCancel: {
            lock.lock()
            let cont = waiter
            waiter = nil
            lock.unlock()
            cont?.resume(returning: nil)
        }
    }

    public func finish(discardQueued: Bool = false) {
        lock.lock()
        finished = true
        if discardQueued {
            queue.removeAll(keepingCapacity: false)
        }
        let cont = waiter
        waiter = nil
        lock.unlock()
        cont?.resume(returning: nil)
    }

    public func makeStream() -> AsyncStream<MarsBackendEvent> {
        AsyncStream { [self] in
            await self.next()
        } onCancel: { [self] in
            self.finish(discardQueued: true)
        }
    }

    private static func keepUTF8Tail(_ text: String, maxBytes: Int) -> String {
        let utf8 = text.utf8
        guard utf8.count > maxBytes else { return text }
        var idx = utf8.index(utf8.endIndex, offsetBy: -maxBytes)
        // Advance to a valid Character boundary so we never split a grapheme/scalar
        while idx < text.endIndex && idx.samePosition(in: text) == nil {
            idx = utf8.index(after: idx)
        }
        return String(text[idx...])
    }

    private static func appendKeepingUTF8Tail(_ existing: String, _ addition: String, maxBytes: Int) -> String {
        let addBytes = addition.utf8.count
        if addBytes >= maxBytes {
            return keepUTF8Tail(addition, maxBytes: maxBytes)
        }
        let total = existing.utf8.count + addBytes
        if total <= maxBytes {
            return existing + addition
        }
        let keepFromExisting = maxBytes - addBytes
        return keepUTF8Tail(existing, maxBytes: keepFromExisting) + addition
    }
}

/// Lock-protected RPC transport state allowing out-of-band stdin writes and
/// immediate stdout RPC resolution without waiting on actor hops or UI event queues.
private final class RPCTransportState: @unchecked Sendable {
    private let lock = NSLock()
    private let writeLock = NSLock()

    private var sessionId: UInt64 = 0
    private var nextId: Int = 1
    private var process: Process?
    private var stdinHandle: FileHandle?
    private var pendingRequests: [Int: CheckedContinuation<SendableJSON, Error>] = [:]
    private var activeRelay: CoalescingEventRelay?

    func beginSession(process: Process, stdinHandle: FileHandle, relay: CoalescingEventRelay) -> UInt64 {
        lock.lock()
        sessionId &+= 1
        let sid = sessionId
        self.process = process
        self.stdinHandle = stdinHandle
        self.activeRelay = relay
        lock.unlock()
        return sid
    }

    func currentSessionId() -> UInt64 {
        lock.lock()
        let sid = sessionId
        lock.unlock()
        return sid
    }

    func isActiveSession(_ sid: UInt64) -> Bool {
        lock.lock()
        let ok = (sid == sessionId)
        lock.unlock()
        return ok
    }

    func hasActiveSession() -> Bool {
        lock.lock()
        let active = (process != nil || activeRelay != nil)
        lock.unlock()
        return active
    }

    func relay(forSession sid: UInt64) -> CoalescingEventRelay? {
        lock.lock()
        let r = (sid == sessionId) ? activeRelay : nil
        lock.unlock()
        return r
    }

    func enqueueEvent(_ event: MarsBackendEvent, session sid: UInt64) {
        if let relay = relay(forSession: sid) {
            relay.enqueue(event)
        }
    }

    func allocateAndRegister(
        continuation: CheckedContinuation<SendableJSON, Error>
    ) -> (reqId: Int, stdin: FileHandle)? {
        lock.lock()
        guard let stdin = stdinHandle, let proc = process, proc.isRunning else {
            lock.unlock()
            continuation.resume(throwing: MarsEngineError.notRunning)
            return nil
        }
        if Task.isCancelled {
            lock.unlock()
            continuation.resume(throwing: CancellationError())
            return nil
        }
        let reqId = nextId
        nextId += 1
        pendingRequests[reqId] = continuation
        lock.unlock()
        return (reqId, stdin)
    }

    func writeLine(_ data: Data, to handle: FileHandle) throws {
        writeLock.lock()
        defer { writeLock.unlock() }
        try handle.write(contentsOf: data)
    }

    func resolve(id: Int, session sid: UInt64, result: Result<SendableJSON, Error>) -> Bool {
        lock.lock()
        guard sid == sessionId, let cont = pendingRequests.removeValue(forKey: id) else {
            lock.unlock()
            return false
        }
        lock.unlock()
        switch result {
        case .success(let val):
            cont.resume(returning: val)
        case .failure(let err):
            cont.resume(throwing: err)
        }
        return true
    }

    func failRequest(id: Int, error: Error) {
        lock.lock()
        let cont = pendingRequests.removeValue(forKey: id)
        lock.unlock()
        cont?.resume(throwing: error)
    }

    func takeAllForStop() -> (process: Process?, stdin: FileHandle?, relay: CoalescingEventRelay?, pending: [Int: CheckedContinuation<SendableJSON, Error>]) {
        lock.lock()
        sessionId &+= 1
        let oldProc = process
        let oldStdin = stdinHandle
        let oldRelay = activeRelay
        let oldPending = pendingRequests
        process = nil
        stdinHandle = nil
        activeRelay = nil
        pendingRequests.removeAll()
        lock.unlock()
        return (oldProc, oldStdin, oldRelay, oldPending)
    }

    func handleTermination(status: Int32, session sid: UInt64) -> Bool {
        lock.lock()
        guard sid == sessionId else {
            lock.unlock()
            return false
        }
        process = nil
        stdinHandle = nil
        let pending = pendingRequests
        pendingRequests.removeAll()
        let relay = activeRelay
        activeRelay = nil
        lock.unlock()

        for (_, cont) in pending {
            cont.resume(throwing: MarsEngineError.notRunning)
        }
        relay?.enqueue(.terminated(status: status))
        relay?.finish(discardQueued: false)
        return true
    }
}

/// Thread-safe handle allowing synchronous cleanup from `applicationWillTerminate`.
private final class ActiveProcessHandle: @unchecked Sendable {
    private let lock = NSLock()
    private var pid: Int32 = 0
    private var stdinFD: Int32 = -1

    func set(pid: Int32, stdinFD: Int32) {
        lock.lock()
        self.pid = pid
        self.stdinFD = stdinFD
        lock.unlock()
    }

    func clear(matchingPid: Int32? = nil) {
        lock.lock()
        if matchingPid == nil || self.pid == matchingPid {
            self.pid = 0
            self.stdinFD = -1
        }
        lock.unlock()
    }

    func takeForImmediateExit() -> (pid: Int32, stdinFD: Int32) {
        lock.lock()
        let out = (self.pid, self.stdinFD)
        self.pid = 0
        self.stdinFD = -1
        lock.unlock()
        return out
    }
}

/// Manages the real MARS 4.5 Java backend subprocess over private JSON-line stdio pipes.
public actor MarsEngineClient {
    private let transport = RPCTransportState()
    private let activeHandle = ActiveProcessHandle()
    public private(set) var isUsingBundledRuntime: Bool = false

    public init() {}

    public func start() throws -> AsyncStream<MarsBackendEvent> {
        // Stop any prior running process cleanly before launching a new session
        if transport.hasActiveSession() {
            stopProcess()
        }

        let bundledJavaURL = Self.locateBundledRuntimeJava()
        let javaPath: String
        if let bundledJavaURL {
            javaPath = bundledJavaURL.path
            self.isUsingBundledRuntime = true
        } else {
            javaPath = try Self.locateJavaBinary()
            self.isUsingBundledRuntime = false
        }
        let jarPath = try Self.locateBackendJar()

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: javaPath)
        if let bundledJavaURL {
            let runtimeRootURL = bundledJavaURL
                .deletingLastPathComponent()
                .deletingLastPathComponent()
            var env = ProcessInfo.processInfo.environment
            env["JAVA_HOME"] = runtimeRootURL.path
            env.removeValue(forKey: "JAVA_TOOL_OPTIONS")
            env.removeValue(forKey: "_JAVA_OPTIONS")
            env.removeValue(forKey: "JDK_JAVA_OPTIONS")
            proc.environment = env
        }
        proc.arguments = [
            "-Dfile.encoding=UTF-8",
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

        // Prevent SIGPIPE crashes if the child process exits while Swift writes to stdin
        let writeFD = inPipe.fileHandleForWriting.fileDescriptor
        _ = fcntl(writeFD, F_SETNOSIGPIPE, 1)

        let relay = CoalescingEventRelay()
        let stream = relay.makeStream()

        try proc.run()
        let mySession = transport.beginSession(
            process: proc,
            stdinHandle: inPipe.fileHandleForWriting,
            relay: relay
        )
        let pid = proc.processIdentifier
        self.activeHandle.set(pid: pid, stdinFD: writeFD)

        let outHandle = outPipe.fileHandleForReading
        let errHandle = errPipe.fileHandleForReading
        let transportRef = self.transport
        let activeHandleRef = self.activeHandle

        // Dedicated stderr reader queue
        DispatchQueue(label: "edu.mars.mips.engine.stderr", qos: .utility).async {
            var framer = NewlineByteFramer()
            while true {
                let chunk = errHandle.availableData
                if chunk.isEmpty { break }
                for lineData in framer.append(chunk) {
                    let line = String(decoding: lineData, as: UTF8.self) + "\n"
                    transportRef.enqueueEvent(.marsMessage(line), session: mySession)
                }
            }
            if let trailing = framer.flushRemaining(), !trailing.isEmpty {
                let line = String(decoding: trailing, as: UTF8.self) + "\n"
                transportRef.enqueueEvent(.marsMessage(line), session: mySession)
            }
        }

        // Dedicated serial stdout reader + JSON decoder + immediate RPC resolver.
        // Parsing and RPC completion run here (off the actor and off @MainActor) so
        // urgent RPCs like `stop` / `pause` resolve immediately even under heavy output.
        DispatchQueue(label: "edu.mars.mips.engine.stdout", qos: .userInitiated).async {
            var framer = NewlineByteFramer()
            while true {
                let chunk = outHandle.availableData
                if chunk.isEmpty { break }
                let lines = framer.append(chunk)
                for lineData in lines {
                    Self.processIncomingLineData(lineData, session: mySession, transport: transportRef)
                }
            }
            if let trailing = framer.flushRemaining(), !trailing.isEmpty {
                Self.processIncomingLineData(trailing, session: mySession, transport: transportRef)
            }
            proc.waitUntilExit()
            let status = proc.terminationStatus
            activeHandleRef.clear(matchingPid: pid)
            _ = transportRef.handleTermination(status: status, session: mySession)
        }

        return stream
    }

    public func stopProcess() {
        let (oldProc, oldStdin, oldRelay, oldPending) = transport.takeAllForStop()

        if let oldProc {
            activeHandle.clear(matchingPid: oldProc.processIdentifier)
        } else {
            activeHandle.clear()
        }

        // Send graceful shutdown command BEFORE closing stdin
        if let oldStdin {
            if oldProc?.isRunning == true {
                let shutdownPayload = Data("{\"id\":0,\"method\":\"shutdown\",\"params\":{}}\n".utf8)
                try? transport.writeLine(shutdownPayload, to: oldStdin)
            }
            try? oldStdin.close()
        }

        if let oldProc, oldProc.isRunning {
            let pid = oldProc.processIdentifier
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.3) {
                if oldProc.isRunning {
                    oldProc.terminate()
                }
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5) {
                    if oldProc.isRunning {
                        _ = Darwin.kill(pid, SIGKILL)
                    }
                }
            }
        }

        for (_, cont) in oldPending {
            cont.resume(throwing: MarsEngineError.notRunning)
        }
        oldRelay?.finish(discardQueued: true)
    }

    /// Synchronous shutdown entry point safe to invoke directly from `applicationWillTerminate`.
    nonisolated public func terminateImmediatelyForAppExit() {
        let (pid, stdinFD) = activeHandle.takeForImmediateExit()
        if stdinFD >= 0 {
            let msg = "{\"id\":0,\"method\":\"shutdown\",\"params\":{}}\n"
            msg.withCString { ptr in
                _ = Darwin.write(stdinFD, ptr, strlen(ptr))
            }
            _ = Darwin.close(stdinFD)
        }
        guard pid > 0 else { return }
        _ = Darwin.kill(pid, SIGTERM)
        var status: Int32 = 0
        for _ in 0..<20 {
            let waited = Darwin.waitpid(pid, &status, WNOHANG)
            if waited == pid || waited == -1 {
                return
            }
            Darwin.usleep(10_000) // 10ms, total up to 200ms
        }
        _ = Darwin.kill(pid, SIGKILL)
        _ = Darwin.waitpid(pid, &status, WNOHANG)
    }

    /// Out-of-band RPC call: writes to stdin and registers its continuation without
    /// waiting on actor serialization or UI event draining.
    nonisolated public func call(_ method: String, params: SendableJSON = SendableJSON()) async throws -> SendableJSON {
        let transportRef = self.transport
        let idBox = RequestIdBox()

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard let (reqId, stdinHandle) = transportRef.allocateAndRegister(continuation: continuation) else {
                    return
                }
                idBox.set(reqId)
                let payload: [String: Any] = [
                    "id": reqId,
                    "method": method,
                    "params": params.dict
                ]
                guard let jsonData = try? JSONSerialization.data(withJSONObject: payload, options: []) else {
                    transportRef.failRequest(id: reqId, error: MarsEngineError.encodingError)
                    return
                }
                var lineData = jsonData
                lineData.append(0x0A)
                do {
                    try transportRef.writeLine(lineData, to: stdinHandle)
                } catch {
                    transportRef.failRequest(id: reqId, error: error)
                }
            }
        } onCancel: {
            if let rid = idBox.get() {
                transportRef.failRequest(id: rid, error: CancellationError())
            }
        }
    }

    private static func processIncomingLineData(_ data: Data, session: UInt64, transport: RPCTransportState) {
        guard transport.isActiveSession(session) else { return }
        let obj: [String: Any]
        do {
            guard let parsed = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] else {
                let rawPreview = String(decoding: data.prefix(200), as: UTF8.self)
                transport.enqueueEvent(.marsMessage("[MARS Engine] Non-object JSON message from backend: \(rawPreview)\n"), session: session)
                return
            }
            obj = parsed
        } catch {
            let rawPreview = String(decoding: data.prefix(200), as: UTF8.self)
            transport.enqueueEvent(.marsMessage("[MARS Engine] Failed to decode backend JSON (\(error.localizedDescription)): \(rawPreview)\n"), session: session)
            return
        }

        // Response to a pending RPC request — resolves immediately!
        if let id = obj["id"] as? Int {
            let ok = (obj["ok"] as? Bool) ?? false
            if ok {
                let res = (obj["result"] as? [String: Any]) ?? [:]
                _ = transport.resolve(id: id, session: session, result: .success(SendableJSON(res)))
            } else {
                let msg = (obj["error"] as? String) ?? "MARS backend error"
                _ = transport.resolve(id: id, session: session, result: .failure(MarsEngineError.rpcFailure(msg)))
            }
            return
        }

        // Unsolicited async event from MARS backend
        guard let evName = obj["event"] as? String else { return }
        switch evName {
        case "ready":
            transport.enqueueEvent(.ready(version: (obj["version"] as? String) ?? "4.5"), session: session)
        case "run_io":
            transport.enqueueEvent(.runIO((obj["text"] as? String) ?? ""), session: session)
        case "clear_run_io":
            transport.enqueueEvent(.clearRunIO, session: session)
        case "mars_message":
            transport.enqueueEvent(.marsMessage((obj["text"] as? String) ?? ""), session: session)
        case "state_tick":
            if let stDict = obj["state"] as? [String: Any] {
                let textSeg = (obj["textSegment"] as? [[String: Any]]).map(Self.parseTextSegment)
                let runId = obj["runId"] as? Int
                transport.enqueueEvent(.stateTick(Self.parseState(stDict), textSegment: textSeg, runId: runId), session: session)
            }
        case "run_progress":
            let total = (obj["totalInstructions"] as? Int) ?? 0
            let runId = obj["runId"] as? Int
            transport.enqueueEvent(.runProgress(totalInstructions: total, runId: runId), session: session)
        case "run_finished":
            let done = (obj["done"] as? Bool) ?? false
            let reason = (obj["reason"] as? String) ?? "NORMAL_TERMINATION"
            let errMsg = obj["errorMessage"] as? String
            let state = Self.parseState((obj["state"] as? [String: Any]) ?? [:])
            let textSeg = (obj["textSegment"] as? [[String: Any]]).map(Self.parseTextSegment)
            let exitCode = obj["exitCode"] as? Int
            let runId = obj["runId"] as? Int
            transport.enqueueEvent(.runFinished(
                done: done,
                reason: reason,
                errorMessage: errMsg,
                state: state,
                textSegment: textSeg,
                exitCode: exitCode,
                runId: runId
            ), session: session)
        case "input_request":
            let req = PendingInputRequest(
                requestId: (obj["requestId"] as? Int) ?? 0,
                kind: (obj["kind"] as? String) ?? "string",
                prompt: (obj["prompt"] as? String) ?? "Enter input:",
                maxLength: (obj["maxLength"] as? Int) ?? -1,
                popup: (obj["popup"] as? Bool) ?? false
            )
            transport.enqueueEvent(.inputRequest(req), session: session)
        case "dialog_request":
            let req = PendingDialogRequest(
                requestId: (obj["requestId"] as? Int) ?? 0,
                kind: (obj["kind"] as? String) ?? "message",
                expectedKind: (obj["expectedKind"] as? String) ?? "string",
                message: (obj["message"] as? String) ?? "",
                messageType: (obj["messageType"] as? Int) ?? 1
            )
            transport.enqueueEvent(.dialogRequest(req), session: session)
        case "mmio_display":
            let clr = (obj["clear"] as? Bool) ?? false
            let text: String
            if let t = obj["text"] as? String {
                text = t
            } else if !clr, let ch = obj["charCode"] as? Int, let scalar = UnicodeScalar(ch) {
                text = String(Character(scalar))
            } else {
                text = ""
            }
            transport.enqueueEvent(.mmioDisplay(text: text, clear: clr), session: session)
        default:
            break
        }
    }

    // MARK: - Locators

    public static func locateBundledRuntimeJava() -> URL? {
        let fm = FileManager.default
        var candidates: [URL] = []

        // 1. Inside MARS.app bundle resources (MARS.app/Contents/Resources/runtime/bin/java)
        if let resURL = Bundle.main.resourceURL {
            candidates.append(resURL.appendingPathComponent("runtime/bin/java"))
        }

        // 2. Explicit Contents/Resources path relative to bundle root
        candidates.append(Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/runtime/bin/java"))

        // 3. Dev tree relative candidates (executable dir, Bundle.main.bundleURL ancestors, and cwd)
        let execDir = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
        candidates.append(execDir.appendingPathComponent("../Resources/runtime/bin/java").standardizedFileURL)

        var ancestor = Bundle.main.bundleURL.standardizedFileURL
        for _ in 0..<8 {
            candidates.append(ancestor.appendingPathComponent("MarsApp/Resources/runtime/bin/java"))
            candidates.append(ancestor.appendingPathComponent("Resources/runtime/bin/java"))
            let parent = ancestor.deletingLastPathComponent()
            if parent.path == ancestor.path { break }
            ancestor = parent
        }

        let cwdURL = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
        candidates.append(cwdURL.appendingPathComponent("MarsApp/Resources/runtime/bin/java"))
        candidates.append(cwdURL.appendingPathComponent("Resources/runtime/bin/java"))

        var seen = Set<String>()
        for url in candidates {
            let standardized = url.standardizedFileURL
            let path = standardized.path
            guard seen.insert(path).inserted else { continue }
            if fm.isExecutableFile(atPath: path) {
                return standardized
            }
        }
        return nil
    }

    public static func locateJavaBinary() throws -> String {
        // Check bundled zero-dependency OpenJDK runtime FIRST before touching system Java
        if let bundledJava = locateBundledRuntimeJava() {
            return bundledJava.path
        }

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

        for path in candidates {
            if fm.isExecutableFile(atPath: path) {
                return path
            }
        }

        // Resolve via macOS /usr/libexec/java_home BEFORE /usr/bin/java (avoids Apple stub false positive!)
        let javaHomeHelper = "/usr/libexec/java_home"
        if fm.isExecutableFile(atPath: javaHomeHelper) {
            if let resolvedHome = resolveViaJavaHome(helperPath: javaHomeHelper) {
                let binPath = resolvedHome + "/bin/java"
                if fm.isExecutableFile(atPath: binPath) {
                    return binPath
                }
            }
            // If /usr/libexec/java_home exists and failed, /usr/bin/java is the Apple stub; do not return it.
            throw MarsEngineError.javaNotFound
        }

        if fm.isExecutableFile(atPath: "/usr/bin/java") {
            return "/usr/bin/java"
        }
        throw MarsEngineError.javaNotFound
    }

    private static func resolveViaJavaHome(helperPath: String) -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: helperPath)
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        do {
            try proc.run()
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else { return nil }
            let path = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            return path.isEmpty ? nil : path
        } catch {
            return nil
        }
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
        t.mmioRxCtrl = (d["mmioRxCtrl"] as? Int) ?? 0
        t.mmioTxCtrl = (d["mmioTxCtrl"] as? Int) ?? 1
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

private final class RequestIdBox: @unchecked Sendable {
    private let lock = NSLock()
    private var id: Int? = nil

    func set(_ value: Int) {
        lock.lock()
        id = value
        lock.unlock()
    }

    func get() -> Int? {
        lock.lock()
        let v = id
        lock.unlock()
        return v
    }
}
