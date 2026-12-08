import Foundation

/// One rule for the whole app: a process that is a test run, or that was started for automation, never touches the person's real data.
///
/// "Isolated" is decided automatically, not by one variable: any of the signals below is enough (the test runner's own process and arguments, XCTest, or `LAYDIO_TESTING`). When it holds,
/// every location the app resolves (Application Support, caches, logs, the shared UserDefaults, the keychain service) is a throwaway one named for this process, and a location that is not inside
/// the throwaway root is refused (`contain`) rather than used. A plain `swift test` is therefore isolated without any setting.
enum TestIsolation {
    /// True for a test run or an automation session. Evaluated once.
    static let isIsolated: Bool = {
        let info = ProcessInfo.processInfo, env = info.environment
        if env["LAYDIO_TESTING"] != nil { return true }
        if env.keys.contains(where: { $0.hasPrefix("XCTest") }) { return true }
        let name = info.processName.lowercased()
        if name == "xctest" || name.contains("swiftpm-testing") || name.hasSuffix("packagetests") { return true }
        let args = CommandLine.arguments
        if args.contains("--test-bundle-path") || args.contains(where: { $0.hasSuffix(".xctest") || $0.contains(".xctest/") }) { return true }
        if NSClassFromString("XCTestCase") != nil { return true }
        return false
    }()

    /// The folder that holds everything this process may write while isolated: inside the system temporary folder, named "laydio-" so the test runner's cleanup (and only it) removes it.
    static let root: URL = FileManager.default.temporaryDirectory.appendingPathComponent("laydio-isolated-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)

    /// An isolated process may use a throwaway folder it was told about (a script that must see what survives a restart), but only one inside a temporary folder.
    static func reusableFolder() -> URL? {
        #if DEBUG
        guard isIsolated, let p = ProcessInfo.processInfo.environment["LAYDIO_TEST_DATA"] else { return nil }
        let tmp = [NSTemporaryDirectory(), "/tmp/", "/private/tmp/", "/var/folders/", "/private/var/folders/"]
        let standard = (p as NSString).standardizingPath
        return tmp.contains(where: { standard.hasPrefix(($0 as NSString).standardizingPath) }) && !standard.contains("..") ? URL(fileURLWithPath: standard, isDirectory: true) : nil
        #else
        return nil
        #endif
    }

    /// Whether a location is inside the temporary folders, the only places an isolated process may use.
    static func isContained(_ url: URL, temporary: String = NSTemporaryDirectory()) -> Bool {
        // Both sides in the same form. `standardizingPath` drops a leading "/private" when the shorter path exists, `standardizedFileURL` does not: compared as they came, a path
        // inside the app's own temporary folder on a device ("/private/var/mobile/…/tmp/…" against "/var/mobile/…/tmp") was refused and the app stopped at launch.
        func forms(_ s: String) -> [String] {
            let std = (s as NSString).standardizingPath
            let bare = std.hasPrefix("/private/") ? String(std.dropFirst("/private".count)) : std
            return [bare, "/private" + bare]
        }
        let paths = forms(url.path)
        let roots = ["/var/folders", "/tmp"] + (temporary.isEmpty ? [] : [forms(temporary)[0]])
        return paths.contains { p in roots.contains { r in let root = r.hasSuffix("/") ? String(r.dropLast()) : r; return p == root || p.hasPrefix(root + "/") || p.hasPrefix("/private" + root + "/") } }
    }

    /// Fail closed: while isolated, a path outside the temporary folders is a bug, never something to open. Returns the same URL when it is fine.
    @discardableResult
    static func contain(_ url: URL) -> URL {
        guard isIsolated else { return url }
        if !isContained(url) { fatalError("Test isolation: refusing to use a location outside the temporary folders: \(url.standardizedFileURL.path)") }
        return url
    }

    /// The preferences every part of the app uses. Isolated processes get a throwaway suite, never the person's real preferences (`UserDefaults.standard` of a Debug automation run is the real domain).
    nonisolated(unsafe) static let defaults: UserDefaults = {
        guard isIsolated else { return .standard }
        #if DEBUG
        // A script that must see what survives a restart names a throwaway data folder: its preferences suite is named for that folder, so a second launch finds them.
        if let f = reusableFolder() {
            let tag = f.lastPathComponent.filter { $0.isLetter || $0.isNumber || $0 == "-" }
            if let d = UserDefaults(suiteName: "laydio-isolated-data-\(tag)") { return d }
        }
        #endif
        return UserDefaults(suiteName: "laydio-isolated-\(ProcessInfo.processInfo.processIdentifier)") ?? .standard
    }()
}

extension TestIsolation {
    /// Process-wide state that lives outside the app's own folders: the shared URL cache and the shared cookie jar (both write under ~/Library for the app's process name). While isolated the URL cache is a throwaway
    /// one in the temporary root and cookies are not kept. Called once, first thing at launch.
    static func installProcessWideIsolation() {
        guard isIsolated else { return }
#if canImport(Darwin)
        URLCache.shared = URLCache(memoryCapacity: 20_000_000, diskCapacity: 64_000_000, directory: root.appendingPathComponent("urlcache", isDirectory: true))
#endif
        HTTPCookieStorage.shared.cookieAcceptPolicy = .never
    }
}

extension UserDefaults {
    /// The app's preferences: the real ones normally, a throwaway suite when `TestIsolation.isIsolated`. Use this, never `UserDefaults.standard`.
    static var app: UserDefaults { TestIsolation.defaults }
}
