import Foundation

/// Reads what a file still holds when part of it cannot be read (a field or a value a newer or older build wrote differently), instead of treating the whole
/// file as empty. The caller learns how much was dropped and keeps the original file aside.
enum LocalLossyDecoding {
    private struct Element<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }

    /// The readable elements of a JSON array, and how many could not be read. Nil when the data is not an array at all.
    static func list<T: Decodable>(_ type: T.Type, from data: Data) -> (items: [T], dropped: Int)? {
        guard let all = try? JSONDecoder().decode([Element<T>].self, from: data) else { return nil }
        let items = all.compactMap(\.value)
        return (items, all.count - items.count)
    }

    /// Copies a file that could not be read completely next to itself before the next save replaces it. The three newest copies are kept
    /// (`.unreadable`, `.unreadable.1`, `.unreadable.2`), so a second problem later does not lose the first copy's company. Returns whether the copy was made.
    @discardableResult
    static func keepAside(_ url: URL) -> Bool {
        let fm = FileManager.default
        let base = url.appendingPathExtension("unreadable")
        let one = URL(fileURLWithPath: base.path + ".1"), two = URL(fileURLWithPath: base.path + ".2")
        try? fm.removeItem(at: two)
        if fm.fileExists(atPath: one.path) { try? fm.moveItem(at: one, to: two) }
        if fm.fileExists(atPath: base.path) { try? fm.moveItem(at: base, to: one) }
        do { try fm.copyItem(at: url, to: base); return true } catch { return false }
    }
}

extension LocalLibraryIndex {
    private struct Shell: Decodable {
        var version: Int?
        var entries: [LossyBox<LocalEntry>]?
        var scanVersion: Int?
        var folderStamps: LossyBox<[String: [String: Date]]>?
        var skippedShort: LossyBox<[String: [String: Date]]>?
    }

    private struct LossyBox<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }

    /// The index as far as it can be read. Rows that cannot be read are left out and the scan version is cleared, so the next scan reads every file again and the
    /// left-out songs come back. Nil when the data is not an index at all.
    static func recovering(from data: Data) -> LocalLibraryIndex? {
        guard let shell = try? JSONDecoder().decode(Shell.self, from: data), let rows = shell.entries else { return nil }
        var index = LocalLibraryIndex()
        index.version = shell.version ?? 1
        index.entries = rows.compactMap(\.value)
        index.scanVersion = rows.count == index.entries.count ? shell.scanVersion : nil
        index.folderStamps = rows.count == index.entries.count ? shell.folderStamps?.value : nil
        index.skippedShort = shell.skippedShort?.value
        return index
    }
}
