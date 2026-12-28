import Foundation

extension MusicHub {
    /// Every store that keeps something per local song follows a renamed file to its new identity.
    func applyFileMoves(_ follow: [String: MusicTrack]) async {
        guard !follow.isEmpty else { return }
        let uids = follow.mapValues(\.uid)
        library.followLocalFiles(follow)
        MusicTrackMarkStore.shared.follow(uids)
        matchOverrides.follow(uids)
        player.followLocalFiles(follow)
        await lyrics.follow(uids)
        settleFollowedStores()
    }

    /// The stores save a moment after a change; a record of the rename must not be dropped before they have.
    private func settleFollowedStores() {
        library.flush()
        matchOverrides.flush()
        player.saveAndWait()
    }

    /// Rescans the folders and lets every store follow each journalled rename whose file is now listed at its new path.
    /// An entry leaves the journal only once its songs followed, or once it is clear nothing will (the file never moved, or is gone); the rest wait for the next launch.
    func followRenamedFiles() async {
        guard !pendingMoves.moves.isEmpty else { return }
        await LocalLibraryStore.shared.scan(thorough: true)
        let index = await LocalLibraryStore.shared.currentIndex()
        let byPath = Dictionary(index.entries.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        let provider = LocalFilesProvider(), fm = FileManager.default, now = Date()
        var follow: [String: MusicTrack] = [:], finished: [String] = []
        for (old, p) in pendingMoves.moves {
            switch MusicPendingMoves.outcome(p, now: now, indexed: byPath[p.to] != nil, exists: { fm.fileExists(atPath: $0) }) {
            case .follow: if let e = byPath[p.to] { follow[old] = provider.track(e) }; finished.append(old)
            case .drop: finished.append(old)
            case .keep: break
            }
        }
        await applyFileMoves(follow)
        pendingMoves.remove(finished)
    }

    /// Once: covers of the person's own servers that an earlier build saved with the server login in the address are rewritten without it (library, queue).
    func scrubSavedSubsonicLogins() {
        let flag = "music.subsonic.coverLoginScrub.v1"
        guard !defaults.bool(forKey: flag) else { return }
        let servers = SubsonicServers.load(defaults)
        library.scrubSubsonicLogins(servers: servers)
        player.scrubSubsonicLogins(servers: servers)
        library.rewriteStores()
        URLCache.shared.removeAllCachedResponses()   // an earlier build could have kept a signed cover address in the shared cache
        library.flush(); player.saveAndWait()
        defaults.set(true, forKey: flag)
    }

    /// At launch: renames whose followers did not finish last time are finished now.
    func resumePendingMoves() {
        guard !pendingMoves.moves.isEmpty else { return }
        Task { @MainActor [weak self] in await self?.followRenamedFiles() }
    }
}
