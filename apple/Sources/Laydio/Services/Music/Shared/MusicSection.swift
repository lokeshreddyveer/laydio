import Foundation

/// The top-level places in Music. Listen Now (`home`), Explore, Podcasts, Search, Library and Radio are the main six; Downloads, Devices, Listen Together and
/// Settings sit in the sidebar's quiet "More" group (see `MusicSection.group`).
enum MusicSection: String, CaseIterable, Identifiable, Sendable {
    case home, explore, podcasts, search, library, radio, downloads, devices, room, settings
    var id: String { rawValue }
    var title: String {
        switch self {
        case .home: Localized.string("Listen Now")
        case .explore: Localized.string("Explore")
        case .podcasts: Localized.string("Podcasts")
        case .search: Localized.string("Search")
        case .library: Localized.string("Your Library")
        case .radio: Localized.string("Radio")
        case .downloads: Localized.string("Downloads")
        case .devices: Localized.string("Devices")
        case .room: Localized.string("Listen Together")
        case .settings: Localized.string("Settings")
        }
    }
    var symbol: String {
        switch self {
        case .home: "play.circle"; case .explore: "safari"; case .podcasts: "mic"; case .search: "magnifyingglass"; case .library: "heart.text.square"
        case .radio: "dot.radiowaves.left.and.right"
        case .downloads: "arrow.down.circle"; case .devices: "hifispeaker.2"; case .room: "person.2.wave.2"; case .settings: "gearshape"
        }
    }
}
