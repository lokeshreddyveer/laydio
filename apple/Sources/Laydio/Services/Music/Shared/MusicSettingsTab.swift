import Foundation

/// The tabs of the Music settings, in the order of the rail.
enum MusicSettingsTab: String, CaseIterable, Identifiable, Sendable {
    case general, playback, lyrics, plugins, data, devices, privacy
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"; case .playback: "Playback"; case .lyrics: "Lyrics"; case .plugins: "Sources & Plugins"
        case .data: "Library & Storage"; case .devices: "Devices & Rooms"; case .privacy: "Privacy & About"
        }
    }
    /// One line under the pane's title: what lives here.
    var blurb: String {
        switch self {
        case .general: "How Music looks, and the choices that make it easier to use."
        case .playback: "Sound, queue, crossfade, equalizer, output and what the player shows."
        case .lyrics: "Where lyrics come from and how they are shown."
        case .plugins: "Where music comes from: sources, plugins, accounts and scrobbling."
        case .data: "Local folders, the audio cache, tools and backups."
        case .devices: "Control Music from another device, or listen together."
        case .privacy: "What Music learns, what it keeps, and how to clear it."
        }
    }
    var symbol: String {
        switch self {
        case .general: "gearshape"; case .playback: "play.circle"; case .lyrics: "quote.bubble"; case .plugins: "puzzlepiece.extension"
        case .data: "internaldrive"; case .devices: "airplayaudio"; case .privacy: "hand.raised"
        }
    }
}
