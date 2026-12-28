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
        /// True for a song Smart Shuffle mixed in among the person's own.
        var suggested: [Bool]
        /// Seconds of crossfade into `upNext`; 0 when off or when the two songs run on from one another on a record.
        var crossfade: Int
    }
    private static var suggestGate = MusicSuggestGate()

    private func queueAnswer(moved: Bool = true) -> QueueAnswer {
        QueueAnswer(tracks: queue.entries.map(\.track), index: queue.index, current: queue.current?.track, shuffle: queue.shuffle,
                    repeatMode: queue.repeatMode.rawValue, moved: moved, auto: queue.entries.map(\.auto), shuffleMode: MusicShuffleModeStore.load().rawValue, upNext: queue.peekNext()?.track, suggested: queue.entries.map(\.suggested), crossfade: crossfadeIntoNext())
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
            Self.suggestGate.reset()
            if MusicShuffleModeStore.load() != .smartSuggest { _ = queue.removeSuggestedRows() }
            if queue.shuffle { queue.reshuffleUpcoming(shuffler: shuffler(shuffleSignals())) }
            else { queue.setShuffle(true, shuffler: shuffler(shuffleSignals())) }
        case "queue.suggest": await addSuggestions()
        case "queue.reshuffle":
            if queue.shuffle { queue.reshuffleUpcoming(shuffler: shuffler(shuffleSignals())) }
        case "queue.repeat": queue.repeatMode = MusicRepeat(rawValue: a.mode ?? "") ?? .off
        case "queue.clear": queue.clear(keepCurrent: true)
        default: break
        }
        return queueAnswer()
    }

    private func crossfadeIntoNext() -> Int {
        guard queue.repeatMode != .one, let now = queue.current?.track, let next = queue.peekNext()?.track,
              !MusicCrossfade.isContinuous(from: now, to: next) else { return 0 }
        return Int(MusicCrossfade.length(setting: library.settings.crossfadeSeconds))
    }

    /// Smart Shuffle with suggestions: keeps a recommended song after every few of the person's own, as the iPhone's player does.
    private func addSuggestions() async {
        guard queue.shuffle, MusicShuffleModeStore.load() == .smartSuggest else { return }
        let own = queue.upcomingOwnCount, suggested = queue.upcomingSuggestedCount
        let need = MusicSmartSuggest.needed(ownUpcoming: own, suggestedUpcoming: suggested, ownAfterLastSuggestion: queue.ownAfterLastSuggestion)
        let key = MusicSuggestGate.Key(epoch: queue.epoch, own: own, suggested: suggested)
        guard need > 0, Self.suggestGate.shouldFetch(key, now: Date()) else { return }
        Self.suggestGate.placedNothing(key)   // asked once for this queue; a second request while this one runs does nothing
        let epoch = queue.epoch
        guard let found = await autoplayPicks(want: need + 2, forSuggestions: true) else { return }
        guard queue.epoch == epoch, queue.shuffle, MusicShuffleModeStore.load() == .smartSuggest else { return }
        if found.picks.isEmpty { Self.suggestGate.reset(); Self.suggestGate.answeredNothing(now: Date()); return }
        if queue.insertSuggestions(found.picks, seed: found.seed) > 0 { Self.suggestGate.reset() }
    }

    /// Songs to follow what is queued, chosen by the iPhone's autoplay engine from its own sources, rules and languages.
    private func autoplayPicks(want: Int, forSuggestions: Bool = false) async -> (picks: [MusicAutoplayPick], seed: UInt64)? {
        guard let provider = registry.activeMetadata,
              var made = MusicAutoplayBuilder.make(entries: queue.entries, currentIndex: queue.index, recent: library.recent, history: library.history.map(\.track),
                                                   blocked: library.blacklist, offline: false, want: want, allow: nil, playableOffline: nil) else { return nil }
        // Suggestions follow the whole context, not only its last song.
        if forSuggestions { made.request.recentSeeds = [] }
        let prefs = taste()
        made.context.preferredLanguages = prefs.languageSet
        if !prefs.dislikedGenres.isEmpty {
            let before = made.context.allow
            made.context.allow = { t in (before?(t) ?? true) && !prefs.dislikesGenre(t) }
        }
        var sources: [any MusicAutoplayCandidateSource] = []
        if registry.isEnabled(SoundCloudProvider.providerID), let soundCloud = registry.provider(id: SoundCloudProvider.providerID) as? SoundCloudProvider {
            sources.append(soundCloud.autoplaySource())
        }
        sources.append(MusicAutoplayProviderSource.make(provider: provider))
        let pool = Array((library.liked + library.recent).prefix(400))
        sources.append(MusicLocalAffinitySource(library: { pool }))
        let picks = await MusicAutoplayEngine(sources: sources).fetch(made.request, context: made.context)
        return (picks, made.request.randomSeed)
    }

    /// The order the saved mode shuffles in; suggestions ride on the Smart order.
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
        advanceSerial += 1
        let serial = advanceSerial
        if library.settings.endlessPlayback, queue.firstAutoplayIndex == nil, let cur = queue.index, queue.entries.count - cur <= 2, queue.repeatMode == .off, queue.current != nil, !fetchingAutoplay {
            fetchingAutoplay = true
            let epoch = queue.epoch
            let startedAt = queue.index
            let picks = await autoplayPicks(want: MusicAutoplayEngine.fillTo)?.picks ?? []
            fetchingAutoplay = false
            // The queue was replaced while the songs were fetched (a new album started): they belong to the old one, and moving on would skip a song of the new one.
            guard queue.epoch == epoch else { return queueAnswer(moved: false) }
            let known = Set(queue.entries.map(\.track.uid))
            queue.append(picks.map(\.track).filter { !known.contains($0.uid) }, auto: true)
            // Another Next, or a jump, moved the pointer while the songs were fetched. The host already plays that answer and drops this one
            // as stale, so moving again here would leave the engine a row ahead of what plays.
            guard queue.index == startedAt, advanceSerial == serial else { return queueAnswer(moved: false) }
        }
        return queueAnswer(moved: queue.advance(auto: auto) != nil)
    }
}
