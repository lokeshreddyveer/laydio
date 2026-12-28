import Foundation

/// What the volume ramps need from a player.
@MainActor protocol MusicRampPlayer: AnyObject {
    var volume: Float { get }
    var isPlaying: Bool { get }
    /// Counts the person's own volume changes.
    var personWrites: Int { get }
    /// The alarm could not start: the volume goes back to `live`.
    func cancelHold(restoring live: Float)
    /// A volume change made by a ramp, not by the person.
    func setAutomatedVolume(_ v: Float)
    /// What a fade scales from: a running stop fade's start, the alarm's level while one holds the volume, otherwise the person's level.
    var levelToScale: Float { get }
    /// True while the sleep timer is the one moving the volume.
    var sleepFadeActive: Bool { get }
    /// True while the player holds the person's volume from before an alarm.
    var alarmHoldActive: Bool { get }
    /// The person's level while a fade (the sleep timer's or a stop's) is moving the volume; nil otherwise.
    var fadeBase: Float? { get set }
    func pause()
    func rememberVolume() -> MusicPlayer.VolumeMemory
    func restoreVolume(_ memory: MusicPlayer.VolumeMemory)
    func releaseVolumeHold()
}

extension MusicPlayer: MusicRampPlayer {}

/// The two things that move the volume over time: an alarm rising to its own level, and a stop falling away. One owner, so they cannot fight:
/// whichever starts second first puts the volume back where the other found it.
@MainActor
final class MusicVolumeRamps {
    private var task: Task<Void, Never>?
    private var alarmMemory: MusicPlayer.VolumeMemory?
    /// The level a running stop fade started from; set only while that fade is running.
    private var stopOriginal: Float?
    private let step: UInt64
    /// Steps the running stop fade has done.
    private var stopDone = 0

    init(stepNanoseconds: UInt64 = 1_000_000_000) { step = stepNanoseconds }

    var alarmIsRunning: Bool { alarmMemory != nil }

    /// Stops a running ramp where it is; the volume is left as it is, for whatever takes over to set.
    private func abandonRamp(_ p: any MusicRampPlayer) {
        task?.cancel(); task = nil
        stopOriginal = nil; p.fadeBase = nil
    }

    /// What `beginAlarm` found, for `riseAlarm` and `failAlarm`.
    struct AlarmStart {
        /// Another alarm already held the volume.
        var hadAlarm: Bool
        /// The volume as it was when the alarm began (it may be part-way down a fade).
        var live: Float
        /// A stop fade that was set aside for this alarm: its starting level and the steps it had done.
        var stop: (original: Float, done: Int)?
    }

    /// Takes the volume for an alarm. A second alarm over a running one leaves it untouched until its own sound has started: it keeps the first one's
    /// memory (the volume now is the alarm's own), and a second alarm that fails must not disturb the first.
    func beginAlarm(_ p: any MusicRampPlayer) -> AlarmStart {
        // A memory whose hold is gone (the sleep timer's end, a stop) is stale.
        if !p.alarmHoldActive { alarmMemory = nil }
        let live = p.volume
        if alarmMemory != nil { return AlarmStart(hadAlarm: true, live: live, stop: nil) }
        let stop = stopOriginal.map { ($0, stopDone) }
        abandonRamp(p)
        alarmMemory = p.rememberVolume()
        p.setAutomatedVolume(0.05)
        return AlarmStart(hadAlarm: false, live: live, stop: stop)
    }

    /// The alarm's sound could not start: a first alarm's volume goes back as it was (and a stop fade it set aside carries on from its step); a second alarm changes nothing.
    func failAlarm(_ p: any MusicRampPlayer, _ start: AlarmStart) {
        guard !start.hadAlarm else { return }
        if alarmMemory != nil { p.cancelHold(restoring: start.live) }
        alarmMemory = nil
        if let stop = start.stop, p.isPlaying { runStop(p, original: stop.original, from: stop.done) }
    }

    /// Raises the volume to the alarm's level, then waits for the sound to end and puts the earlier volume back.
    /// A volume the person sets meanwhile is theirs, and so is a pause: the alarm ends there, rise included.
    func riseAlarm(_ p: any MusicRampPlayer, _ start: AlarmStart, steps: Int, target: Float) {
        guard let memory = alarmMemory else { return }
        // A second alarm's sound replaced the first: its rise starts over from quiet, and a stop fade over the first is dropped.
        if start.hadAlarm { abandonRamp(p); p.setAutomatedVolume(0.05) }
        let step = self.step
        task = Task { @MainActor [weak self] in
            var watch = MusicAlarmWatch(set: p.volume)
            let writes = p.personWrites
            var sleeping = false
            var heardPlaying = false
            var i = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: step)
                if Task.isCancelled { return }
                // Something else (the sleep timer ending, a stop) already gave the volume back: the alarm has nothing left to do.
                guard p.alarmHoldActive else { self?.alarmMemory = nil; return }
                // Counted, not guessed from the level: the person's own write ends the alarm even in the second the sleep timer begins its fade.
                if p.personWrites != writes { self?.alarmMemory = nil; p.releaseVolumeHold(); return }
                // The sleep timer's fade (and its end) is not the person taking the volume over.
                if p.sleepFadeActive { sleeping = true; watch.set = p.volume; continue }
                if sleeping { sleeping = false; watch.set = p.volume }
                if p.isPlaying { heardPlaying = true }
                // Until the rise is over a sound that has not been heard yet is still starting; after that, silence counts and the old volume comes back.
                switch watch.tick(volume: p.volume, playing: p.isPlaying || (!heardPlaying && i < steps)) {
                case .handedOver: self?.alarmMemory = nil; p.releaseVolumeHold(); return
                case .restore: p.restoreVolume(memory); self?.alarmMemory = nil; return
                case .keep: break
                }
                if i < steps {
                    i += 1
                    p.setAutomatedVolume(MusicScheduleRules.alarmVolume(step: i, of: steps, target: target))
                    watch.set = p.volume
                }
            }
        }
    }

    /// A gentle stop: the volume falls over ten steps, then playback pauses and the volume comes back.
    /// Over a running alarm the level that comes back is the one from before the alarm. A volume the person sets during the fade is theirs:
    /// the fade stops writing, playback still pauses at the end, and nothing is put back.
    func fadeOutAndPause(_ p: any MusicRampPlayer) {
        guard p.isPlaying else { return }
        if !p.alarmHoldActive { alarmMemory = nil }
        let original = p.levelToScale
        abandonRamp(p)
        runStop(p, original: original, from: 0)
    }

    /// Steps `done` + 1 to 10. While the sleep timer fades it writes nothing (the timer owns the slider), but the stop still ends in its pause.
    private func runStop(_ p: any MusicRampPlayer, original: Float, from done: Int) {
        let memory = alarmMemory
        stopOriginal = original
        stopDone = done
        p.fadeBase = original
        let step = self.step
        task = Task { @MainActor [weak self] in
            var last = p.volume
            var theirs = false
            for i in (done + 1)...10 {
                try? await Task.sleep(nanoseconds: step)
                if Task.isCancelled { return }
                self?.stopDone = i
                if p.sleepFadeActive { last = p.volume; continue }
                if !theirs, abs(p.volume - last) > 0.002 { theirs = true }
                if !theirs {
                    p.setAutomatedVolume(original * (1 - Float(i) / 10))
                    last = p.volume
                }
            }
            p.pause()
            self?.stopOriginal = nil
            p.fadeBase = nil
            self?.alarmMemory = nil
            if theirs { p.releaseVolumeHold() }
            else if let memory { p.restoreVolume(memory) }
            else { p.setAutomatedVolume(original) }
        }
    }
}
