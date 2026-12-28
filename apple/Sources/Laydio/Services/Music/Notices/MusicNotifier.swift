import Foundation
import Observation
import UserNotifications
#if os(iOS)
import UIKit
import BackgroundTasks
#elseif os(macOS)
import AppKit
#endif

/// Everything the notices remember: the inbox, what was told before, and what the checks have already seen.
struct MusicNoticeState: Codable, Equatable, Sendable {
    var inbox: [MusicNotice] = []
    var stats = MusicNoticeStats()
    var seenKeys: [String] = []
    var releasesSeen: [String: [String]] = [:]
    var artistChecked: [String: Date] = [:]
    var episodesSeen: [String] = []
    var episodesBaselined = false
    var lastMilestone = 0
    var lastRecapWeek = ""
    var lastChecks: [String: Date] = [:]
    var askedPermission = false

    static let inboxLimit = 100
    static let keyLimit = 600
}

/// The one place Laydio tells the person something: it records the notice in the Activity inbox, asks the rules whether to also show it, and shows it as an in-app banner
/// while the app is open or as a system notification while it is not. All local: nothing is sent to a server, and no notification carries a sound or the time-sensitive level.
@MainActor @Observable
final class MusicNotifier {
    nonisolated static let prefsKey = "music.notices.prefs"
    nonisolated static let refreshTaskID = "com.laydio.music.refresh"

    /// The running notifier (nil in tests and before the app starts), so the app's own work can tell it things without creating one.
    static var current: MusicNotifier?
    private(set) var inbox: [MusicNotice] = []
    private(set) var prefs = MusicNoticePrefs()
    var unread: Int { inbox.filter { !$0.read }.count }

    @ObservationIgnored var state = MusicNoticeState()
    @ObservationIgnored private let store: MusicJSONStore<MusicNoticeState>
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored var running = false
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var downloadStates: [String: MusicDownloadItem.State] = [:]
    @ObservationIgnored private var downloadBatch: Task<Void, Never>?
    @ObservationIgnored private var doneCount = 0
    @ObservationIgnored private var failedCount = 0
    #if os(macOS)
    @ObservationIgnored private var activity: NSBackgroundActivityScheduler?
    #endif

    init(directory: URL, defaults: UserDefaults) {
        self.defaults = defaults
        store = MusicJSONStore(url: directory.appendingPathComponent("notices.json"))
        state = store.load() ?? MusicNoticeState()
        inbox = state.inbox
        if let d = defaults.data(forKey: Self.prefsKey), let p = try? JSONDecoder().decode(MusicNoticePrefs.self, from: d) { prefs = p }
    }

    // MARK: Preferences

    func setPrefs(_ p: MusicNoticePrefs) {
        prefs = p
        if let d = try? JSONEncoder().encode(p) { defaults.set(d, forKey: Self.prefsKey) }
    }

    func setScenario(_ s: MusicNoticeScenario, on: Bool) { var p = prefs; if on { p.off.remove(s) } else { p.off.insert(s) }; setPrefs(p) }

    // MARK: Posting

    private func context(now: Date) -> MusicNoticePolicy.Context {
        MusicNoticePolicy.Context(now: now, prefs: prefs, stats: state.stats, mode: MusicListeningModes.stored,
                                  privateSession: MusicPrivateListening.shared.isOn, seenKeys: Set(state.seenKeys))
    }

    /// Whether a notice of this kind would be shown to the person right now. A check that is tied to a time of day asks first, so it does not fill the inbox out of hours.
    func wouldDeliver(_ kind: MusicNoticeKind, now: Date = Date()) -> Bool {
        MusicNoticePolicy.decide(MusicNotice(kind: kind, title: "", key: "preview." + UUID().uuidString), context(now: now)) == .deliver
    }

    func post(_ notice: MusicNotice, alsoSeen: [String] = [], now: Date = Date()) {
        var n = notice
        let decision = MusicNoticePolicy.decide(n, context(now: now))
        if case .drop = decision { return }
        remember(n.key); for k in alsoSeen { remember(k) }
        n.at = now
        if decision == .deliver {
            n.delivered = true
            if n.kind.isDiscovery { state.stats.delivered(n.id, day: MusicNoticePolicy.dayKey(now, .current), daypart: MusicDaypart.of(hour: Calendar.current.component(.hour, from: now))) }
        }
        add(n)
        if decision == .deliver { show(n) }
    }

    /// Notices found together: those of one kind are told as one.
    func postAll(_ items: [MusicNotice]) {
        for m in MusicNoticePolicy.merge(items) {
            let parts = items.filter { $0.kind == m.kind }
            post(m, alsoSeen: parts.count > 1 ? parts.map(\.key) : [])
        }
    }

    private func remember(_ key: String) {
        state.seenKeys.append(key)
        if state.seenKeys.count > MusicNoticeState.keyLimit { state.seenKeys.removeFirst(state.seenKeys.count - MusicNoticeState.keyLimit) }
    }

    private func add(_ n: MusicNotice) {
        inbox.insert(n, at: 0)
        if inbox.count > MusicNoticeState.inboxLimit { inbox.removeLast(inbox.count - MusicNoticeState.inboxLimit) }
        save()
    }

    func save() { state.inbox = inbox; store.save(state) }
    /// Writes the inbox now instead of after the save delay (before the app goes to the background or quits).
    func flush() { store.flush() }

    /// Every banner the app shows is also kept in the inbox, so a message that went by while someone looked away can be read later. Quiet ones (a plain confirmation) arrive already read.
    func recordToast(_ t: Toast) {
        let important = t.kind == .error || t.kind == .warning
        add(MusicNotice(kind: .message, title: t.text, at: Date(), key: "toast." + t.id.uuidString, read: !important, delivered: true))
    }

    // MARK: Reading

    func markRead(_ id: UUID) { guard let i = inbox.firstIndex(where: { $0.id == id }), !inbox[i].read else { return }; inbox[i].read = true; save() }
    func markAllRead() { guard inbox.contains(where: { !$0.read }) else { return }; for i in inbox.indices { inbox[i].read = true }; save() }
    func remove(_ id: UUID) { inbox.removeAll { $0.id == id }; save() }
    func clear() { inbox.removeAll(); save() }

    /// The person opened a notice: it counts as read and as engagement, and its link opens.
    func open(_ id: UUID) {
        markRead(id)
        state.stats.opened(id); save()
        guard let n = inbox.first(where: { $0.id == id }), let s = n.link, let url = URL(string: s) else { return }
        if let target = MusicDeepLinks.parse(url) { Task { await MusicHub.shared.openLink(target) } }
    }

    // MARK: Showing

    static var appIsActive: Bool {
        #if os(iOS)
        UIApplication.shared.applicationState == .active
        #elseif os(macOS)
        NSApp?.isActive ?? false
        #else
        true
        #endif
    }

    private func show(_ n: MusicNotice) {
        if Self.appIsActive {
            guard let center = MusicToasts.shared.center else { return }
            let id = n.id
            var run: (@MainActor () -> Void)?
            if n.link != nil { run = { [weak self] in self?.open(id) } }
            center.show(n.title, symbol: n.kind.symbol, kind: .info, duration: 8, actionTitle: run == nil ? nil : Localized.string("Open"), action: run,
                        detail: n.body.isEmpty ? nil : n.body, record: false)
        } else if prefs.systemBanners {
            Task { await send(n) }
        }
    }

    private func send(_ n: MusicNotice) async {
        guard Bundle.main.bundleIdentifier != nil, Bundle.main.bundlePath.hasSuffix(".app"), await NotificationPermission.current() == .authorized else { return }
        let center = UNUserNotificationCenter.current()
        Self.install(center)
        let c = UNMutableNotificationContent()
        c.title = n.title; c.body = n.body
        c.threadIdentifier = n.thread
        c.summaryArgument = n.kind.scenario.title
        c.categoryIdentifier = Self.categoryID
        c.interruptionLevel = n.kind.isDiscovery ? .passive : .active
        c.sound = nil
        c.userInfo = ["id": n.id.uuidString, "scenario": n.kind.scenario.rawValue, "link": n.link ?? ""]
        if let s = n.artworkURL, let url = URL(string: s), let a = await Self.attachment(url) { c.attachments = [a] }
        try? await center.add(UNNotificationRequest(identifier: n.id.uuidString, content: c, trigger: nil))
    }

    /// The picture is fetched with a short limit; a notice without it is still sent.
    private static func attachment(_ url: URL) async -> UNNotificationAttachment? {
        var req = URLRequest(url: url); req.timeoutInterval = 5
        guard url.scheme == "https", let (data, _) = try? await URLSession.shared.data(for: req), !data.isEmpty, data.count < 3_000_000 else { return nil }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
        guard (try? data.write(to: file)) != nil else { return nil }
        return try? UNNotificationAttachment(identifier: "art", url: file)
    }

    // MARK: System notification centre

    static let categoryID = "laydio.notice"
    static let muteAction = "laydio.notice.mute"

    static func install(_ center: UNUserNotificationCenter) {
        if center.delegate == nil { center.delegate = MusicNotificationDelegate.shared }
        let mute = UNNotificationAction(identifier: muteAction, title: Localized.string("Turn off these"), options: [])
        center.setNotificationCategories([UNNotificationCategory(identifier: categoryID, actions: [mute], intentIdentifiers: [], options: [])])
    }

    func handle(action: String, id: String, scenario: String) {
        guard let uuid = UUID(uuidString: id) else { return }
        if action == Self.muteAction, let s = MusicNoticeScenario(rawValue: scenario) { setScenario(s, on: false); return }
        open(uuid)
    }

    /// The Settings "Send a test" button: a real notice through the real path (except that the rules do not limit it).
    func sendTest() {
        var n = MusicNotice(kind: .message, title: Localized.string("Notifications are on"), body: Localized.string("This is how Laydio will tell you about new music."), key: "test." + UUID().uuidString)
        n.delivered = true
        add(n); show(n)
    }

    // MARK: Instant notices from the app's own work

    func startObserving(hub: MusicHub) {
        guard loop == nil else { return }
        Self.current = self
        if Bundle.main.bundleIdentifier != nil, Bundle.main.bundlePath.hasSuffix(".app") { Self.install(UNUserNotificationCenter.current()) }
        observeDownloads(hub)
        loop = Task { [weak self, weak hub] in
            try? await Task.sleep(nanoseconds: 45 * 1_000_000_000)
            while !Task.isCancelled {
                guard let self, let hub else { return }
                await self.runChecks(hub: hub, background: false)
                try? await Task.sleep(nanoseconds: 20 * 60 * 1_000_000_000)
            }
        }
        #if os(macOS)
        let a = NSBackgroundActivityScheduler(identifier: Self.refreshTaskID)
        a.repeats = true; a.interval = 60 * 60; a.tolerance = 20 * 60; a.qualityOfService = .utility
        a.schedule { [weak hub] done in
            Task { @MainActor in if let hub { await hub.notices.runChecks(hub: hub, background: true) }; done(.finished) }
        }
        activity = a
        #endif
    }

    func stop() {
        loop?.cancel(); loop = nil
        #if os(macOS)
        activity?.invalidate(); activity = nil
        #endif
    }

    private func observeDownloads(_ hub: MusicHub) {
        withObservationTracking {
            _ = hub.downloads.itemsRevision
        } onChange: { [weak self, weak hub] in
            Task { @MainActor in
                guard let self, let hub else { return }
                self.downloadsChanged(hub.downloads.items)
                self.observeDownloads(hub)
            }
        }
    }

    /// Songs finishing or failing within a few seconds of each other are told once.
    private func downloadsChanged(_ items: [MusicDownloadItem]) {
        let first = downloadStates.isEmpty
        var now: [String: MusicDownloadItem.State] = [:]
        for i in items {
            now[i.id] = i.state
            guard !first, let before = downloadStates[i.id], before != i.state else { continue }
            if i.state == .done { doneCount += 1 }
            if case .failed = i.state { failedCount += 1 }
        }
        downloadStates = now
        guard doneCount + failedCount > 0, downloadBatch == nil else { return }
        downloadBatch = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4 * 1_000_000_000)
            guard let self else { return }
            let done = self.doneCount, failed = self.failedCount
            self.doneCount = 0; self.failedCount = 0; self.downloadBatch = nil
            let stamp = String(Int(Date().timeIntervalSince1970))
            let link = MusicDeepLinks.link(section: .downloads)?.absoluteString
            if done > 0 { self.post(MusicNotice(kind: .downloadFinished, title: done == 1 ? Localized.string("1 song downloaded") : Localized.string("%@ songs downloaded", String(done)),
                                                body: Localized.string("Ready to play without a connection."), key: "dl.done." + stamp, link: link)) }
            if failed > 0 { self.post(MusicNotice(kind: .downloadFailed, title: failed == 1 ? Localized.string("1 download did not finish") : Localized.string("%@ downloads did not finish", String(failed)),
                                                  body: Localized.string("Open Downloads to try again."), key: "dl.fail." + stamp, link: link)) }
        }
    }

    func importFinished(playlists: Int, songs: Int) {
        post(MusicNotice(kind: .importFinished, title: Localized.string("Import finished"),
                         body: Localized.string("%1$@ songs added to %2$@ playlists.", String(songs), String(playlists)), key: "import." + UUID().uuidString))
    }

    func sleepTimerEnded() {
        post(MusicNotice(kind: .sleepTimer, title: Localized.string("Sleep timer finished"), body: Localized.string("Playback stopped."), key: "sleep." + UUID().uuidString))
    }

    func smartOfflineStarted(count: Int) {
        guard count > 0 else { return }
        post(MusicNotice(kind: .smartOffline, title: Localized.string("Saving songs for offline"), body: Localized.string("%@ songs you play most are on their way.", String(count)),
                         key: "smart." + MusicNoticePolicy.dayKey(Date(), .current), link: MusicDeepLinks.link(section: .downloads)?.absoluteString))
    }
}

/// Lets a banner show while the app is in front on a Mac, and sends a tap or an action on a notification to the notifier.
final class MusicNotificationDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = MusicNotificationDelegate()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list] }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let id = info["id"] as? String ?? "", scenario = info["scenario"] as? String ?? ""
        let action = response.actionIdentifier
        guard !id.isEmpty else { return }
        await MainActor.run { MusicHub.shared.notices.handle(action: action, id: id, scenario: scenario) }
    }
}

#if os(iOS)
extension MusicNotifier {
    /// Must run before the app finishes launching. iOS decides when (and whether) the task runs: it is a best-effort chance to look for news, not a schedule.
    nonisolated static func registerBackgroundTask() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: refreshTaskID, using: nil) { task in
            let box = TaskBox(task: task)
            let work = Task { @MainActor in
                let hub = MusicHub.shared
                await hub.notices.runChecks(hub: hub, background: true)
                scheduleBackgroundTask()
                box.task.setTaskCompleted(success: true)
            }
            task.expirationHandler = { work.cancel() }
        }
    }

    private struct TaskBox: @unchecked Sendable { let task: BGTask }

    nonisolated static func scheduleBackgroundTask() {
        let r = BGAppRefreshTaskRequest(identifier: refreshTaskID)
        r.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(r)
    }
}
#endif
