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
    }

    private func queueAnswer(moved: Bool = true) -> QueueAnswer {
        QueueAnswer(tracks: queue.entries.map(\.track), index: queue.index, current: queue.current?.track, shuffle: queue.shuffle,
                    repeatMode: queue.repeatMode.rawValue, moved: moved, auto: queue.entries.map(\.auto))
    }

    func queueCall(_ method: String, _ a: Arguments) async -> QueueAnswer {
        switch method {
        case "queue.play":
            queue.replace(with: a.tracks ?? [], startAt: a.index ?? 0, sourceName: a.name)
            if a.flag == true { queue.setShuffle(true) }
        case "queue.next": return await advance(auto: a.flag ?? false)
        case "queue.previous":
            if queue.retreat() == nil { return queueAnswer(moved: false) }
        case "queue.jump": queue.jump(to: a.to ?? 0)
        case "queue.playNext": _ = queue.playNext(a.tracks ?? [])
        case "queue.add": _ = queue.addToQueue(a.tracks ?? [])
        case "queue.remove": _ = queue.remove(at: a.to ?? -1)
        case "queue.move": queue.move(from: a.index ?? 0, to: a.to ?? 0)
        case "queue.shuffle": queue.setShuffle(a.flag ?? !queue.shuffle)
        case "queue.repeat": queue.repeatMode = MusicRepeat(rawValue: a.mode ?? "") ?? .off
        case "queue.clear": queue.clear(keepCurrent: true)
        default: break
        }
        return queueAnswer()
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
