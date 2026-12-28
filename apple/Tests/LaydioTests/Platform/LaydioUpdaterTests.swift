import Testing
import Foundation
@testable import Laydio

@MainActor
@Suite("Updater")
struct LaydioUpdaterTests {
    /// Development runs and tests carry no feed address, so the updater stays off and never reaches the network.
    @Test func staysOffWithoutAFeed() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") == nil)
        #expect(!LaydioUpdater.shared.isAvailable)
        LaydioUpdater.shared.checkForUpdates()   // does nothing, does not crash
    }

    /// The feed tool adds a file once and refuses a build that is not higher than an older version's.
    @Test(.enabled(if: FileManager.default.isExecutableFile(atPath: "/usr/bin/python3"), "needs /usr/bin/python3"))
    func feedToolAddsOnceAndKeepsBuildsRising() throws {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let tool = repo.appendingPathComponent("Scripts/appcast_add.py").path
        let feed = FileManager.default.temporaryDirectory.appendingPathComponent("appcast-\(UUID().uuidString).xml").path
        defer { try? FileManager.default.removeItem(atPath: feed) }
        func run(_ args: [String]) throws -> (String, Int32) {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/python3"); p.arguments = ["-I", tool] + args
            let out = Pipe(); p.standardOutput = out; p.standardError = out
            try p.run()
            // Drained before waiting, so output larger than the pipe cannot stall the tool.
            let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            p.waitUntilExit()
            return (text, p.terminationStatus)
        }
        let sig = #"sparkle:edSignature="abc" length="1""#
        #expect(try run([feed, "0.1.1", "10", "https://example.com/a.zip", sig, "notes", "arm64"]).0.contains("added"))
        #expect(try run([feed, "0.1.1", "10", "https://example.com/a.zip", sig, "notes", "arm64"]).0.contains("already offered"))
        #expect(try run([feed, "0.1.0", "9", "https://example.com/b.zip", sig, "notes", "arm64"]).1 != 0)    // a build below one already offered is refused
        #expect(try run([feed, "0.1.2", "10", "https://example.com/c.zip", sig, "notes", "arm64"]).1 != 0)   // so is one that only equals it
        #expect(try run([feed, "0.1.2", "11", "https://example.com/c.zip", sig, "notes", "arm64"]).0.contains("added"))
        let text = try String(contentsOfFile: feed, encoding: .utf8)
        #expect(text.contains("<sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>"))
    }
}
