import Foundation
import AppIntents

// Apple Shortcuts: a few actions that run Music commands. They go through the same door as everything else (permission "Apple Shortcuts"), so the person controls what a
// shortcut may do. Shortcuts can then be started from Siri, the menu bar, a hotkey or an automation of the person's own.

@available(macOS 13.0, iOS 16.0, *)
struct MusicPlaybackIntent: AppIntent {
    static let title: LocalizedStringResource = "Control Laydio"
    static let description = IntentDescription("Play, pause, skip or change the volume in Laydio.")
    static let openAppWhenRun = false

    enum Action: String, AppEnum {
        case playPause, play, pause, next, previous, like, volumeUp, volumeDown, shuffleOn, shuffleOff
        static let typeDisplayRepresentation: TypeDisplayRepresentation = "Music action"
        static let caseDisplayRepresentations: [Action: DisplayRepresentation] = [
            .playPause: "Play or pause", .play: "Play", .pause: "Pause", .next: "Next song", .previous: "Previous song", .like: "Like this song",
            .volumeUp: "Volume up", .volumeDown: "Volume down", .shuffleOn: "Shuffle on", .shuffleOff: "Shuffle off",
        ]
    }

    @Parameter(title: "Action") var action: Action

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let r = MusicAutomation.perform(MusicCommandCall(name: action.rawValue), from: .shortcuts)
        return .result(dialog: IntentDialog(stringLiteral: r.ok ? "Done." : r.message))
    }
}

@available(macOS 13.0, iOS 16.0, *)
struct MusicPlayPlaylistIntent: AppIntent {
    static let title: LocalizedStringResource = "Play a Laydio playlist"
    static let openAppWhenRun = false
    @Parameter(title: "Playlist name") var name: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let r = MusicAutomation.perform(MusicCommandCall(name: "playPlaylist", argument: name), from: .shortcuts)
        return .result(dialog: IntentDialog(stringLiteral: r.ok ? "Playing \(r.message)." : r.message))
    }
}

@available(macOS 13.0, iOS 16.0, *)
struct MusicNowPlayingIntent: AppIntent {
    static let title: LocalizedStringResource = "What is playing in Laydio"
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let r = MusicAutomation.perform(MusicCommandCall(name: "nowPlaying"), from: .shortcuts)
        return .result(value: r.message)
    }
}

@available(macOS 13.0, iOS 16.0, *)
struct MusicPlaySongIntent: AppIntent {
    static let title: LocalizedStringResource = "Play a song in Laydio"
    static let description = IntentDescription("Play a song by name. Songs you already like or played come first.")
    static let openAppWhenRun = false
    @Parameter(title: "Song", requestValueDialog: "Which song?") var song: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let r = MusicAutomation.perform(MusicCommandCall(name: "playSong", argument: song), from: .shortcuts)
        return .result(dialog: IntentDialog(stringLiteral: r.ok ? "Playing \(song)." : r.message))
    }
}

@available(macOS 13.0, iOS 16.0, *)
struct MusicPlayArtistIntent: AppIntent {
    static let title: LocalizedStringResource = "Play an artist in Laydio"
    static let openAppWhenRun = false
    @Parameter(title: "Artist", requestValueDialog: "Which artist?") var artist: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let r = MusicAutomation.perform(MusicCommandCall(name: "playArtist", argument: artist), from: .shortcuts)
        return .result(dialog: IntentDialog(stringLiteral: r.ok ? "Playing \(artist)." : r.message))
    }
}

@available(macOS 13.0, iOS 16.0, *)
struct MusicStartRadioIntent: AppIntent {
    static let title: LocalizedStringResource = "Start a radio from this song"
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let r = MusicAutomation.perform(MusicCommandCall(name: "startRadio"), from: .shortcuts)
        return .result(dialog: IntentDialog(stringLiteral: r.ok ? "Starting a radio." : r.message))
    }
}

@available(macOS 13.0, iOS 16.0, *)
struct MusicPlayLikedIntent: AppIntent {
    static let title: LocalizedStringResource = "Shuffle my liked songs"
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let r = MusicAutomation.perform(MusicCommandCall(name: "playLikedShuffled"), from: .shortcuts)
        return .result(dialog: IntentDialog(stringLiteral: r.ok ? "Shuffling your liked songs." : r.message))
    }
}

@available(macOS 13.0, iOS 16.0, *)
struct MusicLikeSongIntent: AppIntent {
    static let title: LocalizedStringResource = "Like this song in Laydio"
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let r = MusicAutomation.perform(MusicCommandCall(name: "like"), from: .shortcuts)
        return .result(dialog: IntentDialog(stringLiteral: r.ok ? "Liked." : r.message))
    }
}

/// Opens Laydio and listens for the song playing around the person.
@available(macOS 13.0, iOS 16.0, *)
struct MusicIdentifySongIntent: AppIntent {
    static let title: LocalizedStringResource = "Identify a song with Laydio"
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        MusicAutomation.perform(MusicCommandCall(name: "identifySong"), from: .shortcuts)
        return .result()
    }
}

@available(macOS 13.0, iOS 16.0, *)
struct LaydioShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: MusicNowPlayingIntent(), phrases: ["What is playing in \(.applicationName)"], shortTitle: "What is playing", systemImageName: "music.note")
        AppShortcut(intent: MusicPlaySongIntent(), phrases: ["Play a song in \(.applicationName)", "Play music in \(.applicationName)"], shortTitle: "Play a song", systemImageName: "play.circle")
        AppShortcut(intent: MusicPlayArtistIntent(), phrases: ["Play an artist in \(.applicationName)"], shortTitle: "Play an artist", systemImageName: "person.wave.2")
        AppShortcut(intent: MusicPlayLikedIntent(), phrases: ["Shuffle my liked songs in \(.applicationName)", "Play my favourites in \(.applicationName)"], shortTitle: "Shuffle liked", systemImageName: "shuffle")
        AppShortcut(intent: MusicStartRadioIntent(), phrases: ["Start a radio in \(.applicationName)"], shortTitle: "Start radio", systemImageName: "dot.radiowaves.left.and.right")
        AppShortcut(intent: MusicLikeSongIntent(), phrases: ["Like this song in \(.applicationName)"], shortTitle: "Like this song", systemImageName: "heart")
        AppShortcut(intent: MusicIdentifySongIntent(), phrases: ["Identify a song with \(.applicationName)", "What song is this in \(.applicationName)"], shortTitle: "Identify a song", systemImageName: "waveform.badge.magnifyingglass")
    }
}
