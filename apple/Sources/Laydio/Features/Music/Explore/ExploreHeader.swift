import SwiftUI

/// The fixed top of Explore: the title with its actions, the four destinations, and the controls that apply to the one chosen. It stays in view while the page scrolls.
struct ExploreHeader: View {
    @Bindable var model: ExploreModel
    let hub: MusicHub
    @Environment(\.exploreLayout) private var layout

    var body: some View {
        if let route = model.routes.last { routeHeader(route) } else { mainHeader }
    }

    /// A page above a tab: the way back and the page's name; the tabs and their controls return when it is closed.
    private func routeHeader(_ route: ExploreRoute) -> some View {
        let parent = model.routes.count > 1 ? model.routes[model.routes.count - 2].title(model) : ExploreTitles.tabName(model.selection.tab)
        return ExploreRouteHeader(model: model, title: route.title(model), parent: parent)
            .padding(.trailing, hub.player.current != nil ? MusicSpace.huge + MusicSpace.xs : 0)
    }

    #if os(iOS)
    @ScaledMetric(relativeTo: .largeTitle) private var padTitle: CGFloat = 40
    @Environment(\.musicLayoutClass) private var touchClass

    /// Touch: the large title with the page's round actions on its line (Customize on Discover, Refresh, More, the places menu), the four destinations under it, then the controls of the one chosen.
    private var mainHeader: some View {
        VStack(alignment: .leading, spacing: MusicSpace.sm) {
            HStack(alignment: .center, spacing: MusicSpace.xs) {
                Text(verbatim: Localized.string("Explore"))
                    .font(touchClass >= .medium ? .system(size: padTitle, weight: .heavy).width(.condensed) : Typography.pageTitle)
                    .foregroundStyle(ColorTokens.textPrimary).lineLimit(1).minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: MusicSpace.xs)
                // Customize Discover is in the More menu on touch, so the title keeps one size on every tab
                // no Refresh button on touch: Explore refreshes itself once a day in the background (`MusicScreenAutoRefresh`)
                ExploreMoreMenu(model: model, round: true)
                LaydioSearchButton(hub: hub, inPage: true)
                LaydioPlacesMenu(hub: hub, inPage: true)
            }
            ExploreTabBar(model: model)
            ExploreFilterToolbar(model: model)
        }
    }
    #else
    private var mainHeader: some View {
        VStack(alignment: .leading, spacing: MusicSpace.xs) {
            MusicTitleRow {
                Text(verbatim: Localized.string("Explore")).font(Typography.pageTitle).accessibilityAddTraits(.isHeader)
            } trailing: {
                if model.selection.tab == .discover { ExploreCustomizeButton(model: model) }
                Button { model.refresh() } label: { Image(systemName: "arrow.clockwise").foregroundStyle(ColorTokens.textPrimary).frame(width: 28, height: 28) }
                    .musicButton(.secondary, size: .compact).accessibilityLabel(Localized.string("Refresh")).help(Localized.string("Refresh what is shown")).atlas("control.music.exploreRefresh")
                ExploreMoreMenu(model: model)
            }
            if layout.size == .wide {
                HStack(alignment: .center, spacing: MusicSpace.md) { ExploreTabBar(model: model); Spacer(minLength: MusicSpace.sm); ExploreFilterToolbar(model: model) }
            } else {
                ExploreTabBar(model: model)
                ExploreFilterToolbar(model: model)
            }
            Divider().opacity(0.5)
        }
    }
    #endif
}

#if os(iOS)
/// A round 44-point page action (the same as Listen Now's): an icon on the raised ink.
struct ExploreRoundIcon: View {
    let symbol: String
    var body: some View {
        Image(systemName: symbol).font(.system(.body, weight: .semibold)).foregroundStyle(ColorTokens.textPrimary)
            .frame(width: MusicTokens.hitTarget, height: MusicTokens.hitTarget)
            .contentShape(LaydioIconShape())
            // As the system's bar buttons: the glyph stops growing past the largest standard size (it would spill out of the circle), and a
            // long press shows it in the Large Content Viewer.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .accessibilityShowsLargeContentViewer()
    }
}

/// Touch segments: each choice a capsule, the chosen one filled. Every choice is shown at once when the row fits (standard text sizes); only when it does not (large text, a narrow window)
/// does the same row scroll sideways, never wrapping or clipping.
struct ExploreTouchSegments<Value: Hashable>: View {
    let items: [Value]
    let selection: Value
    let title: (Value) -> String
    let select: (Value) -> Void
    var prominent = false
    var atlasID = "control.music.exploreSegment"
    @Environment(\.laydioAccent) private var accent

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row
            ScrollView(.horizontal) { row }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
    }

    private var row: some View {
            HStack(spacing: MusicSpace.md) {
                ForEach(items, id: \.self) { item in
                    let on = item == selection
                    Button { select(item) } label: {
                        Text(verbatim: title(item))
                            .font(.system(prominent ? .headline : .subheadline, weight: on ? .semibold : .regular))
                            .foregroundStyle(on ? ColorTokens.textPrimary : ColorTokens.textSecondary)
                            .lineLimit(1)
                            .padding(.horizontal, MusicSpace.xs)
                            .frame(minHeight: MusicTokens.hitTarget)
                            // the chosen word carries a short underline of the accent; no plate, no outline
                            .overlay(alignment: .bottom) { Capsule().fill(on ? accent : .clear).frame(height: 2).padding(.horizontal, MusicSpace.xs) }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).atlas(atlasID)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
    }
}
#endif

/// The four destinations as one quiet bar: the one shown is underlined, the others are plain text.
struct ExploreTabBar: View {
    @Bindable var model: ExploreModel
    var body: some View {
        #if os(iOS)
        ExploreTouchSegments(items: ExploreTab.allCases, selection: model.selection.tab, title: { ExploreTitles.tabName($0) }, select: { model.choose(tab: $0) }, prominent: true, atlasID: "control.music.exploreTab")
        #else
        desktop
        #endif
    }

    private var desktop: some View {
        HStack(spacing: MusicSpace.sm) {
            ForEach(ExploreTab.allCases, id: \.self) { tab in
                let selected = model.selection.tab == tab
                Button { model.choose(tab: tab) } label: {
                    Text(verbatim: ExploreTitles.tabName(tab)).font(Typography.bodyMedium).foregroundStyle(selected ? ColorTokens.textPrimary : ColorTokens.textSecondary)
                        .padding(.vertical, 6).padding(.horizontal, 6)
                        .overlay(alignment: .bottom) { Rectangle().fill(selected ? ColorTokens.accent : Color.clear).frame(height: 2) }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).exploreKeyboardFocus(corner: 6) { model.choose(tab: tab) }.accessibilityAddTraits(selected ? .isSelected : []).atlas("control.music.exploreTab")
            }
        }
    }
}

/// The pills that apply to the destination shown (and only those), with Reset right beside them.
struct ExploreFilterToolbar: View {
    @Bindable var model: ExploreModel
    @State private var regionOpen = false
    @State private var languagesOpen = false
    @State private var genresOpen = false
    @State private var filtersOpen = false

    private var tab: ExploreTab { model.selection.tab }
    private var route: ExploreRoute? { model.routes.last }
    private var onLanguagePage: Bool { if case .language = route { true } else { false } }
    private var onGenrePage: Bool { false }
    private var onReleasesPage: Bool { if case .newReleases = route { true } else { false } }
    private var onTab: Bool { route == nil }
    /// Each screen shows only the controls it owns. Discover, Browse and Worldwide have no country or language: Discover is worldwide, Browse lists every category, Worldwide is geographic navigation.
    private var chartMode: ExploreChartMode { model.chartMode }
    private var showsRegion: Bool { false }   // Countries has its own directory (2.3); the region is chosen there, not by a pill
    private var showsLanguage: Bool { onReleasesPage }
    private var showsGenre: Bool { onLanguagePage && !model.topGenres.isEmpty }
    private var showsFilters: Bool { onLanguagePage }
    private var showsMode: Bool { onTab && tab == .charts }
    private func modeName(_ m: ExploreChartMode) -> String {
        switch m { case .global: Localized.string("Global"); case .country: Localized.string("Countries"); case .language: Localized.string("Languages"); case .genre: Localized.string("Genres") }
    }

    /// The optional filters that are on, as removable chips. A place or a language that the page is about is a selection, not a filter, so it never becomes a chip (languages do on the genre and releases pages, where they narrow).
    private var chips: [ExploreActiveFilters.Chip] {
        var c: [ExploreActiveFilters.Chip] = []
        if showsGenre, let g = model.selection.genre { c.append(.init(id: "genre", title: model.genreName(g) ?? g, remove: { model.choose(genre: nil) })) }
        if onGenrePage || onReleasesPage, !model.selection.languages.isEmpty { c.append(.init(id: "language", title: ExploreTitles.languagePill(model.selection.languageSet.map(\.displayName)), remove: { model.choose(languages: []) })) }
        if showsFilters {
            if model.preferences.hideExplicit { c.append(.init(id: "explicit", title: Localized.string("Hide explicit songs"), remove: { model.set(hideExplicit: false) })) }
            if model.preferences.playableOnly { c.append(.init(id: "playable", title: Localized.string("Only songs that can play"), remove: { model.set(playableOnly: false) })) }
            if onTab, tab == .charts, let p = model.selection.provider { c.append(.init(id: "source", title: model.capabilities.capability(p)?.name ?? p, remove: { model.choose(provider: nil) })) }
        }
        return c
    }

    var body: some View {
        VStack(alignment: .leading, spacing: MusicSpace.xs) {
            controls
            ExploreActiveFilters(chips: chips) { model.clearOptionalFilters(includingLanguages: onGenrePage || onReleasesPage) }
        }
    }

    @ViewBuilder private var controls: some View {
        #if os(iOS)
        // A phone: the mode and the pills in one row that scrolls sideways, not two or three rows of boxes.
        HStack(spacing: MusicSpace.xs) { controlItems }.laydioPhoneScrollRow()
        #else
        MusicChipFlow(spacing: MusicSpace.xs) { controlItems }
        #endif
    }

    @ViewBuilder private var controlItems: some View {
        Group {
            if showsMode { ExploreSegmented(items: ExploreChartMode.allCases, selection: chartMode, title: { modeName($0) }, select: { model.choose(chartMode: $0) }, atlasID: "control.music.exploreChartMode") }
            if showsRegion {
                ExplorePill(title: model.selection.isWorldwide ? Localized.string("Worldwide") : MusicDiscoveryRegion.name(model.selection.region), active: !model.selection.isWorldwide, systemImage: "globe") { regionOpen = true }
                    .atlas("control.music.exploreRegionPill").popover(isPresented: $regionOpen, arrowEdge: .bottom) { ExploreRegionPicker(model: model) { regionOpen = false } }
            }
            if showsLanguage {
                ExplorePill(title: ExploreTitles.languagePill(model.selection.languageSet.map(\.displayName)), active: !model.selection.languages.isEmpty) { languagesOpen = true }
                    .atlas("control.music.exploreLanguagePill").popover(isPresented: $languagesOpen, arrowEdge: .bottom) { ExploreLanguagePicker(model: model) { languagesOpen = false } }
            }
            if showsGenre {
                ExplorePill(title: model.genreName(model.selection.genre) ?? Localized.string("All genres"), active: model.selection.genre != nil) { genresOpen = true }
                    .atlas("control.music.exploreGenrePill").popover(isPresented: $genresOpen, arrowEdge: .bottom) { ExploreGenrePicker(model: model) { genresOpen = false } }
            }
            if showsFilters {
                ExplorePill(title: Localized.string("Filters"), active: model.preferences.hideExplicit || model.preferences.playableOnly || model.selection.provider != nil) { filtersOpen = true }
                    .atlas("control.music.exploreFiltersPill").popover(isPresented: $filtersOpen, arrowEdge: .bottom) { ExploreFiltersPopover(model: model) }
            }
        }
    }
}

/// The page's other actions, in one menu.
struct ExploreMoreMenu: View {
    @Bindable var model: ExploreModel
    /// Touch: the round page action instead of the small dots.
    var round = false
    @State private var customizeOpen = false
    @State private var sourcesOpen = false
    var body: some View {
        Menu {
            Button(Localized.string("Customize Discover…")) { customizeOpen = true }.disabled(model.selection.tab != .discover).atlas("control.music.exploreCustomize")
            Button(Localized.string("Preferred regions")) { model.worldwideStartsPreferred = true; model.choose(tab: .worldwide) }.disabled(model.pins.regions.isEmpty).atlas("control.music.exploreMorePreferredRegions")
            Button(Localized.string("Preferred languages")) { model.languagesStartPreferred = true; model.push(.languages) }.disabled(model.pins.languages.isEmpty && model.selection.languages.isEmpty).atlas("control.music.exploreMorePreferredLanguages")
            Button(Localized.string("About the sources…")) { sourcesOpen = true }.atlas("control.music.exploreMoreSources")
            Divider()
            Button(Localized.string("Reset filters")) { model.reset() }.disabled(!model.selection.isCustomised).atlas("control.music.exploreMoreReset")
            Button(Localized.string("Clear pinned regions and languages")) { model.clearPins() }.disabled(model.pins.regions.isEmpty && model.pins.languages.isEmpty).atlas("control.music.exploreMoreClearPins")
        } label: {
            #if os(iOS)
            if round { ExploreRoundIcon(symbol: "line.3.horizontal.decrease") } else { Image(systemName: "ellipsis").foregroundStyle(ColorTokens.textSecondary).frame(width: 28, height: 28) }
            #else
            Image(systemName: "ellipsis").foregroundStyle(ColorTokens.textSecondary).frame(width: 28, height: 28)
            #endif
        }
            .exploreDropdown().accessibilityLabel(Localized.string("More")).atlas("control.music.exploreMore")
            .popover(isPresented: $customizeOpen, arrowEdge: .bottom) { ExploreCustomizePopover(model: model) { customizeOpen = false } }
            .popover(isPresented: $sourcesOpen, arrowEdge: .bottom) { ExploreSourcesPopover(model: model) }
    }
}

/// Which sources are on and what each gives: the kinds of list, how many rows, and whether it follows a language. Read from the capability table, nothing written by hand.
struct ExploreSourcesPopover: View {
    @Bindable var model: ExploreModel
    var body: some View {
        VStack(alignment: .leading, spacing: MusicSpace.sm) {
            Text(Localized.string("About the sources")).font(Typography.bodyMedium)
            ForEach(model.capabilities.capabilities, id: \.providerID) { c in
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: c.name).font(Typography.bodyMedium)
                    Text(verbatim: [c.types.map { ExploreTitles.typeName($0) }.sorted().joined(separator: ", "),
                                    c.servesWorldwide ? Localized.string("Worldwide") : nil,
                                    c.languageCollections.isEmpty ? nil : Localized.string("Lists by language"),
                                    c.providesTrending ? Localized.string("Its own trending") : nil].compactMap { $0 }.joined(separator: " · "))
                        .font(Typography.caption).foregroundStyle(ColorTokens.textSecondary)
                }
            }
            if model.capabilities.capabilities.isEmpty { Text(Localized.string("No music source is switched on")).font(Typography.caption).foregroundStyle(ColorTokens.textSecondary) }
            Text(Localized.string("Each list keeps its own source's ranks. Explore never merges them.")).font(Typography.caption).foregroundStyle(ColorTokens.textTertiary)
        }.padding(MusicSpace.md).musicPanelFrame(width: 340)
    }
}

/// Customize Discover, where it is used: in the header of Discover itself.
struct ExploreCustomizeButton: View {
    @Bindable var model: ExploreModel
    /// Touch: a round page action.
    var round = false
    @State private var open = false
    var body: some View {
        customize
            .popover(isPresented: $open, arrowEdge: .bottom) { ExploreCustomizePopover(model: model) { open = false } }
    }

    @ViewBuilder private var customize: some View {
        #if os(iOS)
        if round {
            Button { open = true } label: { ExploreRoundIcon(symbol: "slider.horizontal.3") }
                .buttonStyle(.plain).accessibilityLabel(Localized.string("Customize Discover")).atlas("control.music.exploreCustomize")
        } else { plain }
        #else
        plain
        #endif
    }

    private var plain: some View {
        Button { open = true } label: { Label(Localized.string("Customize"), systemImage: "slider.horizontal.3") }
            .musicButton(.secondary, size: .compact).accessibilityLabel(Localized.string("Customize Discover")).atlas("control.music.exploreCustomize")
    }
}
