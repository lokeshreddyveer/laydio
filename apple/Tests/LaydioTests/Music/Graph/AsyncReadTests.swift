import Testing
import Foundation
@testable import Laydio

@Suite("Database: async reads") struct AsyncReadTests {
    private final class Ticks: @unchecked Sendable {
        private let lock = NSLock(); private var n = 0
        func add() { lock.lock(); n += 1; lock.unlock() }
        var count: Int { lock.lock(); defer { lock.unlock() }; return n }
    }

    @Test func manyBlockedReadsDoNotStopOtherAsyncWork() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("asyncread-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let db = try DatabaseManager(path: dir.appendingPathComponent("a.sqlite").path, readerCount: 2, migrator: { try $0.exec("CREATE TABLE t(x)") })
        let ticks = Ticks()
        let ticker = Task { while !Task.isCancelled { ticks.add(); try? await Task.sleep(for: .milliseconds(5)) } }
        // 64 reads that each hold their reader for 100 ms: about 3 s of queue time on two readers.
        let sum = try await withThrowingTaskGroup(of: Int.self) { group in
            for i in 0..<64 { group.addTask { try await db.readAsync { _ in Thread.sleep(forTimeInterval: 0.1); return i } } }
            var total = 0
            for try await v in group { total += v }
            return total
        }
        ticker.cancel()
        #expect(sum == (0..<64).reduce(0, +))
        // Waiting readers do not hold threads, so the ticker kept running through the whole burst.
        #expect(ticks.count > 100)
    }
}
