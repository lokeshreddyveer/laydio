#if os(iOS)
import Foundation
import AppIntents

// The buttons on widgets, the Live Activity and the Dynamic Island. They conform to AudioPlaybackIntent, so the system runs them inside the app (which owns the audio),
// not in the widget. The widget extension compiles these only to name them; the work is compiled in the app (LAYDIO_WIDGET is set for the extension).

#if LAYDIO_WIDGET
private func laydioRun(_ name: String, _ argument: String? = nil) async {}
#else
@MainActor private func laydioRunNow(_ name: String, _ argument: String?) { MusicAutomation.perform(MusicCommandCall(name: name, argument: argument), from: .palette) }
private func laydioRun(_ name: String, _ argument: String? = nil) async { await MainActor.run { laydioRunNow(name, argument) } }
#endif

struct LaydioPlayPauseIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play or pause"
    func perform() async throws -> some IntentResult { await laydioRun("playPause"); return .result() }
}

struct LaydioNextIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Next song"
    func perform() async throws -> some IntentResult { await laydioRun("next"); return .result() }
}

struct LaydioPreviousIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Previous song"
    func perform() async throws -> some IntentResult { await laydioRun("previous"); return .result() }
}

struct LaydioLikeIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Like this song"
    func perform() async throws -> some IntentResult { await laydioRun("like"); return .result() }
}

/// A Quick Play button: liked songs, shuffled liked songs, a playlist or a radio.
struct LaydioQuickPlayIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play from Laydio"
    @Parameter(title: "Kind") var kind: String
    @Parameter(title: "Name or id") var ident: String

    init() { kind = ""; ident = "" }
    init(kind: String, ident: String) { self.kind = kind; self.ident = ident }

    func perform() async throws -> some IntentResult {
        switch kind {
        case "liked": await laydioRun("playLiked")
        case "shuffleLiked": await laydioRun("playLikedShuffled")
        case "radio": await laydioRun("startRadio")
        default: await laydioRun("playPlaylist", ident)
        }
        return .result()
    }
}
#endif
