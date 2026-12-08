import Foundation

/// Portable stand-in for the Apple app's `MusicDebugLog` (which mirrors to os.Logger and installs a macOS click probe).
/// Same call: `MusicDebugLog.log("home", "built \(n) shelves")`. Lines go to a local file and, if set, to `sink`.
enum MusicDebugLog {
    private static let queue = DispatchQueue(label: "com.laydio.music.musicdebuglog", qos: .utility)
    private static let maxBytes = 1_500_000
    nonisolated(unsafe) static var sink: (@Sendable (String, String) -> Void)?

    static var url: URL {
        let dir = StorageService.logs
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("music-debug.log")
    }

    static func log(_ area: String, _ message: @autoclosure () -> String) {
        let now = Date()
        let text = message()
        queue.async {
            sink?(area, text)
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "MM-dd HH:mm:ss.SSS"
            append(f.string(from: now) + "  [" + area + "] " + text + "\n")
        }
    }

    private static func append(_ line: String) {
        let u = url, fm = FileManager.default
        if let size = (try? fm.attributesOfItem(atPath: u.path))?[.size] as? Int, size > maxBytes {
            let old = u.deletingPathExtension().appendingPathExtension("1.log")
            try? fm.removeItem(at: old)
            try? fm.moveItem(at: u, to: old)
        }
        if !fm.fileExists(atPath: u.path) { fm.createFile(atPath: u.path, contents: nil) }
        guard let h = try? FileHandle(forWritingTo: u) else { return }
        defer { try? h.close() }
        _ = try? h.seekToEnd()
        try? h.write(contentsOf: Data(line.utf8))
    }
}
