import AVFoundation
import Testing
@testable import Laydio

@MainActor
struct EngineOwnershipTests {
    @Test func theEffectsEngineRecognisesOnlyItsOwnAudioEngine() {
        let effects = MusicEffectsEngine()
        let other = AVAudioEngine()
        #expect(!effects.owns(ObjectIdentifier(other)))
    }
}

struct OpusClockTests {
    @Test func opusIsNotScaledByTheTempoSetting() {
        #expect(MusicVolumeCurve.effectiveTempo(setting: 1.25, playingOpus: true) == 1)
        #expect(MusicVolumeCurve.effectiveTempo(setting: 1.25, playingOpus: false) == 1.25)
        #expect(MusicVolumeCurve.listening(100, tempo: MusicVolumeCurve.effectiveTempo(setting: 1.25, playingOpus: true)) == 100)
    }
}

struct ProxyListenerLossTests {
    @Test func aListenerThatDiesAfterStartingIsForgotten() async throws {
        let p = MusicStreamProxy()
        defer { p.stop() }
        p.prepare()
        for _ in 0..<100 where !p.isRunning { try await Task.sleep(for: .milliseconds(20)) }
        let listener = try #require(p.currentListener)
        listener.cancel()   // the system closes the socket of a suspended app the same way
        for _ in 0..<100 where p.isRunning { try await Task.sleep(for: .milliseconds(20)) }
        #expect(!p.isRunning)
    }
}

struct PluginKeyIndexTests {
    @Test func theIndexNameCannotBeUsedAsAKey() {
        #expect(PluginKeychain.set(plugin: "demo", key: "__keys", value: "x") == false)
        #expect(PluginKeychain.get(plugin: "demo", key: "__keys") == nil)
    }
}

struct ConverterNamingTests {
    @Test func aNameAnEarlierJobTookIsNotReused() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("conv-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let target = dir.appendingPathComponent("Track 01.m4a")
        #expect(MusicConverter.unused(target) == target)
        try Data("x".utf8).write(to: target)
        #expect(MusicConverter.unused(target).lastPathComponent == "Track 01 2.m4a")
        try Data("x".utf8).write(to: dir.appendingPathComponent("Track 01 2.m4a"))
        #expect(MusicConverter.unused(target).lastPathComponent == "Track 01 3.m4a")
    }
}

@MainActor
struct ToastAndInboxWordingTests {
    @Test func aQuietMessageIsShownAsWritten() {
        let toasts = MusicToasts()
        let center = ToastCenter()
        toasts.bind(center)
        center.onShow = nil
        toasts.show("Unreachable (Live) will not be recommended.", kind: .info)
        #expect(center.items.last?.text == "Unreachable (Live) will not be recommended.")
    }

    @Test func todayAndYesterdayAreNamed() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(MusicNoticeDay.title(cal.startOfDay(for: now), now: now, calendar: cal) == Localized.string("Today"))
        let y = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: now))!
        #expect(MusicNoticeDay.title(y, now: now, calendar: cal) == Localized.string("Yesterday"))
    }
}
