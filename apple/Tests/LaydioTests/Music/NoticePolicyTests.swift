import Foundation
import Testing
@testable import Laydio

struct NoticePolicyTests {
    private func date(_ hour: Int, weekday: Int = 3) -> Date {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!
        return c.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: hour))!
    }
    private func ctx(_ hour: Int, _ configure: (inout MusicNoticePolicy.Context) -> Void = { _ in }) -> MusicNoticePolicy.Context {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        var c = MusicNoticePolicy.Context(now: date(hour)); c.calendar = cal
        configure(&c); return c
    }
    private func notice(_ k: MusicNoticeKind, key: String = "k") -> MusicNotice { MusicNotice(kind: k, title: "t", key: key) }

    @Test func daypartsCoverTheDay() {
        #expect(MusicDaypart.of(hour: 5) == .morning && MusicDaypart.of(hour: 11) == .morning)
        #expect(MusicDaypart.of(hour: 12) == .afternoon && MusicDaypart.of(hour: 16) == .afternoon)
        #expect(MusicDaypart.of(hour: 17) == .evening && MusicDaypart.of(hour: 21) == .evening)
        #expect(MusicDaypart.of(hour: 22) == .night && MusicDaypart.of(hour: 3) == .night)
    }

    @Test func quietHoursWrapMidnight() {
        let p = MusicNoticePrefs()
        #expect(p.isQuiet(hour: 23) && p.isQuiet(hour: 2) && p.isQuiet(hour: 6))
        #expect(!p.isQuiet(hour: 7) && !p.isQuiet(hour: 12) && !p.isQuiet(hour: 21))
        var off = p; off.quietHours = false
        #expect(!off.isQuiet(hour: 23))
    }

    @Test func discoveryIsDeliveredInTheMorning() {
        #expect(MusicNoticePolicy.decide(notice(.newRelease), ctx(9)) == .deliver)
    }

    @Test func discoveryWaitsInTheInboxAtNightAndOutsideItsDayparts() {
        #expect(MusicNoticePolicy.decide(notice(.newRelease), ctx(23)) == .inbox)
        #expect(MusicNoticePolicy.decide(notice(.weeklyRecap), ctx(14)) == .inbox)       // a recap suits morning or evening
        #expect(MusicNoticePolicy.decide(notice(.weeklyRecap), ctx(18)) == .deliver)
    }

    @Test func aDaypartHasItsOwnLimit() {
        var stats = MusicNoticeStats()
        let c0 = ctx(9)
        let day = MusicNoticePolicy.dayKey(c0.now, c0.calendar)
        stats.delivered(UUID(), day: day, daypart: .morning); stats.delivered(UUID(), day: day, daypart: .morning)
        #expect(MusicNoticePolicy.decide(notice(.newRelease), ctx(9) { $0.stats = stats }) == .inbox)
        #expect(MusicNoticePolicy.decide(notice(.newRelease), ctx(13) { $0.stats = stats }) == .deliver)
    }

    @Test func ignoredNoticesLowerTheDailyLimit() {
        var s = MusicNoticeStats()
        #expect(MusicNoticePolicy.dailyCap(s) == 4)
        for _ in 0..<4 { s.delivered(UUID(), day: "d", daypart: .morning) }
        #expect(s.ignoredStreak == 4 && MusicNoticePolicy.dailyCap(s) == 2)
        for _ in 0..<4 { s.delivered(UUID(), day: "d", daypart: .morning) }
        #expect(MusicNoticePolicy.dailyCap(s) == 1)
    }

    @Test func openedNoticesRaiseItAndResetTheStreak() {
        var s = MusicNoticeStats()
        var ids: [UUID] = []
        for _ in 0..<8 { let id = UUID(); ids.append(id); s.delivered(id, day: "d", daypart: .morning) }
        for id in ids.prefix(5) { s.opened(id) }
        #expect(s.openRate! >= 0.4 && MusicNoticePolicy.dailyCap(s) == 6)
        s.opened(ids.last!)
        #expect(s.ignoredStreak == 0)
    }

    @Test func quietModesKeepDiscoveryAndChatterInTheInbox() {
        for m in [MusicListeningMode.study, .practice, .classical, .audiophile] {
            #expect(MusicNoticePolicy.decide(notice(.newRelease), ctx(9) { $0.mode = m }) == .inbox)
            #expect(MusicNoticePolicy.decide(notice(.downloadFinished), ctx(9) { $0.mode = m }) == .inbox)
            #expect(MusicNoticePolicy.decide(notice(.downloadFailed), ctx(9) { $0.mode = m }) == .deliver)
        }
        #expect(MusicNoticePolicy.decide(notice(.downloadFinished), ctx(9) { $0.mode = .party }) == .deliver)
        #expect(MusicNoticePolicy.decide(notice(.newRelease), ctx(9) { $0.mode = .party }) == .inbox)
    }

    @Test func guestAndPrivateSessionsGetNothingPersonal() {
        #expect(MusicNoticePolicy.decide(notice(.newRelease), ctx(9) { $0.mode = .guest }) == .drop("personal notice in a private or guest session"))
        #expect(MusicNoticePolicy.decide(notice(.daypartPicks), ctx(9) { $0.privateSession = true }) != .deliver)
        #expect(MusicNoticePolicy.decide(notice(.downloadFinished), ctx(9) { $0.privateSession = true }) == .deliver)
    }

    @Test func switchedOffAndSeenAreDropped() {
        #expect(MusicNoticePolicy.decide(notice(.newEpisode), ctx(9) { $0.prefs.off = [.podcasts] }) == .drop("switched off"))
        #expect(MusicNoticePolicy.decide(notice(.newEpisode), ctx(9) { $0.prefs.master = false }) == .drop("switched off"))
        #expect(MusicNoticePolicy.decide(notice(.newEpisode, key: "x"), ctx(9) { $0.seenKeys = ["x"] }) == .drop("same news already told"))
    }

    @Test func answersRespectQuietHoursExceptTheOnesWaitedFor() {
        #expect(MusicNoticePolicy.decide(notice(.downloadFinished), ctx(23)) == .inbox)
        #expect(MusicNoticePolicy.decide(notice(.sleepTimer), ctx(23)) == .deliver)
        #expect(MusicNoticePolicy.decide(notice(.downloadFailed), ctx(23)) == .deliver)
    }

    @Test func severalOfOneKindBecomeOne() {
        let items = [notice(.newRelease, key: "a"), notice(.newRelease, key: "b"), notice(.newRelease, key: "c"), notice(.newEpisode, key: "e")]
        let merged = MusicNoticePolicy.merge(items)
        #expect(merged.count == 2)
        #expect(merged[0].count == 3 && merged[0].link == nil && merged[0].key == "a+b+c")
        #expect(merged[1].count == 1 && merged[1].key == "e")
    }

    @Test func backgroundChecksStayAwayFromLowResourceModes() {
        #expect(MusicNoticePolicy.allowsBackgroundChecks(mode: .standard, lowPower: false, metered: false))
        #expect(!MusicNoticePolicy.allowsBackgroundChecks(mode: .batterySaving, lowPower: false, metered: false))
        #expect(!MusicNoticePolicy.allowsBackgroundChecks(mode: .dataSaving, lowPower: false, metered: false))
        #expect(!MusicNoticePolicy.allowsBackgroundChecks(mode: .standard, lowPower: true, metered: false))
        #expect(!MusicNoticePolicy.allowsBackgroundChecks(mode: .standard, lowPower: false, metered: true))
    }

    @Test func daypartSongsNeedRepeatPlaysInThatPartOfTheDay() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 9))!
        func at(_ daysAgo: Int, _ hour: Int) -> Date { cal.date(byAdding: .day, value: -daysAgo, to: cal.date(bySettingHour: hour, minute: 0, second: 0, of: now)!)! }
        let h: [(uid: String, at: Date)] = [("a", at(1, 8)), ("a", at(2, 9)), ("a", at(3, 7)), ("b", at(1, 9)), ("b", at(5, 10)), ("c", at(1, 20)), ("c", at(2, 21)), ("d", at(1, 8)), ("e", at(40, 8)), ("e", at(41, 8))]
        #expect(MusicNoticePolicy.daypartSongs(history: h, part: .morning, now: now, calendar: cal) == ["a", "b"])
        #expect(MusicNoticePolicy.daypartSongs(history: h, part: .evening, now: now, calendar: cal) == ["c"])
    }

    @Test func milestonesFireOncePerRoundNumber() {
        #expect(MusicNoticePolicy.milestone(total: 99, last: 0) == nil)
        #expect(MusicNoticePolicy.milestone(total: 120, last: 0) == 100)
        #expect(MusicNoticePolicy.milestone(total: 120, last: 100) == nil)
        #expect(MusicNoticePolicy.milestone(total: 1_300, last: 500) == 1_000)
    }

    @Test func everyKindBelongsToAScenarioAndHasASymbol() {
        for k in MusicNoticeKind.allCases { #expect(!k.symbol.isEmpty); _ = k.scenario }
        for s in MusicNoticeScenario.allCases { #expect(MusicNoticeKind.allCases.contains { $0.scenario == s }) }
    }

    @Test func releaseDatesDecideWhatIsNew() {
        let now = date(9)
        #expect(MusicNotifier.isRecent("2026-12-01", now: now))
        #expect(!MusicNotifier.isRecent("2026-01-01", now: now))
        #expect(MusicNotifier.isRecent(nil, now: now))
    }

    @MainActor @Test func inboxIsCappedAndPersisted() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("notices-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let suite = TestDefaults.make("notices-" + UUID().uuidString)!
        let n = MusicNotifier(directory: dir, defaults: suite)
        for i in 0..<120 { n.recordToast(Toast(text: "m\(i)", symbol: "bell", kind: i == 0 ? .error : .info)) }
        #expect(n.inbox.count == MusicNoticeState.inboxLimit)
        #expect(n.inbox.first?.title == "m119")
        n.setScenario(.podcasts, on: false)
        #expect(!n.prefs.isOn(.podcasts))
        n.markAllRead(); #expect(n.unread == 0)
    }

    @MainActor @Test func theInboxIsOnDiskAfterAFlushWithoutWaitingForTheSaveDelay() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("notices-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let suite = TestDefaults.make("notices-" + UUID().uuidString)!
        let n = MusicNotifier(directory: dir, defaults: suite)
        n.recordToast(Toast(text: "kept", symbol: "bell", kind: .info))
        n.flush()
        let again = MusicNotifier(directory: dir, defaults: TestDefaults.make("notices-" + UUID().uuidString)!)
        #expect(again.inbox.first?.title == "kept")
    }
}
