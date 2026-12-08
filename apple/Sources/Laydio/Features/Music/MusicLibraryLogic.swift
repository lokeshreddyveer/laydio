import Foundation

// The Library page's rules as plain values: which tabs exist, how they collapse, which sorts and view modes each tab offers, what is remembered, and
// the engine that filters and orders a long list. Nothing here draws anything, so the rules are tested without a screen.

// MARK: - tabs

/// The tabs that exist for what this library holds. Songs, Albums, Artists, Playlists and History are always there; Podcasts only while a saved
/// episode exists; Local files only while that source is on.
enum MusicLibraryTabs {
    static func visible(hasPodcasts: Bool, localFilesOn: Bool) -> [MusicLibraryTab] {
        MusicLibraryTab.allCases.filter { t in
            switch t { case .podcasts: hasPodcasts; case .local: localFilesOn; default: true }
        }
    }

    /// A remembered tab that is gone (the last podcast was removed, Local files turned off) falls back to Songs.
    static func resolve(saved: MusicLibraryTab?, visible: [MusicLibraryTab]) -> MusicLibraryTab {
        if let saved, visible.contains(saved) { return saved }
        return .songs
    }
}

/// How the tab bar is drawn: a row of segments, or one menu button that names the current tab.
enum MusicLibraryTabStyle: Equatable, Sendable {
    case segmented, menu

    /// Below this content width the segments would not fit beside each other.
    static let collapseWidth: CGFloat = 760

    static func resolve(layoutClass: MusicLayoutClass, contentWidth: CGFloat) -> MusicLibraryTabStyle {
        if layoutClass == .compact { return .menu }
        guard contentWidth.isFinite, contentWidth > 0 else { return .segmented }
        return contentWidth < collapseWidth ? .menu : .segmented
    }
}

// MARK: - sorting, view modes

enum MusicLibraryModeRules {
    /// A grid of cards is the default only while it stays a browsable size; past this a list is the default. A choice the person made always wins.
    static let gridDefaultLimit = 600

    static func defaultMode(for tab: MusicLibraryTab, count: Int) -> MusicLibraryViewMode {
        switch tab {
        case .songs, .podcasts, .local, .history, .overview: .list
        case .albums, .artists, .playlists: count > gridDefaultLimit ? .list : .grid
        }
    }

    /// The remembered mode when this tab still offers it, else the default for the size.
    static func effective(saved: MusicLibraryViewMode?, tab: MusicLibraryTab, count: Int) -> MusicLibraryViewMode {
        if let saved, tab.modes.contains(saved) { return saved }
        return defaultMode(for: tab, count: count)
    }
}

// MARK: - remembered state

struct MusicLibraryViewState: Codable, Equatable, Sendable {
    var tab: MusicLibraryTab?
    var modes: [String: MusicLibraryViewMode] = [:]
    var sorts: [String: MusicLibrarySort] = [:]
    var reversed: [String: Bool] = [:]
    var filters: [String: MusicLibraryFilterState] = [:]
}

/// The one UserDefaults value (`music.library.view`, JSON) that holds the tab, view mode, sort and filters of every Library tab.
struct MusicLibraryPrefs: @unchecked Sendable {
    static let key = "music.library.view"
    let defaults: UserDefaults
    init(defaults: UserDefaults = .app) { self.defaults = defaults }

    var state: MusicLibraryViewState {
        get {
            guard let s = defaults.string(forKey: Self.key), let d = s.data(using: .utf8),
                  let v = try? JSONDecoder().decode(MusicLibraryViewState.self, from: d) else { return MusicLibraryViewState() }
            return v
        }
        nonmutating set {
            guard let d = try? JSONEncoder().encode(newValue), let s = String(data: d, encoding: .utf8) else { return }
            defaults.set(s, forKey: Self.key)
        }
    }

    var tab: MusicLibraryTab? {
        get { state.tab }
        nonmutating set { var s = state; s.tab = newValue; state = s }
    }
    func mode(_ tab: MusicLibraryTab) -> MusicLibraryViewMode? { state.modes[tab.rawValue] }
    func setMode(_ m: MusicLibraryViewMode, for tab: MusicLibraryTab) { var s = state; s.modes[tab.rawValue] = m; state = s }

    func sort(_ tab: MusicLibraryTab) -> MusicLibrarySort {
        if let v = state.sorts[tab.rawValue], tab.sorts.contains(v) { return v }
        return tab.defaultSort
    }
    func reversed(_ tab: MusicLibraryTab) -> Bool { state.reversed[tab.rawValue] ?? false }
    func setSort(_ sort: MusicLibrarySort, reversed: Bool, for tab: MusicLibraryTab) {
        var s = state
        s.sorts[tab.rawValue] = sort
        s.reversed[tab.rawValue] = reversed
        state = s
    }

    func filter(_ tab: MusicLibraryTab) -> MusicLibraryFilterState { state.filters[tab.rawValue] ?? MusicLibraryFilterState() }
    func setFilter(_ f: MusicLibraryFilterState, for tab: MusicLibraryTab) {
        var s = state
        s.filters[tab.rawValue] = f.isActive ? f : nil
        state = s
    }
}

// MARK: - empty state

/// What an empty Library offers. Every action opens something that already exists.
enum MusicLibraryEmptyAction: String, CaseIterable, Identifiable, Sendable {
    case likeSong, newPlaylist, importMusic, explore, connectAccounts, localFiles, downloads
    var id: String { rawValue }

    var title: String {
        switch self {
        case .likeSong: Localized.string("Like a song")
        case .newPlaylist: Localized.string("New playlist")
        case .importMusic: Localized.string("Import music")
        case .explore: Localized.string("Browse Explore")
        case .connectAccounts: Localized.string("Connect a library")
        case .localFiles: Localized.string("Add local files")
        case .downloads: Localized.string("Open Downloads")
        }
    }

    var detail: String {
        switch self {
        case .likeSong: Localized.string("Find something in Search or Explore and tap its heart.")
        case .newPlaylist: Localized.string("Make a playlist and add songs as you go.")
        case .importMusic: Localized.string("Bring playlists and likes from another service.")
        case .explore: Localized.string("Look through genres, moods and charts.")
        case .connectAccounts: Localized.string("Show your YouTube Music or Spotify library here.")
        case .localFiles: Localized.string("Play music stored in folders on this Mac.")
        case .downloads: Localized.string("Songs you saved for offline listening.")
        }
    }

    var symbol: String {
        switch self {
        case .likeSong: "heart"; case .newPlaylist: "plus.square.on.square"; case .importMusic: "arrow.down.doc"; case .explore: "safari"
        case .connectAccounts: "person.crop.circle.badge.checkmark"; case .localFiles: "internaldrive"; case .downloads: "arrow.down.circle"
        }
    }

    /// Where the action leads. A pure mapping so the wiring is tested; the page performs it.
    enum Destination: Equatable, Sendable {
        case section(MusicSection)
        case settings(MusicSettingsTab)
        case newPlaylistPrompt
        case importSheet
    }

    var destination: Destination {
        switch self {
        case .likeSong: .section(.search)
        case .newPlaylist: .newPlaylistPrompt
        case .importMusic: .importSheet
        case .explore: .section(.explore)
        case .connectAccounts: .settings(.plugins)
        case .localFiles: .settings(.data)
        case .downloads: .section(.downloads)
        }
    }

    /// The actions an empty tab shows, in order.
    static func actions(for tab: MusicLibraryTab) -> [MusicLibraryEmptyAction] {
        switch tab {
        case .overview: [.likeSong, .newPlaylist, .importMusic, .explore, .connectAccounts, .localFiles]
        case .songs: [.likeSong, .importMusic, .explore, .connectAccounts, .localFiles]
        case .albums: [.explore, .importMusic, .connectAccounts]
        case .artists: [.explore, .importMusic, .connectAccounts]
        case .playlists: [.newPlaylist, .importMusic, .connectAccounts]
        case .podcasts: [.explore]
        case .history: [.explore, .likeSong]
        case .local: [.localFiles]
        }
    }
}

// MARK: - the engine

struct MusicLibraryRequest: Equatable, Sendable {
    var sort: MusicLibrarySort
    var reversed = false
    var filter = MusicLibraryFilterState()
}

// MARK: - history paging

enum MusicLibraryHistoryPaging {
    static let pageSize = 500
    /// How many of `total` records to show after `pages` pages were asked for.
    static func visible(total: Int, pages: Int) -> Int { min(total, max(1, pages) * pageSize) }
}

/// Which rows start a new day in a history list that is in time order.
enum MusicLibraryHistoryDays {
    static func startsDay(_ i: Int, dates: [Date], calendar: Calendar = .current) -> Bool {
        guard dates.indices.contains(i) else { return false }
        return i == 0 || !calendar.isDate(dates[i], inSameDayAs: dates[i - 1])
    }
}
