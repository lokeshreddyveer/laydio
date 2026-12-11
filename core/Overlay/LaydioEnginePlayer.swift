import Foundation

/// The play queue for the Android and Windows apps: every rule (shuffle, repeat, Play next, laps, endless playback) is `MusicQueue`'s,
/// the code the iPhone app plays from. A host asks for a move ("queue.next"), gets the new state back, and plays `current`.
extension LaydioEngine {
    struct QueueAnswer: Encodable, Sendable {
        var tracks: [MusicTrack]
        var index: Int?
        var current: MusicTrack?
        var shuffle: Bool
        var repeatMode: String
        /// False when a move found nothing to play (end of the queue with repeat off).
        var moved: Bool
        var auto: [Bool]
        /// How shuffle orders the queue: "smart" or "random" (`MusicShuffleMode`).
        var shuffleMode: String
        /// The song that follows by itself, so the host can load it ahead; nil at the end of the queue or on repeat-one.
        var upNext: MusicTrack?
    }

    private func queueAnswer(moved: Bool = true) -> QueueAnswer {
        QueueAnswer(tracks: queue.entries.map(\.track), index: queue.index, current: queue.current?.track, shuffle: queue.shuffle,
                    repeatMode: queue.repeatMode.rawValue, moved: moved, auto: queue.entries.map(\.auto), shuffleMode: shuffleMode.rawValue, upNext: queue.peekNext()?.track)
    }

    func queueCall(_ method: String, _ a: Arguments) async -> QueueAnswer {
        switch method {
        case "queue.play":
            let tracks = a.tracks ?? []
            if a.flag == true, !tracks.isEmpty {
                // "Shuffle Play", as on iPhone: the opener is a weighted draw and the rest follows the shuffle engine.
                let signals = shuffleSignals()
                let start = MusicShuffleEngine.openingIndex(of: tracks, mode: shuffleMode, signals: signals, seed: UInt64.random(in: .min ... .max))
                queue.replace(with: tracks, startAt: start, sourceName: a.name)
                queue.setShuffle(true, fresh: true, shuffler: shuffler(signals))
            } else {
                queue.replace(with: tracks, startAt: a.index ?? 0, sourceName: a.name)
            }
        case "queue.next": return await advance(auto: a.flag ?? false)
        case "queue.previous":
            if queue.retreat() == nil { return queueAnswer(moved: false) }
        case "queue.jump": queue.jump(to: a.to ?? 0)
        case "queue.playNext": _ = queue.playNext(a.tracks ?? [])
        case "queue.add": _ = queue.addToQueue(a.tracks ?? [])
        case "queue.remove": _ = queue.remove(at: a.to ?? -1)
        case "queue.move": queue.move(from: a.index ?? 0, to: a.to ?? 0)
        case "queue.shuffle":
            if a.flag ?? !queue.shuffle { queue.setShuffle(true, shuffler: shuffler(shuffleSignals())) }
            else { queue.setShuffle(false); queue.lapShuffler = nil }
        case "queue.shuffleMode":
            MusicShuffleModeStore.save(MusicShuffleMode(rawValue: a.mode ?? "") ?? .defaultMode)
            if queue.shuffle { queue.reshuffleUpcoming(shuffler: shuffler(shuffleSignals())) }
            else { queue.setShuffle(true, shuffler: shuffler(shuffleSignals())) }
        case "queue.reshuffle":
            if queue.shuffle { queue.reshuffleUpcoming(shuffler: shuffler(shuffleSignals())) }
        case "queue.repeat": queue.repeatMode = MusicRepeat(rawValue: a.mode ?? "") ?? .off
        case "queue.clear": queue.clear(keepCurrent: true)
        default: break
        }
        return queueAnswer()
    }

    /// The saved shuffle mode. Suggestions mixed into the queue are not offered here yet, so that choice orders like Smart.
    private var shuffleMode: MusicShuffleMode { MusicShuffleModeStore.load() == .random ? .random : .smart }

    /// What the shuffle knows about the person's songs (play recency, likes, play counts), as the iPhone's player builds it.
    private func shuffleSignals() -> MusicShuffleSignals {
        var signals = MusicShuffleSignals()
        let history = library.history
        for r in history where (signals.lastPlayed[r.track.uid] ?? .distantPast) < r.at { signals.lastPlayed[r.track.uid] = r.at }
        signals.favourites = Set(library.liked.map(\.uid))
        var plays: [String: Int] = [:]
        for r in history { plays[r.track.uid, default: 0] += 1 }
        let top = Double(max(1, plays.values.max() ?? 1))
        for (key, count) in plays { signals.affinity[key] = Double(count) / top }
        return signals
    }

    /// The shared shuffle engine's order, also installed for each later lap when the queue repeats.
    private func shuffler(_ known: MusicShuffleSignals) -> MusicQueue.Shuffler {
        var signals = known
        signals.previousOrder = queue.entries.map(\.track.uid)
        let seed = UInt64.random(in: .min ... .max)
        queue.lapShuffler = MusicShuffleEngine.lapShuffler(mode: shuffleMode, signals: signals, seed: seed &+ 1)
        return MusicShuffleEngine.shuffler(mode: shuffleMode, signals: signals, seed: seed, lead: queue.current?.track)
    }

    /// The next song, as when one ends (`auto`) or when Next is tapped. Near the end, endless playback adds similar songs first.
    private func advance(auto: Bool) async -> QueueAnswer {
        if library.settings.endlessPlayback, queue.firstAutoplayIndex == nil, let cur = queue.index, queue.entries.count - cur <= 2, queue.repeatMode == .off, let track = queue.current?.track {
            let known = Set(queue.entries.map(\.track.uid))
            let fresh = await more(track).filter { !known.contains($0.uid) }
            queue.append(fresh, auto: true)
        }
        return queueAnswer(moved: queue.advance(auto: auto) != nil)
    }
}
