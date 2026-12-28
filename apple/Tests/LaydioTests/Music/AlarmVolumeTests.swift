import Foundation
import Testing
@testable import Laydio

@MainActor @Suite(.serialized) struct AlarmVolumeTests {
    private func hub() throws -> (MusicHub, URL, String) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("alarm-vol-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suite = "alarmvol.\(UUID().uuidString)"
        let hub = MusicHub(directory: root, defaults: try #require(TestDefaults.make(suite)))
        hub.player.stopAndClear()
        return (hub, root, suite)
    }

    @Test func theFadeEndsAtTheAlarmsOwnLevel() {
        #expect(MusicScheduleRules.alarmVolume(step: 0, of: 60, target: 0.6) == 0.05)
        #expect(abs(MusicScheduleRules.alarmVolume(step: 60, of: 60, target: 0.6) - 0.6) < 0.0001)
        #expect(MusicScheduleRules.alarmVolume(step: 30, of: 60, target: 0.6) < 0.6)
        #expect(MusicScheduleRules.alarmVolume(step: 10, of: 10, target: 0.01) == 0.05, "never below quiet")
    }

    @Test func theAlarmLevelDefaultsToHalfAndIsClamped() {
        var a = MusicSchedule(kind: .alarm, hour: 7, minute: 0)
        #expect(MusicScheduleRules.alarmLevel(a) == 0.5)
        a.alarmLevel = 0.8; #expect(abs(MusicScheduleRules.alarmLevel(a) - 0.8) < 0.0001)
        a.alarmLevel = 0; #expect(MusicScheduleRules.alarmLevel(a) == 0.1)
        a.alarmLevel = 7; #expect(MusicScheduleRules.alarmLevel(a) == 1)
    }

    @Test func anOldSavedAlarmWithoutALevelStillLoads() throws {
        let a = MusicSchedule(kind: .alarm, hour: 7, minute: 0)
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(a)) as? [String: Any])
        json["alarmLevel"] = nil
        let back = try JSONDecoder().decode(MusicSchedule.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(back.alarmLevel == nil)
    }

    @Test func anAlarmThatCannotStartPutsTheVolumeBack() throws {
        let (hub, root, suite) = try hub()
        defer { TestDefaults.make(suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        hub.player.volume = 0.4
        let scheduler = MusicScheduler(defaults: try #require(TestDefaults.make(suite)))
        var alarm = MusicSchedule(kind: .alarm, hour: 7, minute: 0)
        alarm.call = MusicCommandCall(name: "notACommand")
        scheduler.run(alarm, hub: hub)
        #expect(hub.player.volume == 0.4)
    }

    @Test func aMutedPlayerComesBackMutedWithItsRememberedLevel() throws {
        let (hub, root, suite) = try hub()
        defer { TestDefaults.make(suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let p = hub.player
        p.volume = 0.7
        p.toggleMute()                      // muted; 0.7 is what unmuting brings back
        #expect(p.volume == 0)
        let memory = p.rememberVolume()
        p.volume = 0.5                      // the alarm plays at its own level
        p.restoreVolume(memory)
        #expect(p.volume == 0, "still muted")
        p.toggleMute()
        #expect(abs(p.volume - 0.7) < 0.0001, "unmuting still gives the level from before, not the alarm's")
    }

    @Test func theWatchLetsGoWhenThePersonMovesTheVolume() {
        var w = MusicAlarmWatch(set: 0.5)
        #expect(w.tick(volume: 0.5, playing: true) == .keep)
        #expect(w.tick(volume: 0.8, playing: true) == .handedOver)
    }

    @Test func theWatchRestoresOnlyAfterTheMusicHasStopped() {
        var w = MusicAlarmWatch(set: 0.5)
        #expect(w.tick(volume: 0.5, playing: false) == .keep)
        #expect(w.tick(volume: 0.5, playing: true) == .keep, "a short pause does not end the alarm")
        #expect(w.tick(volume: 0.5, playing: false) == .keep)
        #expect(w.tick(volume: 0.5, playing: false) == .keep)
        #expect(w.tick(volume: 0.5, playing: false) == .restore)
    }

    @Test func whileAnAlarmOwnsTheVolumeTheSavedLevelIsThePersons() throws {
        let (hub, root, suite) = try hub()
        defer { TestDefaults.make(suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let p = hub.player
        p.volume = 0.3
        let memory = p.rememberVolume()
        p.volume = 0.5
        #expect(p.volumeToSave == 0.3, "quitting mid-alarm must not make the alarm's level the person's")
        p.restoreVolume(memory)
        #expect(p.volumeToSave == 0.3)
        p.volume = 0.8
        #expect(p.volumeToSave == 0.8, "after the alarm the live volume is saved again")
    }

    @Test func aPersonTakingTheVolumeOverEndsTheHold() throws {
        let (hub, root, suite) = try hub()
        defer { TestDefaults.make(suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let p = hub.player
        p.volume = 0.3
        _ = p.rememberVolume()
        p.volume = 0.9
        p.releaseVolumeHold()
        #expect(p.volumeToSave == 0.9)
    }

    @Test func anAlarmThatCannotStartLeavesNoHold() throws {
        let (hub, root, suite) = try hub()
        defer { TestDefaults.make(suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        hub.player.volume = 0.4
        let scheduler = MusicScheduler(defaults: try #require(TestDefaults.make(suite)))
        var alarm = MusicSchedule(kind: .alarm, hour: 7, minute: 0)
        alarm.call = MusicCommandCall(name: "notACommand")
        scheduler.run(alarm, hub: hub)
        hub.player.volume = 0.6
        #expect(hub.player.volumeToSave == 0.6)
    }

    @Test func theRealPlayerBringsBackThePersonsVolumeWhenTheSleepTimerEndsOverAnAlarm() throws {
        let (hub, root, suite) = try hub()
        defer { TestDefaults.make(suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let p = hub.player
        #expect(!p.endAlarmVolume(keeping: false), "no alarm, nothing to bring back")
        p.volume = 0.3
        _ = p.rememberVolume()
        p.volume = 0.6
        #expect(p.endAlarmVolume(keeping: false))
        #expect(p.volume == 0.3)
        #expect(p.volumeBeforeAlarm == nil)
        _ = p.rememberVolume()
        p.volume = 0.8
        #expect(p.endAlarmVolume(keeping: true))
        #expect(p.volume == 0.8, "the person's own change stays")
        #expect(p.volumeToSave == 0.8)
    }

    @Test func whileAFadeMovesTheVolumeTheSavedLevelIsThePersons() throws {
        let (hub, root, suite) = try hub()
        defer { TestDefaults.make(suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let p = hub.player
        p.volume = 0.8
        p.setSleepFading(true)
        p.setAutomatedVolume(0.3)
        #expect(p.volumeToSave == 0.8, "quitting mid-fade must not save a point on the way down")
        p.setSleepFading(false)
        p.volume = 0.3
        #expect(p.volumeToSave == 0.3)
    }
}
