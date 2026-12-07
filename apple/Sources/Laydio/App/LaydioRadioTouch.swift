#if os(iOS)
import SwiftUI

// Radio on iPhone and iPad: live internet stations (Radio Browser) beside the song stations Laydio already makes from the person's music. Each has its own
// look: live radio is compact cards and a LIVE mark, never a song row with a fake length.

/// The two kinds of radio, one switch at the top.
enum LaydioRadioMode: String, CaseIterable, Identifiable { case live, songs; var id: String { rawValue } }

struct LaydioRadioScreen: View {
    @Bindable var hub: MusicHub
    var radio: LiveRadioHub = .shared
    @AppStorage("laydio.radio.mode") private var modeRaw = LaydioRadioMode.live.rawValue
    @Environment(\.musicLayoutClass) private var cls

    private var mode: LaydioRadioMode { LaydioRadioMode(rawValue: modeRaw) ?? .live }

    var body: some View {
        let header = AnyView(LaydioRadioHeader(hub: hub, mode: Binding(get: { mode }, set: { modeRaw = $0.rawValue })))
        Group {
            switch mode {
            case .live: LaydioLiveRadioPage(hub: hub, radio: radio, header: header)
            case .songs: MusicRadioView(hub: hub, touchHeader: header)
            }
        }
        .navigationTitle(Localized.string("Radio"))
        .sensoryFeedback(.selection, trigger: modeRaw)
    }
}

/// Radio's page header, drawn like Listen Now's and Podcasts': a line above the large title, the round search and places buttons, then the switch
/// between live and song stations. It scrolls with the page (no system bar above it).
struct LaydioRadioHeader: View {
    let hub: MusicHub
    @Binding var mode: LaydioRadioMode

    var body: some View {
        VStack(alignment: .leading, spacing: MusicSpace.md) {
            HStack(alignment: .bottom, spacing: MusicSpace.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Localized.string("Live and song stations")).font(.system(.subheadline, weight: .semibold)).foregroundStyle(ColorTokens.textSecondary)
                    Text(Localized.string("Radio")).font(Typography.pageTitle).foregroundStyle(ColorTokens.textPrimary).lineLimit(1).minimumScaleFactor(0.7)
                        .accessibilityAddTraits(.isHeader)
                }
                Spacer(minLength: 0)
                LaydioSearchButton(hub: hub, inPage: true)
                LaydioPlacesMenu(hub: hub, inPage: true)
            }
            Picker(Localized.string("Radio"), selection: $mode) {
                Text(Localized.string("Live Radio")).tag(LaydioRadioMode.live)
                Text(Localized.string("Song Stations")).tag(LaydioRadioMode.songs)
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 520, alignment: .leading)
        }
    }
}

// MARK: - live page

struct LaydioLiveRadioPage: View {
    let hub: MusicHub
    let radio: LiveRadioHub
    /// The Radio header (title, buttons, mode switch), first in the scrolling column.
    var header: AnyView = AnyView(EmptyView())
    @State private var browsing: LiveFacetKind?
    @State private var searching = false
    @Environment(\.musicLayoutClass) private var cls

    private var region: String { MusicRegionChoice.shared.region.uppercased() }
    private var languages: [String] { Array(radio.library.languages.prefix(2)) }
    /// Worldwide (no country chosen) has no country shelf: an empty country code is an unfiltered search, the same stations as Popular Worldwide.
    private var queries: [LiveRadioQuery] { [.popular] + (region.isEmpty ? [] : [.country(region)]) + languages.map { .language(LiveRadioHub.directoryName($0)) } }

    var body: some View {
        let metrics = MusicHomeTouchMetrics(cls: cls)
        MusicPageColumn(spacing: metrics.sectionGap, memoryKey: "screen:radio.live") {
            header
            searchField
            if radio.player.station != nil { LaydioLiveNowCard(radio: radio) }
            if !radio.library.recents.isEmpty {
                shelf(Localized.string("Recently Played"), radio.library.recents)
            }
            if !radio.library.favourites.isEmpty {
                shelf(Localized.string("Favorites"), radio.library.favourites)
            }
            recommended
            if !region.isEmpty {
                loadedShelf(.country(region), title: Localized.string("Stations in %@", MusicDiscoveryRegion.name(region.lowercased())),
                            reason: Localized.string("Broadcasting from the region you chose"))
            }
            ForEach(languages, id: \.self) { code in
                loadedShelf(.language(LiveRadioHub.directoryName(code)), title: Localized.string("%@ Radio", PodcastLanguages.name(code)),
                            reason: Localized.string("Stations that say they broadcast in %@", PodcastLanguages.name(code)))
            }
            loadedShelf(.popular, title: Localized.string("Popular Worldwide"), reason: Localized.string("Most played on the open radio directory"))
            browse
            Text(Localized.string("Stations come from the free Radio Browser directory. Language, country and genre are shown as each station lists them."))
                .font(.footnote).foregroundStyle(ColorTokens.textSecondary).padding(.top, 4)
        }
        .refreshable { for q in queries { radio.load(q, retry: true) } }
        .task(id: queries) { for q in queries { radio.load(q) } }
        .sheet(item: $browsing) { kind in LaydioLiveBrowseSheet(radio: radio, kind: kind) }
        .sheet(isPresented: $searching) { LaydioLiveSearchSheet(radio: radio) }
    }

    /// A search field for stations. A field, not a second magnifying glass: the header's glass searches everything, this one only stations.
    private var searchField: some View {
        VStack(alignment: .leading, spacing: MusicSpace.sm) {
            Button { searching = true } label: {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(ColorTokens.textSecondary)
                    Text(Localized.string("Search stations")).foregroundStyle(ColorTokens.textSecondary)
                    Spacer(minLength: 0)
                }
                .font(.body)
                .padding(.horizontal, 12)
                .frame(minHeight: MusicTokens.hitTarget)
                .background(ColorTokens.elevated, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder private var recommended: some View {
        let list = radio.recommended(region: region)
        if list.count >= 4 {
            shelf(Localized.string("Recommended for You"), list, reason: Localized.string("By the languages and formats you listen to"))
        }
    }

    @ViewBuilder private func loadedShelf(_ q: LiveRadioQuery, title: String, reason: String) -> some View {
        switch radio.list(q) {
        case .loaded(let list) where !list.isEmpty: shelf(title, Array(list.prefix(24)), reason: reason)
        case .loading, .idle:
            VStack(alignment: .leading, spacing: 12) {
                MusicHomeTouchHeading(title: title, reason: reason)
                MusicHomeTouchRail(spacing: 12) { ForEach(0..<5, id: \.self) { _ in LaydioStationCardSkeleton() } }
            }
            .accessibilityHidden(true)
        case .failed:
            VStack(alignment: .leading, spacing: 8) {
                MusicHomeTouchHeading(title: title)
                HStack {
                    Text(Localized.string("Couldn't reach the radio directory.")).font(.subheadline).foregroundStyle(ColorTokens.textSecondary)
                    Spacer(minLength: 0)
                    Button(Localized.string("Try Again")) { radio.load(q, retry: true) }.font(.subheadline.weight(.semibold))
                }
            }
        default: EmptyView()     // loaded but empty: the section is left out
        }
    }

    private func shelf(_ title: String, _ list: [LiveStation], reason: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            MusicHomeTouchHeading(title: title, reason: reason)
            MusicHomeTouchRail(spacing: 12) {
                ForEach(list) { s in LaydioStationCard(station: s, radio: radio) }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var browse: some View {
        VStack(alignment: .leading, spacing: 12) {
            MusicHomeTouchHeading(title: Localized.string("Browse"))
            HStack(spacing: 10) {
                browseButton(.language, Localized.string("Languages"), "character.bubble")
                browseButton(.country, Localized.string("Countries"), "globe")
                browseButton(.tag, Localized.string("Genres"), "guitars")
            }
        }
    }

    private func browseButton(_ k: LiveFacetKind, _ title: String, _ symbol: String) -> some View {
        Button { browsing = k } label: {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.title3.weight(.semibold))
                Text(verbatim: title).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 72)
            .background(ColorTokens.elevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(LaydioPressStyle()).foregroundStyle(ColorTokens.textPrimary)
    }
}

extension LiveFacetKind: Identifiable { var id: String { rawValue } }

// MARK: - pieces

/// A station's logo: its favicon on a soft tile, or its initials on a colour made from its name when it has none (most favicons are tiny or missing).
struct LaydioStationLogo: View {
    let station: LiveStation
    var size: CGFloat?
    var corner: CGFloat = 10

    var body: some View {
        ZStack {
            LinearGradient(colors: [Self.hue(station.name).opacity(0.95), Self.hue(station.name + "·").opacity(0.75)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Text(verbatim: Self.initials(station.name))
                .font(.system(size: max(12, (size ?? 120) * 0.32), weight: .heavy, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.92)).minimumScaleFactor(0.5).padding(6)
            if let f = station.favicon {
                ArtworkImage(url: f.absoluteString, kind: .poster, contentMode: .fit, symbol: "dot.radiowaves.left.and.right", showsPlaceholder: false)
                    .padding((size ?? 120) * 0.12)
                    .background { Color.white.opacity(0.001) }
            }
        }
        .frame(width: size, height: size)
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 0.75))
        .accessibilityHidden(true)
    }

    static func initials(_ name: String) -> String {
        let words = name.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).prefix(2)
        let s = words.compactMap(\.first).map(String.init).joined()
        return s.isEmpty ? "FM" : s.uppercased()
    }

    static func hue(_ s: String) -> Color {
        var h: UInt64 = 1469598103934665603
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return Color(hue: Double(h % 360) / 360, saturation: 0.55, brightness: 0.55)
    }
}

/// LIVE, or what the connection is doing when it is not playing.
struct LaydioLiveBadge: View {
    let state: LiveRadioState
    var small = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        let live = state == .playing
        HStack(spacing: 4) {
            Circle().fill(live ? Color.red : ColorTokens.textSecondary).frame(width: small ? 5 : 7, height: small ? 5 : 7)
                .opacity(live && pulse && !reduceMotion ? 0.35 : 1)
            Text(Localized.string("LIVE")).font(small ? .caption2.weight(.heavy) : .caption.weight(.heavy)).tracking(0.8) // grows with Dynamic Type
        }
        .padding(.horizontal, small ? 5 : 7).padding(.vertical, small ? 2 : 3)
        .background((live ? Color.red : ColorTokens.textSecondary).opacity(0.18), in: Capsule())
        .foregroundStyle(live ? Color.red : ColorTokens.textSecondary)
        .onAppear { if !reduceMotion { withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { pulse = true } } }
        .accessibilityLabel(Localized.string("Live"))
    }
}

/// The words under a station: what is on air, or the connection state.
enum LaydioLiveWords {
    @MainActor static func subtitle(_ p: LiveRadioPlayer) -> String {
        switch p.state {
        case .connecting: return Localized.string("Connecting…")
        case .buffering: return Localized.string("Buffering…")
        case .reconnecting(let n): return Localized.string("Reconnecting (%@ of %@)…", "\(n)", "\(LiveRadioPlayer.retryDelays.count)")
        case .unavailable: return Localized.string("Station unavailable")
        case .stopped: return Localized.string("Stopped")
        case .idle: return ""
        case .playing: return p.nowTitle ?? p.station.map { LiveRadioRules.facts($0) } ?? ""
        }
    }
}

/// A compact station card: the logo, the name and the facts it listed. Tap plays; a long press favourites or opens the station's website.
struct LaydioStationCard: View {
    let station: LiveStation
    let radio: LiveRadioHub
    var width: CGFloat = 132

    var body: some View {
        let current = radio.player.station?.id == station.id
        Button { radio.play(station) } label: {
            VStack(alignment: .leading, spacing: 6) {
                LaydioStationLogo(station: station, size: width, corner: 14)
                    .overlay(alignment: .bottomLeading) { if current { LaydioLiveBadge(state: radio.player.state, small: true).padding(6) } }
                Text(verbatim: station.name).font(.subheadline.weight(.semibold)).foregroundStyle(current ? ColorTokens.accent : ColorTokens.textPrimary)
                    .lineLimit(2).multilineTextAlignment(.leading)
                let facts = LiveRadioRules.facts(station)
                if !facts.isEmpty { Text(verbatim: facts).font(.caption).foregroundStyle(ColorTokens.textSecondary).lineLimit(1) }
            }
            .frame(width: width, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(LaydioPressStyle())
        .contextMenu { LaydioStationMenu(station: station, radio: radio) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(station.name)
        .accessibilityValue(LiveRadioRules.facts(station))
        .accessibilityHint(Localized.string("Plays this station"))
    }
}

struct LaydioStationMenu: View {
    let station: LiveStation
    let radio: LiveRadioHub
    var body: some View {
        Button(Localized.string("Play"), systemImage: "play.fill") { radio.play(station) }
        Button(radio.library.isFavourite(station.id) ? Localized.string("Remove from Favorites") : Localized.string("Add to Favorites"),
               systemImage: radio.library.isFavourite(station.id) ? "star.slash" : "star") { radio.library.toggleFavourite(station) }
        if let h = station.homepage { Link(destination: h) { Label(Localized.string("Station Website"), systemImage: "safari") } }
    }
}

struct LaydioStationCardSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            RoundedRectangle(cornerRadius: 14).fill(ColorTokens.elevated).frame(width: 132, height: 132)
            RoundedRectangle(cornerRadius: 3).fill(ColorTokens.elevated).frame(width: 100, height: 10)
            RoundedRectangle(cornerRadius: 3).fill(ColorTokens.card).frame(width: 70, height: 8)
        }
    }
}

/// A row in the browse and search lists.
struct LaydioStationRow: View {
    let station: LiveStation
    let radio: LiveRadioHub
    var body: some View {
        let current = radio.player.station?.id == station.id
        Button { radio.play(station) } label: {
            HStack(spacing: 12) {
                LaydioStationLogo(station: station, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: station.name).font(.body.weight(.semibold)).foregroundStyle(current ? ColorTokens.accent : ColorTokens.textPrimary).lineLimit(1)
                    let facts = LiveRadioRules.facts(station)
                    Text(verbatim: facts.isEmpty ? Localized.string("Language not listed") : facts).font(.footnote).foregroundStyle(ColorTokens.textSecondary).lineLimit(1)
                    if !station.tags.isEmpty { Text(verbatim: station.tags.prefix(3).joined(separator: ", ")).font(.caption).foregroundStyle(ColorTokens.textTertiary).lineLimit(1) }
                }
                Spacer(minLength: 0)
                if current { LaydioLiveBadge(state: radio.player.state, small: true) }
                else if radio.library.isFavourite(station.id) { Image(systemName: "star.fill").font(.caption).foregroundStyle(ColorTokens.accent).accessibilityLabel(Localized.string("Favorite")) }
            }
            .frame(minHeight: 56).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { LaydioStationMenu(station: station, radio: radio) }
        .swipeActions(edge: .trailing) {
            Button { radio.library.toggleFavourite(station) } label: {
                Label(radio.library.isFavourite(station.id) ? Localized.string("Unfavorite") : Localized.string("Favorite"), systemImage: "star")
            }
            .tint(ColorTokens.accent)
        }
    }
}

/// What is on right now, at the top of the Live page.
struct LaydioLiveNowCard: View {
    let radio: LiveRadioHub
    var body: some View {
        let p = radio.player
        if let s = p.station {
            HStack(spacing: 14) {
                LaydioStationLogo(station: s, size: 64, corner: 12)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) { LaydioLiveBadge(state: p.state); Text(verbatim: s.name).font(.headline).lineLimit(1) }
                    Text(verbatim: LaydioLiveWords.subtitle(p)).font(.subheadline).foregroundStyle(ColorTokens.textSecondary).lineLimit(2)
                }
                Spacer(minLength: 0)
                Button { p.state == .unavailable ? p.resume() : p.toggle() } label: {
                    Image(systemName: p.state == .unavailable ? "arrow.clockwise" : (p.isPlaying ? "stop.fill" : "play.fill"))
                        .font(.title3.weight(.bold)).frame(width: 48, height: 48)
                        .background(ColorTokens.accent, in: Circle()).foregroundStyle(ColorTokens.onAccent(ColorTokens.accent))
                }
                .buttonStyle(LaydioPressStyle())
                .accessibilityLabel(p.state == .unavailable ? Localized.string("Try Again") : (p.isPlaying ? Localized.string("Stop") : MusicA11yLabels.play))
            }
            .padding(14)
            .background(ColorTokens.elevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .onTapGesture { radio.expanded = true }
            .accessibilityElement(children: .contain)
            .accessibilityAction(named: Localized.string("Open Now Playing")) { radio.expanded = true }
        }
    }
}

// MARK: - browse and search

/// Every language, country or genre the directory lists, filterable, each opening its stations.
struct LaydioLiveBrowseSheet: View {
    let radio: LiveRadioHub
    let kind: LiveFacetKind
    @State private var filter = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                switch radio.facets[kind] ?? .idle {
                case .loaded(let all):
                    let q = filter.trimmingCharacters(in: .whitespaces).lowercased()
                    let shown = q.isEmpty ? all : all.filter { $0.title.lowercased().contains(q) || $0.key.contains(q) }
                    List(shown) { f in
                        NavigationLink(value: f) {
                            HStack {
                                Text(verbatim: f.title)
                                Spacer()
                                Text(verbatim: f.count.formatted()).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                    }
                    .listStyle(.plain)
                    .overlay { if shown.isEmpty, !filter.isEmpty { ContentUnavailableView.search(text: filter) } } // "no results" only for a real search
                case .failed:
                    ContentUnavailableView {
                        Label(Localized.string("Couldn't reach the radio directory."), systemImage: "wifi.exclamationmark")
                    } actions: { Button(Localized.string("Try Again")) { radio.loadFacets(kind) } }
                default:
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .searchable(text: $filter, placement: .navigationBarDrawer(displayMode: .always))
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: LiveFacet.self) { f in LaydioLiveStationList(radio: radio, query: query(f), title: f.title) }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(Localized.string("Done")) { dismiss() } } }
        }
        .task { radio.loadFacets(kind) }
    }

    private var title: String {
        switch kind { case .language: Localized.string("Languages"); case .country: Localized.string("Countries"); case .tag: Localized.string("Genres") }
    }

    private func query(_ f: LiveFacet) -> LiveRadioQuery {
        switch kind { case .language: .language(f.key); case .country: .country(f.key); case .tag: .tag(f.key) }
    }
}

struct LaydioLiveStationList: View {
    let radio: LiveRadioHub
    let query: LiveRadioQuery
    let title: String

    var body: some View {
        Group {
            switch radio.list(query) {
            case .loaded(let list) where list.isEmpty:
                ContentUnavailableView(Localized.string("No stations"), systemImage: "dot.radiowaves.left.and.right",
                                       description: Text(Localized.string("No working stations are listed here right now.")))
            case .loaded(let list):
                List(list) { s in LaydioStationRow(station: s, radio: radio) }.listStyle(.plain)
            case .failed:
                ContentUnavailableView {
                    Label(Localized.string("Couldn't reach the radio directory."), systemImage: "wifi.exclamationmark")
                } actions: { Button(Localized.string("Try Again")) { radio.load(query, retry: true) } }
            default:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle(title)
        .task { radio.load(query) }
    }
}

struct LaydioLiveSearchSheet: View {
    let radio: LiveRadioHub
    @State private var text = ""
    @State private var submitted: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let s = submitted { LaydioLiveStationList(radio: radio, query: .search(s), title: s) }
                else {
                    ContentUnavailableView(Localized.string("Search Live Radio"), systemImage: "magnifyingglass",
                                           description: Text(Localized.string("Find a station by its name.")))
                }
            }
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: Localized.string("Station name"))
            .onSubmit(of: .search) {
                let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
                submitted = t.count >= 2 ? t : nil
            }
            .navigationTitle(Localized.string("Search"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(Localized.string("Done")) { dismiss() } } }
        }
    }
}

// MARK: - Now Playing

/// Live radio's full screen: the station's logo large, LIVE, the station's own name and listed facts, and — kept apart — what is on air. Play or stop,
/// favourite, the audio route and a sleep timer. No progress bar and no seeking: a live stream has neither.
struct LaydioLiveNowPlayingScreen: View {
    let radio: LiveRadioHub
    @State private var palette = MusicArtworkPalette.neutral
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let p = radio.player
        if let s = p.station {
            GeometryReader { g in
                let side = min(g.size.width - 64, g.size.height * 0.38, 340)
                ZStack {
                    LaydioPlainAtmosphere(palette: palette, increasedContrast: contrast == .increased)
                    VStack(spacing: 0) {
                        topBar(s)
                        Spacer(minLength: 12)
                        LaydioStationLogo(station: s, size: max(120, side), corner: 22)
                            .shadow(color: Color.black.opacity(0.5), radius: 26, y: 14)
                            .scaleEffect(p.state == .playing || reduceMotion ? 1 : 0.94)
                            .animation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.8), value: p.state == .playing)
                        Spacer(minLength: 16)
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                LaydioLiveBadge(state: p.state)
                                Spacer(minLength: 0)
                                if let d = p.sleepDeadline {
                                    Label { Text(d, style: .timer).monospacedDigit() } icon: { Image(systemName: "moon.zzz.fill") }
                                        .font(.caption.weight(.semibold)).foregroundStyle(Color.white.opacity(0.7))
                                        .accessibilityLabel(Localized.string("Sleep timer")).accessibilityValue(Text(d, style: .timer))
                                }
                            }
                            Text(verbatim: s.name).font(.system(.title, weight: .heavy)).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.7)
                                .accessibilityAddTraits(.isHeader)
                            let facts = LiveRadioRules.facts(s)
                            if !facts.isEmpty { Text(verbatim: facts).font(.subheadline.weight(.medium)).foregroundStyle(Color.white.opacity(0.65)) }
                            onAir(p)
                        }
                        .frame(maxWidth: 560, alignment: .leading)
                        .padding(.horizontal, 28)
                        Spacer(minLength: 16)
                        controls(p, s)
                        Spacer(minLength: 20)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .preferredColorScheme(.dark)
            .task(id: s.favicon) { await loadPalette(s) }
            .sensoryFeedback(.impact(weight: .medium), trigger: p.state == .playing)
            .accessibilityAction(.escape) { radio.expanded = false }
        }
    }

    private func topBar(_ s: LiveStation) -> some View {
        HStack {
            Button { radio.expanded = false } label: { Image(systemName: "chevron.down").font(.body.weight(.bold)).frame(width: 44, height: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain).foregroundStyle(Color.white.opacity(0.85))
                .accessibilityLabel(Localized.string("Close Now Playing"))
            Spacer()
            Text(Localized.string("Live Radio")).font(.caption2.weight(.heavy)).textCase(.uppercase).tracking(1.1).foregroundStyle(Color.white.opacity(0.6))
            Spacer()
            Menu {
                LaydioStationMenu(station: s, radio: radio)
                Divider()
                Button(Localized.string("Close Station"), systemImage: "xmark") { radio.expanded = false; radio.player.close() }
            } label: { Image(systemName: "ellipsis").font(.body.weight(.bold)).frame(width: 44, height: 44).contentShape(Rectangle()) }
                .foregroundStyle(Color.white.opacity(0.85))
                .accessibilityLabel(Localized.string("More"))
        }
        .padding(.horizontal, 12).frame(height: 52)
    }

    /// The song or programme on air when the stream says; the connection state when it is not playing. Never the station's name repeated.
    @ViewBuilder private func onAir(_ p: LiveRadioPlayer) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            switch p.state {
            case .playing, .buffering:
                Text(Localized.string("On air")).font(.caption2.weight(.heavy)).textCase(.uppercase).tracking(1).foregroundStyle(Color.white.opacity(0.5))
                Text(verbatim: p.nowTitle ?? Localized.string("This station isn't sending song information."))
                    .font(p.nowTitle == nil ? .subheadline : .headline).foregroundStyle(Color.white.opacity(p.nowTitle == nil ? 0.55 : 0.92))
                    .lineLimit(3).contentTransition(.opacity)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: p.nowTitle)
            case .unavailable:
                Text(Localized.string("This station isn't responding. It may be off the air or blocked on this network.")).font(.subheadline).foregroundStyle(ColorTokens.warning)
            default:
                Text(verbatim: LaydioLiveWords.subtitle(p)).font(.subheadline).foregroundStyle(Color.white.opacity(0.65))
            }
        }
        .padding(.top, 10)
        .accessibilityElement(children: .combine)
    }

    private func controls(_ p: LiveRadioPlayer, _ s: LiveStation) -> some View {
        HStack(spacing: 0) {
            let fav = radio.library.isFavourite(s.id)
            Button { radio.library.toggleFavourite(s) } label: {
                Image(systemName: fav ? "star.fill" : "star").font(.title2.weight(.semibold)).frame(width: 60, height: 60).contentShape(Rectangle())
            }
            .buttonStyle(LaydioPressStyle()).foregroundStyle(fav ? palette.accent.color : Color.white.opacity(0.8))
            .accessibilityLabel(fav ? Localized.string("Remove from Favorites") : Localized.string("Add to Favorites"))
            .sensoryFeedback(.selection, trigger: fav)
            Spacer()
            Button { p.state == .unavailable ? p.resume() : p.toggle() } label: {
                ZStack {
                    Circle().fill(Color.white).frame(width: 78, height: 78)
                    if p.state == .connecting { ProgressView().tint(.black) }
                    else {
                        Image(systemName: p.state == .unavailable ? "arrow.clockwise" : (p.isPlaying ? "stop.fill" : "play.fill"))
                            .font(.system(size: 30, weight: .bold)).foregroundStyle(.black).contentTransition(.symbolEffect(.replace))
                    }
                }
            }
            .buttonStyle(LaydioPressStyle())
            .accessibilityLabel(p.state == .unavailable ? Localized.string("Try Again") : (p.isPlaying ? Localized.string("Stop") : MusicA11yLabels.play))
            .keyboardShortcut(.space, modifiers: [])
            Spacer()
            Menu {
                Section(Localized.string("Sleep Timer")) {
                    ForEach([15, 30, 45, 60, 90], id: \.self) { m in Button(Localized.string("%@ minutes", "\(m)")) { p.setSleep(minutes: m) } }
                    if p.sleepDeadline != nil { Button(Localized.string("Turn Off Sleep Timer"), role: .destructive) { p.setSleep(minutes: nil) } }
                }
            } label: {
                Image(systemName: p.sleepDeadline == nil ? "moon.zzz" : "moon.zzz.fill").font(.title2.weight(.semibold)).frame(width: 60, height: 60).contentShape(Rectangle())
            }
            .foregroundStyle(p.sleepDeadline == nil ? Color.white.opacity(0.8) : palette.accent.color)
            .accessibilityLabel(Localized.string("Sleep Timer"))
        }
        .frame(maxWidth: 420)
        .padding(.horizontal, 28)
        .overlay(alignment: .bottom) {
            LaydioRoutePicker().frame(width: 44, height: 44).offset(y: 56).accessibilityLabel(Localized.string("Audio output"))
        }
        .padding(.bottom, 44)
    }

    private func loadPalette(_ s: LiveStation) async {
        guard let f = s.favicon?.absoluteString else { palette = .neutral; return }
        if let known = MusicArtworkPaletteMemory.shared.get(f) { palette = known; return }
        let p = await MusicArtworkPaletteCache.shared.palette(for: f)
        guard !Task.isCancelled else { return }
        if reduceMotion { palette = p ?? .neutral } else { withAnimation(.easeInOut(duration: 0.6)) { palette = p ?? .neutral } }
    }
}

/// Near black, washed with the artwork's colours: the Now Playing ground for a podcast or a station (no song to draw a blurred cover from).
struct LaydioPlainAtmosphere: View {
    let palette: MusicArtworkPalette
    var increasedContrast = false
    var body: some View {
        ZStack {
            Color(red: 0.035, green: 0.035, blue: 0.04)
            LinearGradient(stops: [.init(color: palette.base.color, location: 0), .init(color: palette.base.color.opacity(0.5), location: 0.5), .init(color: .clear, location: 0.95)],
                           startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [palette.glow.color.opacity(0.7), .clear], center: UnitPoint(x: 0.85, y: 1.05), startRadius: 10, endRadius: 520)
            LinearGradient(colors: [Color.black.opacity(increasedContrast ? 0.35 : 0.08), Color.black.opacity(increasedContrast ? 0.75 : 0.45)], startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}
#endif
