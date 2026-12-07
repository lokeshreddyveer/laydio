import Foundation

// The rules that make two devices agree on one library, with no server of ours. Each synced thing (a liked song, a playlist, a follow, a play) is an
// entry with a key, the time it last changed, and whether it is still there. When two devices disagree about a key, the later change wins; a removal
// is kept as an entry too, so an unliked song stays unliked instead of coming back from the other device. Same rules on every platform.

/// What one device knows about one key.
struct MusicSyncEntry: Codable, Equatable, Sendable {
    /// When this device last changed the key (added it, edited it, removed it).
    var at: Date
    /// False for a removal: the entry is kept so the removal travels to the other devices.
    var present: Bool
    /// The item itself (JSON), present only while `present`.
    var payload: Data?
}

/// One device's whole picture of one kind of thing ("liked", "playlists", ...).
typealias MusicSyncMap = [String: MusicSyncEntry]

/// The file one device writes to the shared folder for one kind.
struct MusicSyncFile: Codable, Sendable {
    var schemaVersion = 1
    var device: String
    var kind: String
    var written: Date
    var entries: MusicSyncMap
}

enum MusicSyncMerge {
    /// Removals older than this are forgotten (every device has long since seen them).
    static let tombstoneLife: TimeInterval = 120 * 86_400

    /// For each key the entry with the latest change; on a tie a present entry beats a removal (losing a song is worse than keeping one).
    static func resolve(_ maps: [MusicSyncMap]) -> MusicSyncMap {
        var out = MusicSyncMap()
        for m in maps {
            for (k, e) in m {
                guard let have = out[k] else { out[k] = e; continue }
                if e.at > have.at || (e.at == have.at && e.present && !have.present) { out[k] = e }
            }
        }
        return out
    }

    /// What changed on this device since the last time the two agreed: new or edited items become entries stamped `now`; items that are gone become removals.
    /// `retains` says whether a key that is missing locally was really removed (false for keys that merely aged out of what this kind keeps).
    static func localChanges(current: [String: Data], baseline: MusicSyncMap, now: Date, addedAt: (String) -> Date? = { _ in nil },
                             retains: (String) -> Bool = { _ in true }) -> MusicSyncMap {
        var changes = MusicSyncMap()
        for (k, data) in current {
            if let b = baseline[k], b.present, b.payload == data { continue }
            // First sight of an item this device already had: it counts from when it was added, not from now, so an older removal elsewhere still wins.
            let first = baseline[k] == nil
            changes[k] = MusicSyncEntry(at: first ? (addedAt(k) ?? Date(timeIntervalSince1970: 1)) : now, present: true, payload: data)
        }
        for (k, b) in baseline where b.present && current[k] == nil && retains(k) {
            changes[k] = MusicSyncEntry(at: now, present: false, payload: nil)
        }
        return changes
    }

    /// Drops removals nobody can still be waiting for.
    static func pruned(_ m: MusicSyncMap, now: Date) -> MusicSyncMap {
        m.filter { $0.value.present || now.timeIntervalSince($0.value.at) < tombstoneLife }
    }

    /// What to do to the local items so they match `merged`: items to add or replace, and keys to remove.
    static func plan(merged: MusicSyncMap, current: [String: Data], retains: (String) -> Bool = { _ in true }) -> (upserts: [String: Data], removals: Set<String>) {
        var up = [String: Data](), rm = Set<String>()
        for (k, e) in merged {
            if e.present {
                guard retains(k), let p = e.payload else { continue }
                if current[k] != p { up[k] = p }
            } else if current[k] != nil { rm.insert(k) }
        }
        return (up, rm)
    }
}
