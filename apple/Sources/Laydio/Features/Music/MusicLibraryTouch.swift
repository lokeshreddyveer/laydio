#if os(iOS)
import SwiftUI

// Your Library on iPhone and iPad. The state, the list models, the filters, the sorts, the actions and every destination are the page's own
// (`MusicLibraryPage`); only the composition is touch-made: a large title with round actions, the sections as capsules that scroll when they do not
// fit, one filter field that takes the width, and rows, grids and shelves drawn for touch (`musicTouchLibrary`). A phone column under 700 pt
// (also a narrow iPad window); wider, the same page with room for a fuller table, more grid columns and the facet chips.

extension MusicLibraryPage {
    var touchScreen: some View {
        // The page column stays under the song collection, out of sight and out of reach, holding only its header: a switch from a song tab to
        // Albums or Artists then fills the page that is already there instead of building it from nothing (on the iPhone the switch from the
        // collection took 57 ms median and 212 ms worst when the page was rebuilt, 17 ms when it was kept).
        // The collection, once drawn, stays too, hidden and paused under the page, so the switch back to a song tab reuses its cells instead of
        // making the collection again (16% of the switch time on the simulator went to making it).
        let songs = usesSongCollection
        let keeps = songs || (keepsSongCollection && resolvedSource == .local)
        return ZStack {
            pageScreen
                .opacity(songs ? 0 : 1).allowsHitTesting(!songs).accessibilityHidden(songs).disabled(songs).scrollDisabled(songs)
                .environment(\.musicScrollPaused, songs)
            if keeps {
                collectionScreen
                    .opacity(songs ? 1 : 0).allowsHitTesting(songs).accessibilityHidden(!songs)
                    .environment(\.musicScrollPaused, !songs)
            }
        }
        .onChange(of: songs, initial: true) { _, now in if now { keepsSongCollection = true } }
        .onChange(of: resolvedSource) { _, now in if now != .local { keepsSongCollection = false } }
        // Here, not on its button: the button may sit in a collection cell, and a cell cannot present.
        .sheet(isPresented: $showCombine) { MusicCombineSheet(hub: hub) { showCombine = false } }
    }

    /// The song tabs drawn as rows (Songs, Podcasts, Imported in a list, compact or table view) are one collection of reused cells with the page as its
    /// first cell (`MusicTrackCollection`); every other tab and view is the page column. Songs in the table view keep their own list (`MusicSongsTable`).
    private var usesSongCollection: Bool {
        guard resolvedSource == .local, !(sourceCount == 0 && !(activeTab == .local && localTracks == nil)) else { return false }
        switch activeTab {
        case .songs: return mode == .list || mode == .compact
        case .podcasts: return mode != .grid
        case .local: return mode != .grid && !localFolders
        default: return false
        }
    }

    private var collectionScreen: some View {
        let facts = activeModel
        let spec = MusicTrackCollectionSpec(header: AnyView(collectionHeader(facts)), footer: collectionFooter(facts), memoryKey: scrollKey)
        return MusicOverlayHostView(hub: hub) {
            switch activeTab {
            case .podcasts:
                collectionList(models.podcasts.shown, revision: models.podcasts.revision, owner: "library:podcasts", removable: true,
                               removeLabel: Localized.string("Remove from Liked Songs"), spec: spec)
            case .local:
                collectionList(models.local.shown, revision: models.local.revision, owner: "library:local", removable: false, removeLabel: "", spec: spec)
            default:
                collectionList(models.songs.shown, revision: models.songs.revision, owner: "library:songs", removable: true,
                               removeLabel: Localized.string("Remove from Liked Songs"), spec: spec)
            }
        }
        .laydioSoftTopEdge()
    }

    /// The same list `songList` draws, in the collection.
    private func collectionList(_ tracks: [MusicTrack], revision: Int, owner: String, removable: Bool, removeLabel: String, spec: MusicTrackCollectionSpec) -> some View {
        MusicTrackList(hub: hub, tracks: tracks, listKey: nil, showsTools: false, numbered: true, canSort: false,
                       onRemove: removable ? { picked in removeLiked(picked) } : nil, presorted: true,
                       rowStyle: mode == .compact ? .compact : (mode == .table ? .table : .standard), selecting: $selecting,
                       removeLabel: removeLabel, prefetchOwner: owner, trailingDetail: playDetail, revision: revision, collection: spec)
    }

    /// Everything the page column shows above a song tab's rows.
    private func collectionHeader(_ facts: ModelFacts) -> some View {
        VStack(alignment: .leading, spacing: MusicSpace.md) {
            touchHeader
            if showsSetupCard { MusicSetupCard(open: { MusicChromeState.shared.setupOpen = true }, dismiss: { setupCardDismissed = true }) }
            if let note { Text(verbatim: note).font(.footnote).foregroundStyle(ColorTokens.textSecondary) }
            if sources.count > 1, !standalone { sourceSwitcher }
            if !standalone {
                touchSections
            }
            touchControls(facts)
        }
        .padding(.bottom, MusicSpace.md)
    }

    /// What the page column shows in place of rows: the skeleton while the tab gets ready, the empty filter result. Nil while there are rows.
    private func collectionFooter(_ facts: ModelFacts) -> AnyView? {
        if !facts.ready { return AnyView(MusicLibrarySkeleton(mode: mode)) }
        if facts.shown == 0 {
            return AnyView(MusicEmptyState(glyph: .emptySearch, title: Localized.string("Nothing matches"), message: Localized.string("No items in this tab match the filter."),
                                           actionTitle: Localized.string("Clear filters")) { filter = MusicLibraryFilterState(); facetSel = MusicFacetSelection(); folderSel = nil }
                .frame(minHeight: MusicSpace.huge * 5))
        }
        return nil
    }

    private var pageScreen: some View {
        MusicOverlayHostView(hub: hub) {
            MusicPageColumn(spacing: MusicSpace.md, memoryKey: scrollKey) {
                touchHeader
                if showsSetupCard { MusicSetupCard(open: { MusicChromeState.shared.setupOpen = true }, dismiss: { setupCardDismissed = true }) }
                if let note { Text(verbatim: note).font(.footnote).foregroundStyle(ColorTokens.textSecondary) }
                if sources.count > 1, !standalone { sourceSwitcher }
                if resolvedSource == .local {
                    if !standalone {
                        touchSections
                    }
                    // Under the song collection the page holds no tab content: the collection draws the rows.
                    if !usesSongCollection { touchControlsAndContent }
                } else {
                    MusicAccountLibraryTab(hub: hub, source: resolvedSource)
                }
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .laydioSoftTopEdge()
    }

    // MARK: header

    private var touchHeader: some View {
        // The title and the round actions share one row; the line about the library sits under both with the whole width, so it never wraps beside the buttons.
        // At the accessibility text sizes the actions go under the title.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: MusicSpace.sm))
                                                  : AnyLayout(HStackLayout(alignment: .center, spacing: MusicSpace.sm))
        return VStack(alignment: .leading, spacing: 4) {
            if standalone {
                Button { standalone = false } label: {
                    Label(Localized.string("Your library"), systemImage: "chevron.left").font(.system(.subheadline, weight: .semibold))
                        .frame(minHeight: MusicTokens.hitTarget, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(accent).accessibilityLabel("Back to your library").atlas("control.music.libraryPageBack")
            }
            layout {
                Text(verbatim: standalone ? activeTab.title : Localized.string("Your library"))
                    .font(layoutClass >= .medium ? .system(size: 40, weight: .heavy).width(.condensed) : Typography.pageTitle)
                    .foregroundStyle(ColorTokens.textPrimary).lineLimit(typeSize.isAccessibilitySize ? 2 : 1).minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                HStack(spacing: MusicSpace.xs) {
                    if resolvedSource == .local {
                        Button { showCombine = true } label: { ExploreRoundIcon(symbol: "slider.horizontal.3") }
                            .buttonStyle(.plain).accessibilityLabel(Localized.string("Find songs by combining people, language and decade")).atlas("control.music.libraryCombine")
                        if !standalone {
                            Button { hub.nav.select(.downloads) } label: { ExploreRoundIcon(symbol: "arrow.down.circle") }
                                .buttonStyle(.plain).accessibilityLabel("Open Downloads").atlas("control.music.libraryDownloads")
                        }
                    }
                    LaydioSearchButton(hub: hub, inPage: true)
                    touchMoreMenu
                }
            }
            Text(verbatim: countText).font(.footnote).foregroundStyle(ColorTokens.textSecondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// One "More" button: the library's own actions first, then the app's places (the same places menu every other tab shows), so the header never
    /// carries two round "…" buttons that look alike.
    private var touchMoreMenu: some View {
        Menu {
            if resolvedSource == .local {
                Section {
                    Button("New playlist…", systemImage: "plus") { newName = ""; creating = true }.atlas("control.music.libraryNewPlaylist")
                    Button("Import playlists and likes…", systemImage: "arrow.down.doc") { showImport = true }.atlas("control.music.import")
                    Button("Export backup…", systemImage: "square.and.arrow.up") {
                        backupDoc = MusicBackupDocument(data: hub.library.exportJSON()); exporting = true
                    }.atlas("control.music.yourLibraryExportABackupOfYourMusic")
                    Button("Import backup…", systemImage: "square.and.arrow.down") { importing = true }.atlas("control.music.yourLibraryImportABackupOfYourMusic")
                    Button("Never Play List", systemImage: "nosign") { hub.open(.blacklist) }.atlas("control.music.yourLibraryOpenTheListOfSongsAnd")
                }
            }
            Section { LaydioPlacesMenuItems(hub: hub) }
        } label: {
            ExploreRoundIcon(symbol: "ellipsis")
        }
        .menuIndicator(.hidden)
        .accessibilityLabel(Localized.string("More")).atlas("control.music.libraryMore")
    }

    /// The sections as capsules across the full width; they scroll sideways into the page margins when they do not fit, never cut off at the margin.
    private var touchSections: some View {
        ExploreTouchSegments(items: tabs, selection: activeTab, title: { $0.title }, select: { switchTab($0) }, atlasID: "control.music.libraryTab")
            .scrollClipDisabled()
            .accessibilityElement(children: .contain).accessibilityLabel("Library sections")
    }

    // MARK: controls and content

    @ViewBuilder var touchControlsAndContent: some View {
        let facts = activeModel
        if sourceCount == 0 && !(activeTab == .local && localTracks == nil) {
            MusicLibraryEmptyView(tab: activeTab, perform: perform).padding(.top, MusicSpace.md)
        } else if activeTab == .overview {
            tabContent
        } else {
            touchControls(facts)
            if !facts.ready { MusicLibrarySkeleton(mode: mode) }
            else if facts.shown == 0 {
                MusicEmptyState(glyph: .emptySearch, title: Localized.string("Nothing matches"), message: Localized.string("No items in this tab match the filter."),
                                actionTitle: Localized.string("Clear filters")) { filter = MusicLibraryFilterState(); facetSel = MusicFacetSelection(); folderSel = nil }
                    .frame(minHeight: MusicSpace.huge * 5)
            } else { tabContent }
        }
    }

    /// The filter takes the width with the sort and view menus beside it; the views of the tab, its folders and tools, the facets (menus on a phone,
    /// chips with counts on an iPad), what is filtered, and the actions on the songs shown follow, each on one line.
    @ViewBuilder private func touchControls(_ facts: ModelFacts) -> some View {
        VStack(alignment: .leading, spacing: MusicSpace.sm) {
            if touchFilterOpen || !filter.query.isEmpty {
                MusicLibraryTouchFilterField(text: $filter.query, autofocus: touchFilterOpen && filter.query.isEmpty) { touchFilterOpen = false }
                    .transition(.opacity)
            }
            scopeRow
            if activeTab == .playlists {
                MusicLibraryPlaylistFolderBar(hub: hub, selected: $folderSel)
                MusicLibraryPlaylistToolsBar(hub: hub)
            }
            if !(activeTab == .local && localFolders) {
                MusicLibraryFacetRows(facets: facets, selection: $facetSel, narrow: layoutClass == .compact)
            }
            MusicLibraryChips(tab: activeTab, filter: $filter, sort: sort, reversed: reversed, hub: hub, onResetSort: { setSort(activeTab.defaultSort, false) }, hidesScope: true)
            // One row: the actions on the songs shown on the left (full labels, scrolling sideways on a narrow phone, never truncated), and on the right the
            // filter and shortcuts menu with the view and sort menus.
            HStack(spacing: MusicSpace.xs) {
                if activeTab.holdsSongs || activeTab == .playlists || activeTab == .local {
                    ScrollView(.horizontal) { actions(songsShown).fixedSize(horizontal: true, vertical: false) }
                        .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize, axes: .horizontal).scrollClipDisabled()
                } else {
                    Spacer(minLength: 0)
                }
                touchFilterMenu
                MusicLibraryViewControls(tab: activeTab, mode: mode, sort: sort, reversed: reversed, onMode: setMode, onSort: setSort)
            }
        }
        .animation(.easeOut(duration: 0.18), value: touchFilterOpen)
    }

    /// Filter this tab, and the Library's shortcuts (they used to be a row of their own).
    private var touchFilterMenu: some View {
        let active = !filter.query.isEmpty
        return Menu {
            Button(touchFilterOpen ? Localized.string("Hide filter") : Localized.string("Filter this tab"), systemImage: "line.3.horizontal.decrease") { touchFilterOpen.toggle() }
                .atlas("control.music.libraryFilterToggle")
            if resolvedSource == .local, !standalone {
                Divider()
                ForEach(MusicLibraryQuickLink.allCases.filter { $0 != .favorites }) { l in
                    Button(l.title, systemImage: l.symbol) { quickLink(l) }.atlas("control.music.libraryQuickLink")
                }
            }
        } label: {
            Image(systemName: active ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle").font(MusicTokens.iconMedium)
                .foregroundStyle(active ? accent : ColorTokens.textSecondary)
                .frame(width: MusicTokens.hitTarget, height: MusicTokens.hitTarget).contentShape(Rectangle())
        }
        .laydioBorderlessMenu().menuIndicator(.hidden).fixedSize()
        .accessibilityLabel(Localized.string("Filter and shortcuts")).atlas("control.music.libraryFilterMenu")
    }
}


// MARK: - filter field

/// The tab's own filter as a touch field: it takes the width, searches as you type, Return or Search closes the keyboard, Escape on a hardware
/// keyboard clears the text and then leaves the field. It filters only the tab on screen (the Library's own rule), never a wider search.
struct MusicLibraryTouchFilterField: View {
    @Binding var text: String
    /// Opens with the keyboard up (the person asked for the filter).
    var autofocus = false
    /// Closes the field (the touch page shows it only when asked for).
    var onClose: (() -> Void)?
    @FocusState private var focused: Bool
    @Environment(\.laydioAccent) private var accent

    var body: some View {
        HStack(spacing: MusicSpace.xs) {
            Image(systemName: "line.3.horizontal.decrease").font(.subheadline).foregroundStyle(ColorTokens.textTertiary).accessibilityHidden(true)
            TextField(Localized.string("Filter this tab"), text: $text)
                .font(.body).focused($focused)
                .submitLabel(.search).onSubmit { focused = false }
                .autocorrectionDisabled().textInputAutocapitalization(.never)
                .accessibilityLabel("Filter this tab").atlas("control.music.libraryFilter")
            if !text.isEmpty || onClose != nil {
                Button { text = ""; onClose?() } label: {
                    Image(systemName: "xmark.circle.fill").font(.body).frame(width: MusicTokens.hitTarget, height: MusicTokens.hitTarget).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(ColorTokens.textSecondary).accessibilityLabel("Clear filter").atlas("control.music.libraryFilterClear")
            }
        }
        .padding(.leading, MusicSpace.sm).padding(.trailing, text.isEmpty && onClose == nil ? MusicSpace.sm : 0)
        .onAppear { if autofocus { focused = true } }
        .frame(maxWidth: .infinity, minHeight: MusicTokens.hitTarget)
        .background(ColorTokens.elevated, in: LaydioCapsule())
        .overlay(LaydioCapsule().strokeBorder(focused ? accent.opacity(0.7) : .clear, lineWidth: 1.5))
        .onKeyPress(.escape) {
            if !text.isEmpty { text = "" } else { focused = false }
            return .handled
        }
    }
}

// MARK: - rows

private struct MusicRowNumberDigitsKey: EnvironmentKey { static let defaultValue = 2 }
extension EnvironmentValues {
    /// How many digits the largest row number of the list has: the number column is that wide on every row, so titles stay in one line.
    var musicRowNumberDigits: Int { get { self[MusicRowNumberDigitsKey.self] } set { self[MusicRowNumberDigitsKey.self] = newValue } }
}

/// The width of a touch list's number column: room for the list's largest number at the current text size, never narrower than two digits.
/// (A fixed 28 pt wrapped every number from 100 on to two lines.)
struct MusicRowNumberWidth {
    static func width(digits: Int, digit: CGFloat) -> CGFloat { max(28, (digit * CGFloat(max(2, digits))).rounded(.up) + 2) }
}

/// A touch row's press: the row darkens a little under the finger; nothing moves.
struct MusicTouchRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? ColorTokens.elevated : Color.clear)
    }
}

/// One song in the touch Library. List: cover, title, artists and length. Compact: number, title over artists, length. Table: number and a small cover,
/// title over artist and album on a phone; on an iPad at the standard text sizes, title, artist, album and length in columns under a heading.
/// The row is a button (Return, Space and Full Keyboard Access reach it); like and the song menu sit beside it; the long press opens the same menu.
/// While picking songs the row picks instead of playing.
struct MusicTouchTrackRow: View {
    let track: MusicTrack
    let index: Int
    let numbered: Bool
    let queue: [MusicTrack]
    let hub: MusicHub
    let style: MusicTrackRowStyle
    var options = MusicRowOptions()
    var hostRemove: (label: String, action: () -> Void)?
    var fromPlaylist: UUID?
    @Environment(\.laydioAccent) private var accent
    @Environment(\.musicLayoutClass) private var cls
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var listArt: CGFloat = 44
    @ScaledMetric(relativeTo: .body) private var tableArt: CGFloat = 36
    /// One digit of the number column's font (subheadline, monospaced digits) at the current text size.
    @ScaledMetric(relativeTo: .subheadline) private var digit: CGFloat = 9
    @Environment(\.musicRowNumberDigits) private var digits
    private var numberWidth: CGFloat { MusicRowNumberWidth.width(digits: digits, digit: digit) }

    private var isCurrent: Bool { hub.player.current?.uid == track.uid }
    private var liked: Bool { hub.library.isLiked(track) }
    private var failure: String? { hub.player.failureReason(for: track.uid) }
    private var blocked: Bool { hub.library.isBlacklisted(track) }
    private var inPlaylists: [String] {
        let names = MusicMembershipCache.shared.names(for: track.uid, in: hub.library)
        guard let own = fromPlaylist.flatMap({ hub.library.playlist(id: $0)?.name }) else { return names }
        return names.filter { $0 != own }
    }
    /// The iPad table: columns, when the width and the text size leave room for them.
    private var columns: Bool { style == .table && cls >= .medium && !typeSize.isAccessibilitySize }
    /// The row's text, worked out once per build and shared by the lines, the columns and the spoken label (each asked for it again before, and
    /// text work was most of what building a row cost). Read fresh on every build, so a renamed song or a native name that arrives shows at once.
    private struct Words {
        let title: String
        let artists: String
        let length: String?
        let playlists: [String]
    }
    private func words() -> Words {
        Words(title: MusicDisplayTitle.display(for: track)?.title ?? track.shownTitle, artists: track.displayArtistLine,
              length: MusicTrackCells.durationText(ms: track.durationMs, columnShown: true), playlists: inPlaylists)
    }
    private var art: CGFloat { style == .table ? min(tableArt, 56) : min(listArt, 64) }
    private var showsArt: Bool { style != .compact }

    var body: some View {
        #if DEBUG
        let _ = MusicBodyCounter.tick("TouchTrackRow")
        #endif
        let w = words()
        HStack(spacing: 0) {
            Button(action: activate) { content(w).contentShape(Rectangle()) }
                .buttonStyle(MusicTouchRowButtonStyle())
                .accessibilityLabel(Text(verbatim: spoken(w)))
                .accessibilityHint(options.selecting ? Localized.string("Selects this song") : Localized.string("Plays this song"))
                .accessibilityAddTraits(options.isSelected ? .isSelected : [])
                .atlas("control.music.libraryRow")
            if !options.selecting {
                if failure != nil {
                    Button { hub.chooseAudioSource(for: track) } label: {
                        Image(systemName: "exclamationmark.triangle.fill").font(.subheadline).foregroundStyle(ColorTokens.danger)
                            .frame(width: MusicTokens.hitTarget, height: MusicTokens.hitTarget).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Find another version of this song").atlas("control.music.playlistFindAnotherVersion")
                }
                // The tick comes from the tap itself: tied to the liked state, a reused row would tick whenever it took a song liked differently.
                Button { MusicEntityActions.toggleLike(track, hub: hub); UISelectionFeedbackGenerator().selectionChanged() } label: {
                    Image(systemName: liked ? "heart.fill" : "heart").font(.body).foregroundStyle(liked ? accent : ColorTokens.textTertiary)
                        .frame(width: MusicTokens.hitTarget, height: MusicTokens.hitTarget).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(liked ? Localized.string("Unlike") : Localized.string("Like"))
                .atlas("control.music.sharedPartsMusictrackrowbodyButton")
                Menu { MusicTrackMenuContent(track: track, hub: hub, hostRemove: hostRemove, fromPlaylist: fromPlaylist) } label: {
                    Image(systemName: "ellipsis").font(.body).foregroundStyle(ColorTokens.textSecondary)
                        .frame(width: MusicTokens.hitTarget, height: MusicTokens.hitTarget).contentShape(Rectangle())
                }
                .menuIndicator(.hidden).accessibilityLabel(Localized.string("More actions for %@", track.shownTitle)).atlas("control.music.sharedPartsMoreActionsFor")
            }
        }
        .padding(.trailing, -MusicSpace.xs)
        .overlay(alignment: .bottom) {
            Rectangle().fill(ColorTokens.line).frame(height: 0.5).padding(.leading, separatorInset).accessibilityHidden(true)
        }
        .opacity(blocked ? 0.45 : 1)
        .onAppear { options.onAppear?() }
        .onDisappear { options.onDisappear?() }
        .contextMenu { MusicTrackMenuContent(track: track, hub: hub, hostRemove: hostRemove, fromPlaylist: fromPlaylist) }
        .onDrag { MusicEntity.track(track).dragProvider() }
    }

    /// The hairline starts where the text starts, as a native list's does.
    private var separatorInset: CGFloat {
        var x: CGFloat = 0
        if options.selecting { x += MusicTokens.hitTarget }
        if numbered && (style != .standard) { x += numberWidth + MusicSpace.sm }
        if showsArt { x += art + MusicSpace.sm }
        return x
    }

    private func content(_ w: Words) -> some View {
        HStack(spacing: MusicSpace.sm) {
            if options.selecting {
                Image(systemName: options.isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3).foregroundStyle(options.isSelected ? accent : ColorTokens.textTertiary)
                    .frame(width: MusicTokens.hitTarget - MusicSpace.sm).accessibilityHidden(true)
            }
            if numbered && style != .standard { number }
            if showsArt { cover }
            if columns {
                titleLine(w).frame(maxWidth: .infinity, alignment: .leading).layoutPriority(1)
                Text(verbatim: w.artists).font(.subheadline).foregroundStyle(ColorTokens.textSecondary).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(verbatim: track.album?.title ?? "").font(.subheadline).foregroundStyle(ColorTokens.textSecondary).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                trailingText(w)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    titleLine(w)
                    Text(verbatim: secondLine(w)).font(.footnote).foregroundStyle(ColorTokens.textSecondary).lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                trailingText(w)
            }
        }
        .padding(.vertical, style == .compact ? 6 : 7)
        .frame(minHeight: style == .compact ? 48 : (style == .table ? 52 : 58))
    }

    private var number: some View {
        ZStack {
            if isCurrent { MusicCurrentRowGlyph(isPlaying: hub.player.isPlaying) }
            else { Text(verbatim: String(index + 1)).font(.system(.subheadline, weight: .medium)).monospacedDigit().foregroundStyle(ColorTokens.textTertiary) }
        }
        .lineLimit(1)
        .frame(width: numberWidth, alignment: .trailing)
    }

    private var cover: some View {
        MusicArtwork(track: track, size: art, corner: MusicCorner.control)
            .overlay {
                if isCurrent && (!numbered || style == .standard) {
                    RoundedRectangle(cornerRadius: MusicCorner.control, style: .continuous).fill(MusicTokens.scrim)
                    MusicCurrentRowGlyph(isPlaying: hub.player.isPlaying)
                }
            }
    }

    private func titleLine(_ w: Words) -> some View {
        HStack(spacing: 5) {
            Text(verbatim: w.title).font(.system(.body, weight: isCurrent ? .semibold : .medium))
                .foregroundStyle(isCurrent ? accent : ColorTokens.textPrimary).lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
            if track.explicit {
                Image(systemName: "e.square.fill").font(.caption).foregroundStyle(ColorTokens.textTertiary).accessibilityLabel("Explicit")
            }
            if hub.downloads.isSaved(track.uid) {
                Image(systemName: "arrow.down.circle.fill").font(.caption).foregroundStyle(ColorTokens.textTertiary).accessibilityLabel("Downloaded")
            }
            if !w.playlists.isEmpty {
                Image(systemName: "music.note.list").font(.caption).foregroundStyle(ColorTokens.textTertiary)
                    .accessibilityLabel(Localized.plural(w.playlists.count, one: "In %@ of your playlists", other: "In %@ of your playlists"))
            }
        }
    }

    /// Under the title: the artists, the album in a phone table, and the length where no column shows it.
    private func secondLine(_ w: Words) -> String {
        var parts = [w.artists]
        if style == .table, let album = track.album?.title, !album.isEmpty { parts.append(album) }
        if style == .standard, let length = w.length { parts.append(length) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    @ViewBuilder private func trailingText(_ w: Words) -> some View {
        if let detail = options.trailingDetail {
            Text(verbatim: detail).font(.footnote).monospacedDigit().foregroundStyle(ColorTokens.textTertiary).lineLimit(1).fixedSize()
        }
        if style != .standard, let length = w.length {
            Text(verbatim: length).font(.footnote).monospacedDigit().foregroundStyle(ColorTokens.textTertiary).lineLimit(1).fixedSize()
        }
    }

    private func spoken(_ w: Words) -> String {
        var parts = [w.title, w.artists]
        if style == .table, let album = track.album?.title, !album.isEmpty { parts.append(album) }
        if let length = w.length { parts.append(length) }
        if isCurrent { parts.append(Localized.string(hub.player.isPlaying ? "Now playing" : "Paused")) }
        if let failure { parts.append(failure) }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private func activate() {
        if options.selecting, options.handleClick?(track, .plain) == true { return }
        if let i = queue.firstIndex(where: { $0.uid == track.uid }) { hub.play(queue, at: i) } else { hub.play([track], at: 0) }
    }
}

/// The column titles over an iPad song table; it draws nothing on a phone or at the accessibility text sizes, where the rows carry their details under the title.
struct MusicTouchTableHeader: View {
    let numbered: Bool
    @Environment(\.musicLayoutClass) private var cls
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var tableArt: CGFloat = 36
    @ScaledMetric(relativeTo: .subheadline) private var digit: CGFloat = 9
    @Environment(\.musicRowNumberDigits) private var digits

    var body: some View {
        if cls >= .medium && !typeSize.isAccessibilitySize {
            HStack(spacing: MusicSpace.sm) {
                if numbered { Text(verbatim: "#").frame(width: MusicRowNumberWidth.width(digits: digits, digit: digit), alignment: .trailing) }
                Color.clear.frame(width: min(tableArt, 56), height: 1)
                Text("Title").frame(maxWidth: .infinity, alignment: .leading).layoutPriority(1)
                Text("Artist").frame(maxWidth: .infinity, alignment: .leading)
                Text("Album").frame(maxWidth: .infinity, alignment: .leading)
                Text("Length").frame(width: 44, alignment: .trailing)
                Color.clear.frame(width: MusicTokens.hitTarget * 2 - MusicSpace.xs, height: 1)
            }
            .font(.system(.footnote, weight: .semibold)).foregroundStyle(ColorTokens.textTertiary)
            .padding(.bottom, MusicSpace.xxs)
            .overlay(alignment: .bottom) { Rectangle().fill(ColorTokens.line).frame(height: 0.5) }
            .accessibilityHidden(true)
        }
    }
}

/// An album, artist or playlist as a touch row: the cover (round for a person, the playlist's mosaic), the name over its line, and the count. The row is a
/// button; the long press offers Play, Shuffle, Add to Queue, Pin and the row's removal, as on the Mac.
struct MusicLibraryTouchEntityRow: View {
    let title: String
    var subtitle: String
    var trailing: String
    let thumbs: [MusicThumbnail]
    var round: Bool
    var compact: Bool
    var entity: MusicEntity?
    var members: [[MusicThumbnail]]?
    let hub: MusicHub
    var remove: (label: String, action: () -> Void)?
    let action: () -> Void
    @ScaledMetric(relativeTo: .body) private var full: CGFloat = 56
    @ScaledMetric(relativeTo: .body) private var small: CGFloat = 40
    @Environment(\.dynamicTypeSize) private var typeSize

    private var cover: CGFloat { min(compact ? small : full, 80) }

    var body: some View {
        #if DEBUG
        let _ = MusicBodyCounter.tick("TouchEntityRow")
        #endif
        Button(action: action) {
            HStack(spacing: MusicSpace.sm) {
                if let members {
                    MusicPlaylistCoverArt(members: members, name: title, size: cover, corner: MusicCorner.control)
                } else {
                    MusicArtwork(thumbs, size: cover, corner: round ? cover / 2 : MusicCorner.control,
                                 subject: entity.map { MusicArtworkSubject.derive($0) } ?? (round ? MusicArtworkSubject.personNamed(title) : nil))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title).font(.system(.body, weight: .medium)).foregroundStyle(ColorTokens.textPrimary).lineLimit(typeSize.isAccessibilitySize ? 3 : (compact ? 1 : 2))
                    if !compact || !subtitle.isEmpty {
                        if !subtitle.isEmpty { Text(verbatim: subtitle).font(.footnote).foregroundStyle(ColorTokens.textSecondary).lineLimit(typeSize.isAccessibilitySize ? 2 : 1) }
                    }
                    // At the accessibility sizes the detail (year, what is saved) reads under the title instead of taking the row's width beside it.
                    if typeSize.isAccessibilitySize, !trailing.isEmpty {
                        Text(verbatim: trailing).font(.footnote).monospacedDigit().foregroundStyle(ColorTokens.textTertiary).lineLimit(2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !trailing.isEmpty, !typeSize.isAccessibilitySize {
                    Text(verbatim: trailing).font(.footnote).monospacedDigit().foregroundStyle(ColorTokens.textTertiary).lineLimit(1).fixedSize()
                }
                Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(ColorTokens.textTertiary).accessibilityHidden(true)
            }
            .padding(.vertical, compact ? 5 : 7)
            .frame(minHeight: compact ? 50 : 70)
            .contentShape(Rectangle())
        }
        .buttonStyle(MusicTouchRowButtonStyle())
        .overlay(alignment: .bottom) { Rectangle().fill(ColorTokens.line).frame(height: 0.5).padding(.leading, cover + MusicSpace.sm).accessibilityHidden(true) }
        .contextMenu {
            if let entity {
                Button("Play", systemImage: "play.fill") { Task { await MusicEntityActions.play(entity, hub: hub) } }.atlas("control.music.libraryEntityPlay")
                Button("Shuffle", systemImage: "shuffle") { Task { await MusicEntityActions.play(entity, shuffle: true, hub: hub) } }.atlas("control.music.libraryEntityShuffle")
                Button("Add to Queue", systemImage: "text.badge.plus") { Task { await MusicEntityActions.addToQueue(entity, hub: hub) } }.atlas("control.music.libraryEntityQueue")
            }
            if let entity, let t = MusicLibraryPins.target(entity) {
                let on = hub.library.isPinned(t.kind, t.key)
                Button(on ? Localized.string("Unpin from Your Library") : Localized.string("Pin to Your Library"), systemImage: on ? "pin.slash" : "pin") { hub.library.togglePin(t.kind, t.key) }.atlas("control.music.libraryPin")
            }
            if let remove {
                Divider()
                Button(remove.label, systemImage: "trash", role: .destructive, action: remove.action).atlas("control.music.historyRemove")
            }
        }
        .musicDrag(entity)
        .accessibilityLabel(Text(verbatim: [title, subtitle, trailing].filter { !$0.isEmpty }.joined(separator: ", ")))
        .atlasCovers("control.music.libraryRow")
    }
}

// MARK: - overview pieces

/// What marks a song on an overview shelf: kept for offline listening, or brought in from the person's own files.
enum MusicLibrarySongBadge {
    case downloaded, imported
    var symbol: String { self == .downloaded ? "arrow.down.circle.fill" : "folder.fill" }
    var spoken: String { self == .downloaded ? Localized.string("Downloaded") : Localized.string("Imported") }
}

/// A pinned item as a small tile: the cover (round for a person), its name under it. Pinned things are reached often, so many fit on one line.
struct MusicLibraryPinnedTile: View {
    let entity: MusicEntity
    let hub: MusicHub
    @ScaledMetric(relativeTo: .footnote) private var side: CGFloat = 76

    private var round: Bool { if case .artist = entity { true } else { false } }
    private var thumbs: [MusicThumbnail] {
        switch entity {
        case .album(let a): a.thumbnails
        case .artist(let a): MusicArtistPortrait.portraits(a.thumbnails)
        case .playlist(let p): p.thumbnails
        case .track(let t): t.thumbnails
        }
    }

    var body: some View {
        let s = min(side, 112)
        Button { MusicEntityActions.open(entity, hub: hub) } label: {
            VStack(spacing: MusicSpace.xs) {
                MusicArtwork(thumbs, size: s, corner: round ? s / 2 : MusicCorner.card, subject: .derive(entity))
                Text(verbatim: entity.title).font(.system(.footnote, weight: .medium)).foregroundStyle(ColorTokens.textPrimary)
                    .lineLimit(2).multilineTextAlignment(.center).frame(width: s + 8)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { MusicCardMenu(entity: entity, hub: hub, play: nil) }
        .musicDrag(entity)
        .accessibilityLabel(Text(verbatim: entity.title)).atlas("control.music.libraryPinnedTile")
    }
}

/// Songs on an overview shelf: readable rows in columns of four that page sideways (a phone shows one column and the edge of the next).
struct MusicLibraryTouchSongPages: View {
    let tracks: [MusicTrack]
    let hub: MusicHub
    var badge: MusicLibrarySongBadge?
    let play: (Int) -> Void
    @Environment(\.musicLayoutClass) private var cls

    var body: some View {
        let metrics = MusicHomeTouchMetrics(cls: cls)
        let columns = stride(from: 0, to: tracks.count, by: 4).map { Array(tracks.indices[$0..<min($0 + 4, tracks.count)]) }
        MusicHomeTouchRail(spacing: metrics.shelfSpacing) {
            ForEach(columns, id: \.first) { column in
                VStack(spacing: 0) {
                    ForEach(column, id: \.self) { i in
                        MusicHomeTouchTrackRow(track: tracks[i], hub: hub, showsLike: badge == nil) { play(i) }
                            .overlay(alignment: .topLeading) {
                                if let badge {
                                    Image(systemName: badge.symbol).font(.caption2.weight(.bold)).foregroundStyle(ColorTokens.textPrimary)
                                        .padding(3).background(ColorTokens.elevated, in: Circle())
                                        .offset(x: -4, y: 4).accessibilityLabel(badge.spoken)
                                }
                            }
                        if i != column.last { LaydioDivider().overlay(ColorTokens.line).padding(.leading, 60) }
                    }
                    Spacer(minLength: 0)
                }
                .containerRelativeFrame(.horizontal, count: metrics.trackColumnSpan.count, span: metrics.trackColumnSpan.span, spacing: metrics.shelfSpacing)
            }
        }
    }
}
#endif
