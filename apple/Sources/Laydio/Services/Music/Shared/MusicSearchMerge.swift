import Foundation

enum MusicSearchMerge {
    /// Alternates between the sources' lists (so one busy source does not bury the others) and drops repeats of the same key.
    static func interleave<T>(_ lists: [[T]], key: (T) -> String) -> [T] {
        var out: [T] = []; var seen = Set<String>()
        let longest = lists.map(\.count).max() ?? 0
        for i in 0..<longest { for l in lists where i < l.count { if seen.insert(key(l[i])).inserted { out.append(l[i]) } } }
        return out
    }
    /// Appends a later page to what is shown, skipping what is already there.
    static func append<T>(_ old: [T], _ more: [T], key: (T) -> String) -> [T] {
        var seen = Set(old.map(key)); var out = old
        for m in more where seen.insert(key(m)).inserted { out.append(m) }
        return out
    }
}
