import Foundation
import Testing
@testable import MarsCore

@Suite("Cursor motion and quick tour")
struct CursorAndTourTests {
    @Test("Short moves ease out, can reverse, and land exactly on the target")
    func cursorMovement() {
        let origin = CGRect(x: 12, y: 20, width: 9, height: 18)
        let target = origin.offsetBy(dx: 36, dy: 0)
        let motion = MarsCursorMotion(from: origin, to: target)
        #expect(!motion.isJump)
        #expect(motion.duration > 0 && motion.duration < 0.12)
        #expect(motion.cell(at: 0) == origin)
        let midway = motion.cell(at: motion.duration / 2)
        #expect(midway.minX > origin.minX + 18 && midway.minX < target.minX)
        #expect(motion.cell(at: motion.duration) == target)
        let reverse = MarsCursorMotion(from: midway, to: origin)
        #expect(reverse.cell(at: 0) == midway)
        #expect(reverse.cell(at: 1) == origin)
    }

    @Test("Returns and large jumps snap without sweeping across code")
    func cursorJumps() {
        let start = CGRect(x: 102, y: 24, width: 10, height: 20)
        #expect(MarsCursorMotion(from: start, to: start).duration == 0)
        let nextLine = start.offsetBy(dx: -80, dy: 20)
        let newline = MarsCursorMotion(from: start, to: nextLine)
        #expect(!newline.isJump)
        #expect(newline.cell(at: 0) == nextLine)
        for destination in [start.offsetBy(dx: 460, dy: 0), start.offsetBy(dx: 0, dy: 120)] {
            let jump = MarsCursorMotion(from: start, to: destination)
            #expect(jump.isJump)
            #expect(jump.cell(at: 0) == destination)
        }
    }

    @Test("Presets preserve shape, font and theme and recognize manual changes")
    func cursorPreferences() {
        var settings = MarsSettingsModel()
        #expect(MarsCursorPreset.matching(settings) == .smooth)
        settings.cursorStyle = .block
        settings.themeId = "personal"
        settings.editorFontSize = 19
        for preset in MarsCursorPreset.allCases {
            preset.apply(to: &settings)
            #expect(MarsCursorPreset.matching(settings) == preset)
            #expect(settings.cursorStyle == .block)
            #expect(settings.themeId == "personal")
            #expect(settings.editorFontSize == 19)
            settings.cursorJumpPingEnabled.toggle()
            #expect(MarsCursorPreset.matching(settings) == nil)
        }
    }

    @Test("The tour's instruction count and output agree with MARS")
    func tourExample() async throws {
        guard (try? MarsEngineClient.locateBackendJar()) != nil,
              (try? MarsEngineClient.locateJavaBinary()) != nil else { return }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let client = MarsEngineClient()
        let events = try await client.start()
        defer { Task { await client.stopProcess() } }
        var iterator = events.makeAsyncIterator()
        while let event = await iterator.next() {
            if case .ready = event { break }
        }
        for number in [7, 42, 99] {
            let example = MipsTemplate.tourExample(number: number)
            let url = directory.appendingPathComponent(example.filename)
            try example.code.write(to: url, atomically: true, encoding: .utf8)
            let assembly = try await client.call("assemble", params: SendableJSON(["filePath": url.path]))
            try #require(assembly["success"] as? Bool == true)
            #expect((assembly["textSegment"] as? [[String: Any]])?.count == MipsTemplate.tourInstructionCount)
            let run = try await client.call("run", params: SendableJSON(["speed": 40.0]))
            try #require(run["started"] as? Bool == true)
            var output = ""
            while let event = await iterator.next() {
                if case .runIO(let text) = event { output += text }
                if case .runFinished = event { break }
            }
            #expect(output.split(separator: "\n").first.map(String.init) == String(number))
        }
    }
}
