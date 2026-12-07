import Foundation

/// Where Music keeps its files: inside the app's own support folder, so the test redirect and the app's backup rules apply to it too.
enum MusicStorage {
    /// `<app support>/Music`. Under test the app's storage points at a throwaway folder, and so does this.
    static var root: URL { StorageService.applicationSupport.appendingPathComponent("Music", isDirectory: true) }

    /// Rebuildable files (translations and the like) that the system may clear.
    static var caches: URL { StorageService.caches.appendingPathComponent("Music", isDirectory: true) }

    /// Keeps a folder out of Time Machine and iCloud backups, the way the app's own downloads folder is: it can be big and can always be fetched again.
    @discardableResult
    static func excludeFromBackup(_ folder: URL) -> Bool {
        var url = folder
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        return (try? url.setResourceValues(values)) != nil
    }

    /// Creates the folder if needed and marks it excluded from backups.
    @discardableResult
    static func ensureUnbacked(_ folder: URL) -> URL {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        excludeFromBackup(folder)
        return folder
    }

    static func subfolder(_ name: String) -> URL { root.appendingPathComponent(name, isDirectory: true) }
}
