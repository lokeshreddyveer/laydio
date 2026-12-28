import Foundation
import Testing
@testable import Laydio

@MainActor private final class RampFake: MusicRampPlayer, MusicSleepPlayback {
    private var automating = false
    private(set) var persons: Float = 0.8
    private(set) var personWrites = 0
    var ceiling: Float = 1
    var volume: Float = 0.8 {
        didSet {
            if volume > ceiling { volume = ceiling; return }
            if !automating { persons = volume; personWrites += 1; fadeBase = nil }
        }
    }
    func cancelHold(restoring live: Float) { before = nil; setAutomatedVolume(live) }
    func setAutomatedVolume(_ v: Float) { automating = true; volume = v; automating = false }
    var levelToScale: Float { fadeBase ?? (alarmHoldActive ? volume : persons) }
    var isPlaying = true
    var isBuffering = false
    var position: TimeInterval = 10
    var duration: TimeInterval = 200
    var currentUID: String? = "p:1"
    var pauses = 0
    var sleepFadeActive = false
    var fadeBase: Float?
    var alarmHoldActive: Bool { before != nil }
    private(set) var before: MusicPlayer.VolumeMemory?
    func pause() { pauses += 1; isPlaying = false }
    func rememberVolume() -> MusicPlayer.VolumeMemory { let m = MusicPlayer.VolumeMemory(volume: persons, mute: MusicMuteMemory()); before = m; return m }
    func restoreVolume(_ m: MusicPlayer.VolumeMemory) { before = nil; setAutomatedVolume(m.volume); persons = volume }
    func releaseVolumeHold() { before = nil }
    func setSleepFading(_ on: Bool) { sleepFadeActive = on }
    func endAlarmVolume(keeping: Bool) -> Bool {
        guard let m = before else { return false }
        if keeping { releaseVolumeHold() } else { restoreVolume(m) }
        return true
    }
}

@MainActor private func until(_ what: @MainActor () -> Bool) async -> Bool {
    for _ in 0..<2500 {
        if what() { return true }
        try? await Task.sleep(nanoseconds: 2_000_000)
    }
    return what()
}

@MainActor @Suite(.serialized) struct VolumeRampTests {
    private let step: UInt64 = 20_000_000

    @Test func aStopOverARunningAlarmBringsBackTheVolumeFromBeforeIt() async {
        let p = RampFake(); p.volume = 0.2
        let ramps = MusicVolumeRamps(stepNanoseconds: step)
        let b1 = ramps.beginAlarm(p)
        ramps.riseAlarm(p, b1, steps: 5, target: 0.5)
        #expect(await until { p.volume > 0.1 })
        ramps.fadeOutAndPause(p)
        #expect(await until { p.pauses == 1 })
        #expect(p.volume == 0.2, "the person's level, not the alarm's")
        #expect(!ramps.alarmIsRunning)
        #expect(p.before == nil)
    }

    @Test func anAlarmOverAStopFadeRemembersTheLevelTheFadeStartedFrom() async {
        let p = RampFake(); p.volume = 0.8
        let ramps = MusicVolumeRamps(stepNanoseconds: step)
        ramps.fadeOutAndPause(p)
        #expect(await until { p.volume < 0.6 }, "part-way down")
        let b2 = ramps.beginAlarm(p)
        #expect(p.before?.volume == 0.8, "not a point on the way down")
        #expect(p.volume == 0.05)
        try? await Task.sleep(nanoseconds: step * 4)
        #expect(p.volume == 0.05, "the cancelled fade writes nothing more")
        #expect(p.pauses == 0)
    }

    @Test func aSecondStopMidFadeKeepsTheOriginalLevel() async {
        let p = RampFake(); p.volume = 0.8
        let ramps = MusicVolumeRamps(stepNanoseconds: step)
        ramps.fadeOutAndPause(p)
        #expect(await until { p.volume < 0.6 })
        ramps.fadeOutAndPause(p)
        #expect(await until { p.pauses == 1 })
        #expect(p.volume == 0.8)
    }

    @Test func aSecondAlarmKeepsTheFirstOnesMemory() async {
        let p = RampFake(); p.volume = 0.3
        let ramps = MusicVolumeRamps(stepNanoseconds: step)
        let b3 = ramps.beginAlarm(p)
        ramps.riseAlarm(p, b3, steps: 5, target: 0.6)
        #expect(await until { p.volume > 0.2 })
        let b4 = ramps.beginAlarm(p)
        #expect(p.before?.volume == 0.3)
        ramps.riseAlarm(p, b4, steps: 5, target: 0.6)
        p.isPlaying = false
        #expect(await until { p.volume == 0.3 })
        #expect(!ramps.alarmIsRunning)
    }

    @Test func theVolumeComesBackWhenTheAlarmSoundEnds() async {
        let p = RampFake(); p.volume = 0.4
        let ramps = MusicVolumeRamps(stepNanoseconds: step)
        let b5 = ramps.beginAlarm(p)
        ramps.riseAlarm(p, b5, steps: 5, target: 0.7)
        #expect(await until { abs(p.volume - 0.7) < 0.001 })
        p.isPlaying = false
        #expect(await until { p.volume == 0.4 })
        #expect(p.before == nil)
    }

    @Test func aPersonTurningTheVolumeDuringTheRiseKeepsTheirLevelAndEndsTheHold() async {
        let p = RampFake(); p.volume = 0.4
        let ramps = MusicVolumeRamps(stepNanoseconds: step)
        let b6 = ramps.beginAlarm(p)
        ramps.riseAlarm(p, b6, steps: 20, target: 0.9)
        #expect(await until { p.volume > 0.1 })
        p.volume = 0.33
        #expect(await until { !ramps.alarmIsRunning })
        try? await Task.sleep(nanoseconds: step * 4)
        #expect(p.volume == 0.33)
        #expect(p.before == nil)
    }

    @Test func anAlarmThatCannotStartPutsTheVolumeBack() {
        let p = RampFake(); p.volume = 0.4
        let ramps = MusicVolumeRamps(stepNanoseconds: step)
        let b7 = ramps.beginAlarm(p)
        ramps.failAlarm(p, b7)
        #expect(p.volume == 0.4)
        #expect(!ramps.alarmIsRunning)
    }

    @Test func aStopWhileNothingPlaysChangesNothing() {
        let p = RampFake(); p.volume = 0.4; p.isPlaying = false
        let ramps = MusicVolumeRamps(stepNanoseconds: step)
        ramps.fadeOutAndPause(p)
        #expect(p.volume == 0.4 && p.pauses == 0)
    }

    // The sleep timer over an alarm.

    private final class Clock { var now = Date(timeIntervalSince1970: 1_000_000) }

    private func timer(_ p: RampFake, _ clock: Clock) -> MusicSleepTimer {
        let t = MusicSleepTimer(player: p, now: { clock.now }, autoTick: false)
        t.start(.minutes(1))
        return t
    }

    @Test func theSleepTimerEndingOverAnAlarmBringsBackThePersonsVolume() {
        let p = RampFake(); p.volume = 0.3
        _ = p.rememberVolume()                 // the alarm took the volume
        p.volume = 0.6                         // and plays at its own level
        let clock = Clock()
        let t = timer(p, clock)
        clock.now.addTimeInterval(55); t.tick()
        #expect(p.sleepFadeActive)
        #expect(p.volume < 0.6)
        clock.now.addTimeInterval(6); t.tick()
        #expect(p.volume == 0.3, "not the alarm's 0.6")
        #expect(p.before == nil)
        #expect(!p.sleepFadeActive)
    }

    @Test func theSleepTimerWithoutAnAlarmRestoresItsOwnStartLevel() {
        let p = RampFake(); p.volume = 0.7
        let clock = Clock()
        let t = timer(p, clock)
        clock.now.addTimeInterval(55); t.tick()
        clock.now.addTimeInterval(6); t.tick()
        #expect(p.volume == 0.7)
    }

    @Test func thePersonMovingTheSliderDuringTheSleepFadeKeepsTheirLevelAndEndsTheAlarmHold() {
        let p = RampFake(); p.volume = 0.3
        _ = p.rememberVolume()
        p.volume = 0.6
        let clock = Clock()
        let t = timer(p, clock)
        clock.now.addTimeInterval(55); t.tick()
        p.volume = 0.45
        clock.now.addTimeInterval(1); t.tick()
        #expect(!p.sleepFadeActive, "their change wins")
        clock.now.addTimeInterval(6); t.tick()
        #expect(p.volume == 0.45)
        #expect(p.before == nil, "the alarm's hold is let go")
    }

    @Test func theAlarmWatchDoesNotTakeTheSleepFadeForThePersonsHand() async {
        let p = RampFake(); p.volume = 0.3
        let ramps = MusicVolumeRamps(stepNanoseconds: step)
        let b8 = ramps.beginAlarm(p)
        ramps.riseAlarm(p, b8, steps: 3, target: 0.6)
        #expect(await until { abs(p.volume - 0.6) < 0.001 })
        p.setSleepFading(true)
        p.setAutomatedVolume(0.4)              // the timer's fade
        try? await Task.sleep(nanoseconds: step * 3)
        #expect(ramps.alarmIsRunning, "still the alarm's to restore")
        #expect(p.before != nil)
        p.setSleepFading(false)
        p.restoreVolume(p.before!)             // the timer ended and brought the person's level back
        p.isPlaying = false
        #expect(await until { !ramps.alarmIsRunning })
        #expect(p.volume == 0.3)
    }

    // Findings from the final audit.

    @Test func aPauseDuringTheRiseEndsTheAlarmAndBringsBackThePersonsVolume() async {
        let p = RampFake(); p.volume = 0.2
        let ramps = MusicVolumeRamps(stepNanoseconds: step)
        let b9 = ramps.beginAlarm(p)
        ramps.riseAlarm(p, b9, steps: 40, target: 0.9)
        #expect(await until { p.volume > 0.15 })
        p.isPlaying = false
        #expect(await until { p.volume == 0.2 })
        try? await Task.sleep(nanoseconds: step * 4)
        #expect(p.volume == 0.2, "the rise does not go on over silence or other music")
        #expect(!ramps.alarmIsRunning)
    }

    @Test func theSleepTimerEndingDuringTheRiseStopsTheRise() async {
        let p = RampFake(); p.volume = 0.3
        let ramps = MusicVolumeRamps(stepNanoseconds: step)
        let b10 = ramps.beginAlarm(p)
        ramps.riseAlarm(p, b10, steps: 40, target: 0.9)
        #expect(await until { p.volume > 0.15 })
        p.setSleepFading(true)
        _ = p.endAlarmVolume(keeping: false)    // the timer finished: the person's level is back, the hold is gone
        p.setSleepFading(false)
        p.isPlaying = false
        try? await Task.sleep(nanoseconds: step * 6)
        #expect(p.volume == 0.3, "not raised again while paused")
        #expect(!ramps.alarmIsRunning)
    }

    @Test func aSliderChangeDuringASleepFadeOverAnAlarmIsNotRevertedLater() async {
        let p = RampFake(); p.volume = 0.3
        let ramps = MusicVolumeRamps(stepNanoseconds: step)
        let b11 = ramps.beginAlarm(p)
        ramps.riseAlarm(p, b11, steps: 3, target: 0.6)
        #expect(await until { abs(p.volume - 0.6) < 0.001 })
        let clock = Date(timeIntervalSince1970: 3_000_000)
        let t = MusicSleepTimer(player: p, now: { clock }, autoTick: false)
        t.start(.minutes(1))
        // The timer's fade starts, then the person moves the slider.
        let later = Clock2(clock.addingTimeInterval(55))
        let t2 = MusicSleepTimer(player: p, now: { later.now }, autoTick: false)
        t2.start(.minutes(1)); later.now = clock.addingTimeInterval(55 + 60 - 5); t2.tick()
        p.volume = 0.45
        later.now = later.now.addingTimeInterval(1); t2.tick()
        try? await Task.sleep(nanoseconds: step * 8)
        #expect(p.volume == 0.45, "their choice stays")
        #expect(!ramps.alarmIsRunning)
    }

    @Test func mutingDuringAStopFadeStaysMutedAndPlaybackStillPauses() async {
        let p = RampFake(); p.volume = 0.8
        let ramps = MusicVolumeRamps(stepNanoseconds: step)
        ramps.fadeOutAndPause(p)
        #expect(await until { p.volume < 0.6 })
        p.volume = 0
        #expect(await until { p.pauses == 1 })
        #expect(p.volume == 0, "not made audible again")
        #expect(p.fadeBase == nil)
    }

    @Test func aFadeRemembersThePersonsLevelNotAPointOnTheWayDown() async {
        let p = RampFake(); p.volume = 0.8
        let ramps = MusicVolumeRamps(stepNanoseconds: step)
        ramps.fadeOutAndPause(p)
        #expect(await until { p.volume < 0.6 })
        #expect(p.fadeBase == 0.8)
        ramps.fadeOutAndPause(p)               // a second stop mid-fade starts from the same level
        #expect(await until { p.pauses == 1 })
        #expect(p.volume == 0.8)
        #expect(p.fadeBase == nil)
    }

    @Test func anAlarmDuringTheSleepTimersFadeRemembersTheTimersStartLevel() {
        let p = RampFake(); p.volume = 0.8
        p.setSleepFading(true); p.setAutomatedVolume(0.56)
        _ = p.rememberVolume()
        #expect(p.before?.volume == 0.8)
    }
    // Findings from the second independent audit: three things moving one slider.

    @Test func aSecondAlarmThatFailsLeavesTheFirstOneRunning() async {
        let p = RampFake(); p.volume = 0.3
        let ramps = MusicVolumeRamps(stepNanoseconds: step)
        let first = ramps.beginAlarm(p)
        ramps.riseAlarm(p, first, steps: 6, target: 0.6)
        #expect(await until { p.volume > 0.15 })
        let second = ramps.beginAlarm(p)
        #expect(second.hadAlarm)
        ramps.failAlarm(p, second)
        #expect(p.before?.volume == 0.3, "the first alarm still holds the person's level")
        #expect(await until { abs(p.volume - 0.6) < 0.001 }, "and keeps rising")
        p.isPlaying = false
        #expect(await until { p.volume == 0.3 })
        #expect(!ramps.alarmIsRunning)
    }

    @Test func anAlarmThatFailsOverAStopFadeCarriesTheStopOnFromWhereItWas() async {
        let p = RampFake(); p.volume = 0.8
        let ramps = MusicVolumeRamps(stepNanoseconds: step)
        ramps.fadeOutAndPause(p)
        #expect(await until { p.volume < 0.6 })
        let mid = p.volume
        let start = ramps.beginAlarm(p)
        ramps.failAlarm(p, start)
        #expect(p.volume == mid, "put back as found, not thrown up to the person's level")
        #expect(await until { p.pauses == 1 }, "the stop was not lost")
        #expect(p.volume == 0.8)
    }

    @Test func aStopFadeWritesNothingWhileTheSleepTimerFadesButStillEndsInItsPause() async {
        let p = RampFake(); p.volume = 0.8
        let ramps = MusicVolumeRamps(stepNanoseconds: step)
        ramps.fadeOutAndPause(p)
        #expect(await until { p.volume < 0.7 })
        p.setSleepFading(true)
        let held = p.volume
        try? await Task.sleep(nanoseconds: step * 3)
        #expect(p.volume == held, "the timer owns the slider meanwhile")
        #expect(await until { p.pauses == 1 }, "a scheduled stop is not lost")
        #expect(p.fadeBase == nil)
    }

    @Test func aStopDuringTheSleepTimersFadeLeavesTheSliderToTheTimer() async {
        let p = RampFake(); p.volume = 0.5
        p.setSleepFading(true)
        let ramps = MusicVolumeRamps(stepNanoseconds: step)
        ramps.fadeOutAndPause(p)
        try? await Task.sleep(nanoseconds: step * 4)
        #expect(p.volume == 0.5)
        #expect(await until { p.pauses == 1 })
    }

    @Test func theSleepTimerBeginningDuringAStopFadeBringsBackThePersonsLevelAtTheEnd() async {
        let p = RampFake(); p.volume = 0.8
        let ramps = MusicVolumeRamps(stepNanoseconds: step)
        ramps.fadeOutAndPause(p)
        #expect(await until { p.volume < 0.6 })
        let mid = p.volume
        let clock = Clock2(Date(timeIntervalSince1970: 4_000_000))
        let t = MusicSleepTimer(player: p, now: { clock.now }, autoTick: false)
        t.start(.minutes(1))
        clock.now = clock.now.addingTimeInterval(50.5); t.tick()
        #expect(p.volume <= mid, "no jump up from where the stop had got to")
        clock.now = clock.now.addingTimeInterval(10); t.tick()
        #expect(p.pauses == 1)
        #expect(p.volume == 0.8, "not the part-way point the stop had reached")
    }

    @Test func cancellingTheTimerForAnAlarmLeavesTheVolumeToTheAlarm() {
        for restoring in [true, false] {
            let p = RampFake(); p.volume = 0.8
            let clock = Clock2(Date(timeIntervalSince1970: 6_000_000))
            let t = MusicSleepTimer(player: p, now: { clock.now }, autoTick: false)
            t.start(.minutes(1))
            clock.now = clock.now.addingTimeInterval(55); t.tick()
            let mid = p.volume
            #expect(mid < 0.8)
            t.cancel(restoringVolume: restoring)
            #expect(p.volume == (restoring ? 0.8 : mid))
        }
    }

    @Test func anAlarmThatStartsDuringTheSleepTimersFadeIsNotLostAndTheTimerEnds() async {
        let p = RampFake(); p.volume = 0.8
        let ramps = MusicVolumeRamps(stepNanoseconds: step)
        let clock = Clock2(Date(timeIntervalSince1970: 5_000_000))
        let t = MusicSleepTimer(player: p, now: { clock.now }, autoTick: false)
        t.start(.minutes(1))
        clock.now = clock.now.addingTimeInterval(55); t.tick()
        #expect(p.sleepFadeActive && p.volume < 0.8)
        let start = ramps.beginAlarm(p)
        #expect(p.before?.volume == 0.8, "the person's level, not a point on the fade")
        t.cancel(restoringVolume: false)
        ramps.riseAlarm(p, start, steps: 4, target: 0.6)
        #expect(!t.isRunning && !p.sleepFadeActive)
        #expect(await until { abs(p.volume - 0.6) < 0.001 }, "the alarm rises to its own level")
        clock.now = clock.now.addingTimeInterval(20); t.tick()
        #expect(p.pauses == 0, "a cancelled timer does not pause the alarm")
        p.isPlaying = false
        #expect(await until { p.volume == 0.8 })
    }

    @Test func rampWritesAreNotThePersonsLevelAndLeaveUnmuteAlone() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ramp-mute-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suite = "rampmute.\(UUID().uuidString)"
        defer { TestDefaults.make(suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let hub = MusicHub(directory: root, defaults: try #require(TestDefaults.make(suite)))
        let p = hub.player
        p.volume = 0.7
        p.setAutomatedVolume(0.05)
        p.setAutomatedVolume(0.5)
        #expect(p.personsLevel == 0.7)
        #expect(p.volumeToSave == 0.7)
        #expect(p.levelToScale == 0.7, "a fade scales from the person's level")
        #expect(p.rememberVolume().volume == 0.7, "an alarm remembers the person's level, not a step of the ramp")
        p.releaseVolumeHold()
        p.toggleMute()
        p.toggleMute()
        #expect(p.volume == 0.7, "unmuting brings back the person's level, not a step of the ramp")
        p.volume = 0.2
        #expect(p.personsLevel == 0.2)
    }

    @Test func anAlarmWithAnotherSoundOverASleepTimerCancelsTheTimerThroughTheScheduler() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("alarm-sleep-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suite = "alarmsleep.\(UUID().uuidString)"
        defer { TestDefaults.make(suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let hub = MusicHub(directory: root, defaults: try #require(TestDefaults.make(suite)))
        hub.player.stopAndClear()
        hub.player.volume = 0.4
        let scheduler = MusicScheduler(defaults: try #require(TestDefaults.make(suite)))
        var alarm = MusicSchedule(kind: .alarm, hour: 7, minute: 0)
        alarm.call = MusicCommandCall(name: "notACommand")
        hub.sleepTimer.start(.minutes(30))
        scheduler.run(alarm, hub: hub)
        #expect(hub.sleepTimer.isRunning, "an alarm that could not start leaves the night's timer alone")
        hub.sleepTimer.cancel()
        alarm.call = MusicCommandCall(name: "shuffleOn")
        hub.sleepTimer.start(.minutes(30))
        scheduler.run(alarm, hub: hub)
        #expect(!hub.sleepTimer.isRunning, "a wake-up alarm is not paused by it")
        #expect(hub.player.volumeBeforeAlarm?.volume == 0.4)
        #expect(hub.player.volume == 0.05)
    }
    // Findings from the third independent audit.

    @Test func aStopThatOverlapsASleepFadeOverAnAlarmLeavesNothingStale() async {
        let p = RampFake(); p.volume = 0.2
        let ramps = MusicVolumeRamps(stepNanoseconds: step)
        let b = ramps.beginAlarm(p)
        ramps.riseAlarm(p, b, steps: 3, target: 0.5)
        #expect(await until { abs(p.volume - 0.5) < 0.001 })
        ramps.fadeOutAndPause(p)
        p.setSleepFading(true)
        try? await Task.sleep(nanoseconds: step * 3)
        p.setSleepFading(false)                 // the timer was cancelled
        #expect(await until { p.pauses == 1 })
        #expect(p.volume == 0.2, "the person's level comes back")
        #expect(p.before == nil && !ramps.alarmIsRunning)
        p.volume = 0.8
        p.isPlaying = true
        ramps.fadeOutAndPause(p)
        #expect(await until { p.pauses == 2 })
        #expect(p.volume == 0.8, "no stale alarm memory restores 0.2")
    }

    @Test func aStopAfterTheAlarmsHoldWasGivenUpDoesNotRestoreAStaleLevel() async {
        let p = RampFake(); p.volume = 0.2
        let ramps = MusicVolumeRamps(stepNanoseconds: step)
        let b = ramps.beginAlarm(p)
        ramps.riseAlarm(p, b, steps: 40, target: 0.9)
        _ = p.endAlarmVolume(keeping: false)    // the sleep timer ended and gave the level back
        p.volume = 0.8
        ramps.fadeOutAndPause(p)
        #expect(await until { p.pauses == 1 })
        #expect(p.volume == 0.8)
    }

    @Test func aPersonsWriteEndsAStopFadesClaimOnTheLevelInTheRealPlayer() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ramp-base-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suite = "rampbase.\(UUID().uuidString)"
        defer { TestDefaults.make(suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let p = MusicHub(directory: root, defaults: try #require(TestDefaults.make(suite))).player
        p.volume = 0.8
        p.fadeBase = 0.8
        let before = p.personWrites
        p.setAutomatedVolume(0.4)
        #expect(p.fadeBase == 0.8 && p.personWrites == before)
        p.volume = 0
        #expect(p.fadeBase == nil && p.personWrites == before + 1)
        #expect(p.levelToScale == 0)
    }

    @Test func theVolumeLimitIsNotTakenForThePersonsHand() async {
        let p = RampFake(); p.volume = 1; p.ceiling = 0.8
        let clock = Clock2(Date(timeIntervalSince1970: 7_000_000))
        let t = MusicSleepTimer(player: p, now: { clock.now }, autoTick: false)
        t.start(.minutes(1))
        clock.now = clock.now.addingTimeInterval(51); t.tick()
        clock.now = clock.now.addingTimeInterval(4); t.tick()
        #expect(abs(p.volume - 0.5) < 0.001, "the sleep fade went on below the limit")
        let q = RampFake(); q.volume = 1; q.ceiling = 0.8
        let ramps = MusicVolumeRamps(stepNanoseconds: step)
        ramps.fadeOutAndPause(q)
        #expect(await until { q.volume < 0.3 }, "the stop fade is not abandoned at the limit")
        #expect(await until { q.pauses == 1 })
    }

    @Test func aChangeInTheLastSecondOfTheSleepFadeIsKept() {
        let p = RampFake(); p.volume = 0.8
        let clock = Clock2(Date(timeIntervalSince1970: 8_000_000))
        let t = MusicSleepTimer(player: p, now: { clock.now }, autoTick: false)
        t.start(.minutes(1))
        clock.now = clock.now.addingTimeInterval(58); t.tick()
        p.volume = 0.6
        clock.now = clock.now.addingTimeInterval(3); t.tick()
        #expect(p.pauses == 1)
        #expect(p.volume == 0.6)
    }

    @Test func mutingDuringAStopFadeThenASleepFadeStaysMuted() async {
        let p = RampFake(); p.volume = 0.8
        let ramps = MusicVolumeRamps(stepNanoseconds: step)
        ramps.fadeOutAndPause(p)
        #expect(await until { p.volume < 0.6 })
        p.volume = 0
        let clock = Clock2(Date(timeIntervalSince1970: 9_000_000))
        let t = MusicSleepTimer(player: p, now: { clock.now }, autoTick: false)
        t.start(.minutes(1))
        clock.now = clock.now.addingTimeInterval(55); t.tick()
        #expect(p.volume == 0, "the fade scales from the muted level")
    }

    @Test func aPersonsChangeInTheSameSecondTheSleepFadeBeginsStillEndsTheAlarm() async {
        let p = RampFake(); p.volume = 0.3
        let ramps = MusicVolumeRamps(stepNanoseconds: step)
        let b = ramps.beginAlarm(p)
        ramps.riseAlarm(p, b, steps: 40, target: 0.9)
        #expect(await until { p.volume > 0.15 })
        p.volume = 0.7
        p.setSleepFading(true)
        #expect(await until { !ramps.alarmIsRunning })
        p.setSleepFading(false)
        try? await Task.sleep(nanoseconds: step * 4)
        #expect(p.volume == 0.7)
        #expect(p.before == nil)
    }

    @Test func anAlarmThatFailsDuringTheSleepFadeLeavesTheFadeGoing() {
        let p = RampFake(); p.volume = 0.8
        let ramps = MusicVolumeRamps(stepNanoseconds: step)
        let clock = Clock2(Date(timeIntervalSince1970: 10_000_000))
        let t = MusicSleepTimer(player: p, now: { clock.now }, autoTick: false)
        t.start(.minutes(1))
        clock.now = clock.now.addingTimeInterval(55); t.tick()
        let mid = p.volume
        let start = ramps.beginAlarm(p)
        ramps.failAlarm(p, start)
        #expect(p.volume == mid)
        clock.now = clock.now.addingTimeInterval(2); t.tick()
        #expect(p.sleepFadeActive, "the fade was not mistaken for a person's change")
        #expect(p.volume < mid)
    }
}

private final class Clock2 { var now: Date; init(_ d: Date) { now = d } }
