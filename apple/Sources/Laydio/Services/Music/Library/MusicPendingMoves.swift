import Foundation

/// Local files the app renamed whose old identity (a digest of the old path) the library's stores have not all followed yet, kept on disk until they have.
/// Without it a quit or a crash during the rescan that follows a rename would lose every like, mark and chosen match of those songs.
@MainActor
final class MusicPendingMoves {
    /// One rename the app planned. `root` is the music folder the file lives in: while that folder cannot be reached nothing can be said about the file.
    struct Pending: Codable, Equatable, Sendable {
        var from: String
        var to: String
        var root: String
        var at: Date
        /// Set once the file was really moved. Without it "the old name exists" cannot tell a move that never happened from a move whose old name another file then took (a chain of renames).
        var moved: Bool? = nil
    }

    enum Outcome: Equatable { case follow, keep, drop }

    /// What to do with one journalled rename. The journal is written before the files move, so an entry can describe a move that never happened.
    nonisolated static func outcome(_ p: Pending, now: Date, indexed: Bool, exists: (String) -> Bool) -> Outcome {
        if now.timeIntervalSince(p.at) > maxAge { return .drop }
        if !exists(p.root) { return .keep }          // the drive is not there: ask again when it is
        let caseOnly = p.from.lowercased() == p.to.lowercased()      // on a case-insensitive disk the old spelling still "exists"
        if !caseOnly, p.moved != true, exists(p.from) { return .drop }           // the file never moved: nothing to follow, and the new name belongs to another song
        if !exists(p.to) { return .drop }            // the file is gone
        return indexed ? .follow : .keep             // moved, but the rescan has not listed it yet
    }

    nonisolated static let maxAge: TimeInterval = 30 * 24 * 3600

    /// The renames in an order where none lands on a name another still has to leave: a rename that frees a name goes before the one that takes it.
    nonisolated static func dependencyOrder(_ moves: [String: String]) -> [(old: String, new: String)] {
        var left = moves.filter { $0.key != $0.value }, ordered: [(old: String, new: String)] = []
        while !left.isEmpty {
            let ready = left.filter { left[$0.value] == nil }
            // A cycle (two files swapping names) has no safe first step: the rest goes in as it is.
            let batch = ready.isEmpty ? left : ready
            for (old, new) in batch.sorted(by: { $0.key < $1.key }) { ordered.append((old, new)); left[old] = nil }
        }
        return ordered
    }

    private let store: MusicJSONStore<[String: Pending]>
    /// Old song uid to the rename.
    private(set) var moves: [String: Pending]

    init(directory: URL) {
        let store = MusicJSONStore<[String: Pending]>(url: directory.appendingPathComponent("pending-file-moves.json"), debounce: .milliseconds(50))
        self.store = store
        moves = store.load() ?? [:]
    }

    func add(old: String, from: String, to: String, root: String, at: Date = Date()) {
        moves[old] = Pending(from: from, to: to, root: root, at: at)
        store.save(moves)
    }

    /// The file really moved: from now on the old name existing again says nothing about this entry.
    func markMoved(_ old: String) {
        guard var p = moves[old] else { return }
        p.moved = true; moves[old] = p
        store.save(moves); store.flush()
    }

    func remove(_ olds: [String]) {
        guard !olds.isEmpty else { return }
        for o in olds { moves[o] = nil }
        if moves.isEmpty { store.delete() } else { store.save(moves); store.flush() }
    }

    /// Forgets every journalled rename (part of wiping the person's data: it holds file paths).
    func removeAll() { moves = [:]; store.delete() }

    func flush() { store.flush() }
}
