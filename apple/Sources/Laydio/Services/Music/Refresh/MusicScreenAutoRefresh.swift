import Foundation

/// Keeps Listen Now and Explore fresh without a Refresh button on touch: Listen Now is composed again when its feed is 30 minutes old, Explore's charts and shelves are asked again once a day.
/// Both happen only while the screen is NOT the one being looked at (a page never changes under the cursor); the next visit then opens on the fresh page. Nothing runs on a locked profile,
/// offline, on a metered link or in low-power mode, and a source that is down keeps the old copies (the same rules as `MusicRefreshScheduler`).
@MainActor
final class MusicScreenAutoRefresh {
    static let shared = MusicScreenAutoRefresh()
    static let homeEvery: TimeInterval = 30 * 60
    static let exploreEvery: TimeInterval = 24 * 3600
    static let checkEvery: TimeInterval = 60
    static let exploreKey = "laydio.autoRefresh.explore"

    private var loop: Task<Void, Never>?
    private let defaults: UserDefaults
    init(defaults: UserDefaults = .app) { self.defaults = defaults }

    /// Whether a screen last made at `last` is due at `now` (a screen never made counts as due only for Home, which has a feed age; Explore's first day starts when it is first seen).
    nonisolated static func isDue(last: Date?, every: TimeInterval, now: Date) -> Bool {
        guard let last else { return false }
        return now.timeIntervalSince(last) >= every
    }

    func start(hub: MusicHub) {
        guard loop == nil else { return }
        loop = Task { [weak self, weak hub] in
            try? await Task.sleep(nanoseconds: 120 * 1_000_000_000)
            while !Task.isCancelled {
                guard let self, let hub else { return }
                await self.tick(hub: hub)
                try? await Task.sleep(nanoseconds: UInt64(Self.checkEvery * 1_000_000_000))
            }
        }
    }

    func tick(hub: MusicHub, now: Date = Date()) async {
        guard !hub.gated, MusicNetwork.watch.isOnline, MusicNetwork.watch.link != .cellular, !ProcessInfo.processInfo.isLowPowerModeEnabled, !hub.player.isBuffering else { return }
        // Listen Now: the feed's own age.
        let home = MusicHomeFeedModel.shared
        if !MusicHomeFeedModel.isShowing(hub.nav), Self.isDue(last: home.feed?.composedAt, every: Self.homeEvery, now: now) {
            MusicDebugLog.log("autorefresh", "Listen Now: feed is older than 30 minutes, composing a new one in the background")
            await home.open(hub: hub, refresh: true)
        }
        // Explore: once a day, started the first time it is seen.
        guard let last = defaults.object(forKey: Self.exploreKey) as? Date else { defaults.set(now, forKey: Self.exploreKey); return }
        if hub.nav.section != .explore, Self.isDue(last: last, every: Self.exploreEvery, now: now) {
            MusicDebugLog.log("autorefresh", "Explore: a day old, asking its sources again in the background")
            defaults.set(now, forKey: Self.exploreKey)
            ExploreModelStore.model(for: hub).refresh()
        }
    }
}
