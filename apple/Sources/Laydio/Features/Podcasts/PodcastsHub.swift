import Foundation
import SwiftUI
import Observation
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// The sections of the Podcasts sidebar.
enum PodcastsSection: String, CaseIterable, Identifiable, Sendable {
    case discover, following, recent, upNext
    var id: String { rawValue }
    var title: LocalizedStringKey {
        switch self { case .discover: "Discover"; case .following: "Following"; case .recent: "Recently Played"; case .upNext: "Up Next" }
    }
    var titleText: String {
        switch self { case .discover: "Discover"; case .following: "Following"; case .recent: "Recently Played"; case .upNext: "Up Next" }
    }
    var symbol: String {
        switch self { case .discover: "sparkles"; case .following: "heart"; case .recent: "clock"; case .upNext: "text.line.first.and.arrowtriangle.forward" }
    }
}

/// A page above the section's own page. The stack is what Back unwinds.
enum PodcastsRoute: Equatable, Sendable {
    case genre(PodcastGenre)
    case show(PodcastSubscription)
    /// iPhone and iPad: every item of one landing shelf.
    case shelf(PodcastShelf)
    /// iPhone and iPad: shows whose feeds declare this language (base code).
    case language(String)
}

/// The landing shelves that open in full on touch.
enum PodcastShelf: String, Equatable, Sendable { case newEpisodes, continueListening, downloaded }

/// Where the person is inside Podcasts, as plain values.
struct PodcastsNav: Equatable, Sendable {
    var section = PodcastsSection.discover
    private(set) var stack: [PodcastsRoute] = []

    var top: PodcastsRoute? { stack.last }
    var canGoBack: Bool { !stack.isEmpty }
    mutating func select(_ s: PodcastsSection) { section = s; stack = [] }
    mutating func push(_ r: PodcastsRoute) { stack.append(r) }
    @discardableResult mutating func back() -> PodcastsRoute? { stack.popLast() }
}

enum PodcastsLoad<T: Equatable>: Equatable { case idle, loading, loaded(T), failed }

/// Everything the Podcasts screens do, with no layout. The main window, the sidebar and the bottom bar all read the one instance.
@MainActor @Observable
final class PodcastsHub {
    static let shared = PodcastsHub(service: PodcastService(defaults: .standard), catalog: PodcastCatalogService(), library: PodcastLibrary(defaults: .standard), player: nil)

    var service: PodcastService
    let catalog: PodcastCatalogService
    let library: PodcastLibrary
    let player: PodcastPlayer
    var nav = PodcastsNav()
    private(set) var following: [PodcastSubscription] = []
    private(set) var top: PodcastsLoad<PodcastCatalogResult> = .idle
    private(set) var genreResults: PodcastsLoad<PodcastCatalogResult> = .idle
    private(set) var genre: PodcastGenre?
    var term = "" { didSet { if term.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, oldValue != term { clearSearch() } } }
    private(set) var found: [PodcastSubscription] = []
    private(set) var searching = false
    private(set) var message: String?
    /// Episodes saved for offline listening.
    let downloads: PodcastDownloads
    /// New episodes of followed shows, newest first (the "New from your shows" shelf).
    private(set) var latest: PodcastsLoad<[PodcastEpisodeRef]> = .idle
    /// Shows whose feeds declare a language, per base language code (the language shelves).
    private(set) var languageShows: [String: PodcastsLoad<[PodcastSubscription]>] = [:]
    /// Feeds read this session, for the show's own episode order (next and previous episode). Bounded.
    @ObservationIgnored private(set) var feeds: [URL: PodcastFeed] = [:]
    @ObservationIgnored private var feedOrder: [URL] = []
    @ObservationIgnored private var latestTask: Task<Void, Never>?
    @ObservationIgnored private var latestAt: Date?
    @ObservationIgnored private var languageTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var lifecycleTokens: [NSObjectProtocol] = []
    @ObservationIgnored private var remote: PodcastRemote?
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var topTask: Task<Void, Never>?
    @ObservationIgnored private var genreTask: Task<Void, Never>?

    init(service: PodcastService, catalog: PodcastCatalogService, library: PodcastLibrary, player: PodcastPlayer?, downloads: PodcastDownloads? = nil) {
        self.service = service; self.catalog = catalog; self.library = library
        self.player = player ?? PodcastPlayer(library: library)
        self.downloads = downloads ?? PodcastDownloads()
        following = service.subscriptions()
        let d = self.downloads
        self.player.localFile = { d.localFile(for: $0.itemID) }
        self.player.followOn = { [weak self] ref in self?.neighbour(of: ref, forward: true) }
        self.player.followBack = { [weak self] ref in self?.neighbour(of: ref, forward: false) }
    }

    /// Connects Podcasts to the running app: the same followed shows as the Files window, the library player that a podcast stops, services' media, the media keys.
    func attach(container: AppContainer, ownership: AudioOwnership = .shared) {
        service = container.podcasts; reloadFollowing()
        let player = self.player
        // Podcasts is one participant of the audio coordinator: another source taking the audio pauses it (the native player is stopped by Podcasts, not the reverse).
        ownership.register(ClosureAudioParticipant(.podcasts, isPlaying: { player.isPlaying }, pause: { player.pause() }))
        player.claimAudio = { [weak ownership] in _ = ownership?.claim(.podcasts, reason: .podcastPlay) }
        player.releaseAudio = { [weak ownership] in _ = ownership?.release(.podcasts, reason: .stopped) }
        if remote == nil { remote = PodcastRemote(player: player, artwork: container.artwork) }
        // The place is written every few seconds while playing; leaving the foreground or quitting writes it at once.
        if lifecycleTokens.isEmpty {
            #if os(iOS)
            let names = [UIApplication.didEnterBackgroundNotification, UIApplication.willTerminateNotification]
            #else
            let names = [NSApplication.willTerminateNotification, NSApplication.didResignActiveNotification]
            #endif
            for n in names {
                lifecycleTokens.append(NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { _ in
                    MainActor.assumeIsolated { player.flush() }
                })
            }
        }
    }

    // MARK: feeds read this session

    /// Remembers a feed that was read (show page, new episodes), for the show's episode order and its language. At most 30 are kept.
    func remember(_ feed: PodcastFeed, for url: URL) {
        if feeds[url] == nil { feedOrder.append(url) }
        feeds[url] = feed
        if feedOrder.count > 30 { feeds[feedOrder.removeFirst()] = nil }
        library.noteLanguage(feed.languageCode, for: url)
    }

    /// The show's next (or previous) unplayed episode in its own order, when its feed was read this session. Nothing from another show.
    func neighbour(of ref: PodcastEpisodeRef, forward: Bool) -> PodcastEpisodeRef? {
        guard let feed = feeds[ref.feedURL] else { return nil }
        let show = PodcastSubscription(feedURL: ref.feedURL, title: ref.showTitle, author: "", artwork: feed.artwork)
        let e = PodcastShowOrder.neighbour(of: ref, in: feed, forward: forward) { self.library.progress(of: $0)?.played ?? false }
        return e.map { PodcastEpisodeRef($0, show: show, showArtwork: feed.artwork) }
    }

    var isSearchActive: Bool { searching || !found.isEmpty || message != nil }

    // MARK: following

    func reloadFollowing() { following = service.subscriptions() }
    func unfollow(_ s: PodcastSubscription) { service.unsubscribe(s.feedURL); reloadFollowing() }
    func isFollowing(_ s: PodcastSubscription) -> Bool { following.contains { $0.feedURL == s.feedURL } }
    func hasNew(_ s: PodcastSubscription) -> Bool { library.hasNewEpisode(s.feedURL) }

    /// Reads each followed show's feed for its newest episode date (the dot on its cover) and its new episodes. At most every 15 minutes unless `force`
    /// (pull to refresh); the feed store answers fresh feeds from memory and asks the rest conditionally, four at a time.
    func refreshFollowing(force: Bool = false) {
        if !force, let at = latestAt, Date().timeIntervalSince(at) < 15 * 60, latestTask != nil || latest != .idle { return }
        latestTask?.cancel()
        latestAt = Date()
        let shows = Array(following.prefix(60))
        guard !shows.isEmpty else { latest = .loaded([]); return }
        if case .loaded = latest {} else { latest = .loading }
        latestTask = Task { [service] in
            let feeds = await PodcastsHub.read(shows.map(\.feedURL), width: 4, refresh: force, service: service)
            guard !Task.isCancelled else { return }
            var refs: [PodcastEpisodeRef] = []
            for s in shows {
                guard let feed = feeds[s.feedURL] else { continue }
                remember(feed, for: s.feedURL)
                library.noteLatest(feed.episodes.compactMap(\.published).max(), for: s.feedURL)
                refs += PodcastNewEpisodes.pick(feed, show: s, days: 21, perShow: 3) { self.library.progress(of: $0)?.played ?? false }
            }
            latest = .loaded(Array(refs.sorted { ($0.published ?? .distantPast) > ($1.published ?? .distantPast) }.prefix(40)))
            latestTask = nil
        }
    }

    /// Looks for new episodes and waits for the answer (the notices ask this way); an empty list when nothing could be read.
    func refreshFollowingAndWait() async -> [PodcastEpisodeRef] {
        refreshFollowing(force: true)
        await latestTask?.value
        if case .loaded(let refs) = latest { return refs }
        return []
    }

    /// Reads feeds with at most `width` requests at a time; a feed that fails is left out.
    nonisolated static func read(_ urls: [URL], width: Int, refresh: Bool, service: PodcastService) async -> [URL: PodcastFeed] {
        await withTaskGroup(of: (URL, PodcastFeed?).self) { group in
            var out: [URL: PodcastFeed] = [:]
            var it = urls.makeIterator()
            for _ in 0..<width { if let u = it.next() { group.addTask { (u, try? await service.load(u, refresh: refresh)) } } }
            while let (u, f) = await group.next() {
                if let f { out[u] = f }
                if Task.isCancelled { group.cancelAll(); break }
                if let n = it.next() { group.addTask { (n, try? await service.load(n, refresh: refresh)) } }
            }
            return out
        }
    }

    // MARK: languages

    /// Shows in one language: the directory is searched by the language's name, then each candidate's own feed is read and only shows whose feed
    /// declares that language are kept. A show whose feed does not say is left out, never assumed.
    func loadLanguage(_ code: String) {
        if case .loaded? = languageShows[code] { return }
        if case .loading? = languageShows[code] { return }
        languageShows[code] = .loading
        let term = PodcastLanguages.searchTerm(code)
        languageTasks[code] = Task { [service] in
            guard let found = try? await service.search(term, limit: 50) else { languageShows[code] = .failed; return }
            let feeds = await PodcastsHub.read(Array(found.prefix(30)).map(\.feedURL), width: 4, refresh: false, service: service)
            guard !Task.isCancelled else { return }
            var kept: [PodcastSubscription] = []
            for s in found { if let f = feeds[s.feedURL] { library.noteLanguage(f.languageCode, for: s.feedURL); if f.languageCode == code { kept.append(s) } } }
            languageShows[code] = .loaded(Array(kept.prefix(18)))
            languageTasks[code] = nil
        }
    }

    // MARK: catalog

    func loadTop(refresh: Bool = false) {
        if case .loading = top { return }
        if !refresh, case .loaded = top { return }
        top = .loading
        topTask?.cancel()
        topTask = Task { [catalog] in
            let r = try? await catalog.top(refresh: refresh)
            guard !Task.isCancelled else { return }
            top = r.map { .loaded($0) } ?? .failed
        }
    }

    func openGenre(_ g: PodcastGenre) {
        nav.push(.genre(g)); genre = g; genreResults = .loading
        genreTask?.cancel()
        genreTask = Task { [catalog] in
            let r = try? await catalog.top(genre: g, limit: 50)
            guard !Task.isCancelled, genre == g else { return }
            genreResults = r.map { .loaded($0) } ?? .failed
        }
    }
    func retryGenre() { if let g = genre { nav.back(); openGenre(g) } }

    // MARK: navigation

    func open(_ s: PodcastSubscription) { nav.push(.show(s)) }
    func openShelf(_ s: PodcastShelf) { nav.push(.shelf(s)) }
    func openLanguage(_ code: String) { nav.push(.language(code)); loadLanguage(code) }

    func back() {
        nav.back()
        if case .genre(let g)? = nav.top { genre = g } else if nav.top == nil { genre = nil }
    }
    func select(_ s: PodcastsSection) { nav.select(s); genre = nil }

    // MARK: search

    func search() {
        let words = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { clearSearch(); return }
        searchTask?.cancel()
        nav.select(.discover)
        message = nil; found = []; searching = true
        searchTask = Task {
            do {
                if let url = URL(string: words), url.scheme?.hasPrefix("http") == true {
                    let sub = try await service.subscribe(url)
                    guard !Task.isCancelled else { return }
                    reloadFollowing(); searching = false; term = ""; message = nil
                    open(sub)
                } else {
                    let r = try await service.search(words)
                    guard !Task.isCancelled else { return }
                    found = r; searching = false; if r.isEmpty { message = "No shows found." }
                }
            } catch {
                guard !Task.isCancelled else { return }
                searching = false; message = error.localizedDescription
            }
        }
    }

    /// The cross, Escape, or an emptied field: the results go, the request in flight is cancelled, and Discover shows again.
    func clearSearch() {
        searchTask?.cancel(); searchTask = nil
        searching = false; found = []; message = nil
        if term != "" { term = "" }
    }

    // MARK: playing

    func play(_ e: PodcastEpisode, of show: PodcastSubscription, showArtwork: URL?) { player.play(PodcastEpisodeRef(e, show: show, showArtwork: showArtwork)) }
}
