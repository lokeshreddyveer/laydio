import Foundation
import os

/// Test suites of UserDefaults land as property-list files in the real ~/Library/Preferences. Every suite a test makes goes through here, and the files are removed when the test process ends.
enum TestDefaults {
    private static let names = OSAllocatedUnfairLock(initialState: Set<String>())
    private static let installed: Void = { atexit { TestDefaults.removeAll() } }()

    private struct Pool {
        var slotOf: [String: String] = [:]
        var turn: [String: Int] = [:]
    }
    private static let pool = OSAllocatedUnfairLock(initialState: Pool())
    /// How many files one kind of suite may have at once. Every suite is a property-list file and a domain in the preferences service,
    /// which has a hard limit on open files: thousands of one-off suites in a run have stopped it for the whole Mac.
    static let slotsPerKind = 24
    private static let uuid = try! NSRegularExpression(pattern: "[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}")

    /// A suite named with a UUID is a one-off. It gets one of `slotsPerKind` reusable suites instead, cleared when it is handed out; asking again
    /// with the same name gives the same suite back, so a test that reopens its defaults still sees what it wrote.
    private static func slot(for name: String) -> (name: String, fresh: Bool) {
        let range = NSRange(name.startIndex..., in: name)
        guard uuid.firstMatch(in: name, range: range) != nil else { return (name, false) }
        return pool.withLock { p in
            if let known = p.slotOf[name] { return (known, false) }
            let kind = uuid.stringByReplacingMatches(in: name, range: range, withTemplate: "")
            let n = p.turn[kind, default: 0]
            p.turn[kind] = n + 1
            let slot = "\(kind)#\(n % slotsPerKind)"
            p.slotOf[name] = slot
            return (slot, true)
        }
    }

    static func make(_ suite: String) -> UserDefaults? {
        _ = installed
        let (name, fresh) = slot(for: suite)
        names.withLock { _ = $0.insert(name) }
        let d = UserDefaults(suiteName: name)
        if fresh { d?.removePersistentDomain(forName: name) }
        return d
    }

    private static let turn = OSAllocatedUnfairLock(initialState: 0)

    /// A suite from a small fixed set, cleared when handed out. For tests that make one per rig by the thousand: the preferences folder then holds `slots` files, not one per test.
    static func pooled(_ prefix: String, slots: Int = 16) -> (name: String, defaults: UserDefaults)? {
        let n = turn.withLock { v -> Int in v += 1; return v % slots }
        let name = "\(prefix).\(n)"
        guard let d = make(name) else { return nil }
        d.removePersistentDomain(forName: name)
        return (name, d)
    }

    static func removeAll() {
        let all = names.withLock { $0 }
        let prefs = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first?.appendingPathComponent("Preferences", isDirectory: true)
        for name in all {
            UserDefaults(suiteName: name)?.removePersistentDomain(forName: name)
            if let prefs { try? FileManager.default.removeItem(at: prefs.appendingPathComponent(name + ".plist")) }
        }
    }
}
