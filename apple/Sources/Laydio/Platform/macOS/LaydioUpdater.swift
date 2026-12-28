import Foundation
#if os(macOS) && canImport(Sparkle)
import Sparkle
#endif

/// Keeps the downloadable Mac app current: checks the public release feed about once a day and offers new versions (signed, so only ours install).
/// Only runs in a build that carries a feed address (the downloadable app); development runs, tests and iPhone/iPad have none and stay quiet.
/// iPhone and iPad update through TestFlight or the App Store.
@MainActor
final class LaydioUpdater {
    static let shared = LaydioUpdater()

    #if os(macOS) && canImport(Sparkle)
    private let controller: SPUStandardUpdaterController?
    var isAvailable: Bool { controller != nil }
    private init() {
        let hasFeed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil
        controller = Self.shouldRun(hasFeed: hasFeed, isolated: TestIsolation.isIsolated) ? SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil) : nil
    }
    func checkForUpdates() { controller?.checkForUpdates(nil) }
    #else
    var isAvailable: Bool { false }
    private init() {}
    func checkForUpdates() {}
    #endif

    /// The updater keeps its own state in the app's real preferences and reaches the network, so a test or automation launch never starts it.
    nonisolated static func shouldRun(hasFeed: Bool, isolated: Bool) -> Bool { hasFeed && !isolated }

    /// Called once at launch so the updater (and its daily background check) is running.
    func start() { _ = isAvailable }
}
