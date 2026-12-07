#if os(iOS)
import SwiftUI

/// Laydio on iPhone and iPad: a mobile composition of the same pages, routes and actions as the Mac (research: reports/Native iOS music app design.md).
/// - Five tabs (Listen Now, Explore, Radio, Podcasts, Library) in the system tab bar (Liquid Glass on iOS 26). No sidebar.
/// - Search is not a tab: every screen carries a magnifying glass at the top right that opens it, with Back to where you were.
/// - Downloads, Devices, Listen Together and Settings are reached from the top-right menu, not a hidden More tab.
/// - A mini player in the tab bar's bottom accessory (iOS 26; above the tabs before that), swipe to skip, tap to open Now Playing.
/// - Now Playing is a full-screen cover zoomed from the mini player's artwork, swiped down to close.
/// Navigation state stays Music's own (`hub.nav`), so a link, a search result or Back lands exactly where it does on the Mac.
struct LaydioTouchShell<Page: View>: View {
    @Bindable var hub: MusicHub
    let back: () -> Void
    let backTitle: String
    /// The current tab's page. Only the current tab holds one: keeping every visited tab's page built showed no measurable gain on tab switches (interleaved runs) while costing
    /// memory and live updates in hidden pages; scroll places and the pages' models already survive a switch.
    @ViewBuilder let page: () -> Page

    /// The places that are tabs. Everything else opens from the menu inside the current tab.
    static var tabs: [MusicSection] { [.home, .explore, .radio, .podcasts, .library] }
    @State private var tab: MusicSection = .home
    /// How far the page has been dragged to the right from the leading edge (the interactive Back).
    @State private var backDrag: CGFloat = 0
    @Namespace private var playerZoom
    private var podcasts: PodcastsHub { .shared }
    private var radio: LiveRadioHub { .shared }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The one accent in force here (the theme's, or the artwork's or palette's where Music has replaced it). The tab bar, the back buttons and every control below take this one colour.
    @Environment(\.laydioAccent) private var accent

    var body: some View {
        TabView(selection: Binding(get: { tab }, set: { select($0) })) {
            ForEach(Self.tabs) { s in
                Tab(s.title, systemImage: s.symbol, value: s) { stack(for: s) }
            }
        }
        .tint(accent)
        .modifier(LaydioTabBarBehaviour())
        .modifier(LaydioMiniPlayerPlacement(hub: hub, zoom: playerZoom))
        // Now Playing grows out of the mini player's artwork (the system zoom: interactive, and swipe down to close) and is one more view of the one player.
        .fullScreenCover(isPresented: Binding(get: { hub.expandedPlayer && hub.player.current != nil }, set: { hub.expandedPlayer = $0 })) {
            LaydioNowPlayingScreen(hub: hub)
                .navigationTransition(.zoom(sourceID: LaydioMiniPlayer.artworkID, in: playerZoom))
        }
        // The podcast and live screens: their own compositions, opened from their own mini players.
        .fullScreenCover(isPresented: Binding(get: { podcasts.player.panelOpen && podcasts.player.current != nil }, set: { podcasts.player.panelOpen = $0 })) {
            LaydioPodcastNowPlayingScreen(podcasts: podcasts)
                .navigationTransition(.zoom(sourceID: LaydioPodcastMiniPlayer.artworkID, in: playerZoom))
        }
        .fullScreenCover(isPresented: Binding(get: { radio.expanded && radio.player.station != nil }, set: { radio.expanded = $0 })) {
            LaydioLiveNowPlayingScreen(radio: radio)
                .navigationTransition(.zoom(sourceID: LaydioLiveMiniPlayer.artworkID, in: playerZoom))
        }
        .onChange(of: hub.nav.section, initial: true) { _, s in if Self.tabs.contains(s) { tab = s } }
    }

    private func select(_ s: MusicSection) {
        // Tapping Podcasts again while inside it goes back to its landing page, as every tab does.
        if s == tab, s == .podcasts, podcastsDepth { podcasts.select(.discover); return }
        if s == tab, hub.nav.section == s, !hub.nav.canGoBack { return }
        tab = s
        if s == .library { hub.openLibrary() } else { hub.nav.select(s) }
    }

    /// The tab's page in a native stack: the live Music page while this tab is current, inline Back for nested pages and the places menu.
    @ViewBuilder private func stack(for s: MusicSection) -> some View {
        NavigationStack {
            GeometryReader { g in
                tabContent(s)
                .environment(\.musicLayoutClass, MusicLayoutClass.resolve(width: g.size.width))
            }
        }
    }

    @ViewBuilder private func tabContent(_ s: MusicSection) -> some View {
                Group {
                    if s == tab { page() } else { Color.clear }
                }
                // A page that opens slides in from the trailing edge, one reached with Back from the leading edge (a fade with Reduce Motion).
                .animation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.32), value: s == tab ? hub.nav.top : nil)
                .animation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.32), value: s == tab && s == .podcasts ? podcasts.nav : PodcastsNav())
                .offset(x: s == tab ? backDrag : 0)
                .opacity(s == tab ? 1 - min(0.35, backDrag / 900) : 1)
                .overlay(alignment: .leading) { if s == tab, showsBack { edgeSwipe } }
                .environment(\.musicBottomReserve, 0)
                .scrollDismissesKeyboard(.interactively)
                // Every field in Laydio takes names (songs, artists, albums, shows): never autocorrected or auto-capitalised.
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            .background { ThemeBackdrop().ignoresSafeArea() }
            // Listen Now and Explore are full-height pages: their own header carries the places menu, so no empty bar sits above them. Nested pages keep the bar for Back.
            .toolbar(ownsHeader(s) ? .hidden : .automatic, for: .navigationBar)
            .toolbar {
                if s == tab, showsBack {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(action: goBack) { Image(systemName: "chevron.backward").font(.body.weight(.semibold)) }
                            .accessibilityLabel(Localized.string("Back"))
                    }
                    .laydioPlainBarItem()
                }
                if hub.nav.section != .search {
                    ToolbarItem(placement: .topBarTrailing) { LaydioSearchButton(hub: hub) }
                        .laydioPlainBarItem()
                }
                ToolbarItem(placement: .topBarTrailing) { placesMenu }
                    .laydioPlainBarItem()
            }
            .navigationBarTitleDisplayMode(.inline)
            .laydioClearTopBar()
    }

    /// Back by swiping in from the leading edge, as on every iPhone page. A thin strip, so the page's own controls keep their touches.
    private var edgeSwipe: some View {
        // The page follows the finger from the leading edge, and Back happens when it is let go a third across or flung; otherwise it springs home.
        Color.clear.frame(width: 22).frame(maxHeight: .infinity).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: LaydioSwipe.slop, coordinateSpace: .global)
                .onChanged { v in
                    guard v.translation.width > 0, abs(v.translation.height) < max(60, v.translation.width * 0.8) else { return }
                    backDrag = v.translation.width
                }
                .onEnded { v in
                    let width = UIScreen.main.bounds.width
                    if LaydioSwipe.goesBack(dx: v.translation.width, dy: v.translation.height, predictedDX: v.predictedEndTranslation.width, width: width) {
                        withAnimation(.easeOut(duration: 0.18)) { backDrag = width }
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 180_000_000)
                            var t = Transaction(); t.disablesAnimations = true
                            withTransaction(t) { goBack(); backDrag = 0 }
                        }
                    } else {
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) { backDrag = 0 }
                    }
                })
            .accessibilityHidden(true)
    }

    /// The tab's root page draws its own header (title, actions and the places menu) from the top of the screen.
    private func ownsHeader(_ s: MusicSection) -> Bool { s == tab && !showsBack && (s == .home || s == .explore || s == .library || s == .podcasts || s == .radio) }

    /// Inside Podcasts above its landing page: a show, a category, a language, a shelf or one of its sections.
    private var podcastsDepth: Bool {
        hub.nav.section == .podcasts && !hub.nav.canGoBack && (podcasts.nav.canGoBack || podcasts.nav.section != .discover)
    }

    /// A nested page (album, artist…), a place that is not a tab (Radio, Downloads…) or a page inside Podcasts shows Back.
    private var showsBack: Bool { hub.nav.canGoBack || !Self.tabs.contains(hub.nav.section) || podcastsDepth }

    private func goBack() {
        if hub.nav.canGoBack { back() }
        else if podcastsDepth { podcasts.nav.canGoBack ? podcasts.back() : podcasts.select(.discover) }
        else { hub.nav.select(tab) }
    }

    /// The places that are not tabs, in one menu at the top right of every tab.
    private var placesMenu: some View { LaydioPlacesMenu(hub: hub) }
}

extension View {
    /// The page's arrival: from the trailing edge when opened, from the leading edge when reached with Back; the page that leaves fades. With Reduce Motion
    /// both only fade.
    func laydioPageTransition(returning: Bool) -> some View { modifier(LaydioPageTransition(returning: returning)) }
}

private struct LaydioPageTransition: ViewModifier {
    let returning: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: returning ? .leading : .trailing).combined(with: .opacity), removal: .opacity))
    }
}

/// Radio, Downloads, Devices, Listen Together and Settings: one menu. The navigation bar carries it on nested pages; Listen Now and Explore put it in their own header.
struct LaydioPlacesMenu: View {
    let hub: MusicHub
    /// Drawn on a page (a plain circle beside the page's other round buttons) rather than in the system bar.
    var inPage = false

    var body: some View {
        Menu {
            LaydioPlacesMenuItems(hub: hub)
        } label: {
            if inPage {
                Image(systemName: "ellipsis").font(.system(.body, weight: .semibold)).foregroundStyle(ColorTokens.textPrimary)
                    .frame(width: MusicTokens.hitTarget, height: MusicTokens.hitTarget)
                    .contentShape(Circle())
            } else {
                Image(systemName: "ellipsis.circle").font(.body.weight(.medium)).frame(width: 44, height: 44).contentShape(Rectangle())
            }
        }
        .accessibilityLabel(Localized.string("More places"))
    }
}

/// The magnifying glass at the top right of every screen: opens Search over the current tab; Back returns to the tab.
struct LaydioSearchButton: View {
    let hub: MusicHub
    /// Drawn on a page (a round plate beside the page's other round buttons) rather than in the system bar.
    var inPage = false

    var body: some View {
        Button { hub.nav.select(.search) } label: {
            if inPage {
                Image(systemName: "magnifyingglass").font(.system(.body, weight: .semibold)).foregroundStyle(ColorTokens.textPrimary)
                    .frame(width: MusicTokens.hitTarget, height: MusicTokens.hitTarget)
                    .contentShape(Circle())
            } else {
                Image(systemName: "magnifyingglass").font(.body.weight(.medium)).frame(width: 44, height: 44).contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Localized.string("Search"))
        .atlas("control.music.touchSearch")
    }
}

/// The places of `LaydioPlacesMenu`, for a page that folds them into its own single menu (one "More" button, never two that look alike).
struct LaydioPlacesMenuItems: View {
    let hub: MusicHub

    var body: some View {
        ForEach([MusicSection.downloads, .devices, .room]) { s in
            Button { hub.nav.select(s) } label: { Label(s.title, systemImage: s.symbol) }
        }
        Divider()
        Button { MusicChromeState.shared.openSettings(.general) } label: { Label(MusicSection.settings.title, systemImage: MusicSection.settings.symbol) }
    }
}

extension View {
    /// A full-height page's scroll edge: on iOS 26 the content softens as it passes under the status bar and the page's fixed header; before that nothing changes.
    @ViewBuilder func laydioSoftTopEdge() -> some View {
        if #available(iOS 26.0, *) { self.scrollEdgeEffectStyle(.soft, for: .top) } else { self }
    }

    /// Content that scrolls up under fixed top controls (the Search field) dissolves into the page's ground, the way it already does under the player at the bottom.
    func laydioTopFade(height: CGFloat) -> some View {
        overlay(alignment: .top) {
            LinearGradient(stops: [.init(color: ColorTokens.background.opacity(0.96), location: 0), .init(color: ColorTokens.background.opacity(0.9), location: 0.8),
                                   .init(color: ColorTokens.background.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
                .frame(height: height).ignoresSafeArea(edges: .top).allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    /// The top bar of a pushed page: no bar fill, so the page's own ground shows to the top of the screen and only the soft edge keeps the buttons readable (no black band on scroll).
    @ViewBuilder func laydioClearTopBar() -> some View {
        if #available(iOS 26.0, *) { self.toolbarBackgroundVisibility(.hidden, for: .navigationBar).scrollEdgeEffectStyle(.soft, for: .top) } else { self }
    }
}

/// iOS 26: the tab bar shrinks while a list is scrolled down. iPad keeps the plain top tab bar (no sidebar).
private struct LaydioTabBarBehaviour: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.tabViewStyle(.tabBarOnly).tabBarMinimizeBehavior(.onScrollDown)
        } else {
            content.tabViewStyle(.tabBarOnly)
        }
    }
}

/// Where the mini player sits: the tab bar's bottom accessory on iOS 26.1 and later (shown only while something is loaded); before that a bar
/// above the tabs that never covers content or navigation.
private struct LaydioMiniPlayerPlacement: ViewModifier {
    let hub: MusicHub
    let zoom: Namespace.ID
    func body(content: Content) -> some View {
        let active = LaydioActiveAudio.current(music: hub) != nil
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: active) { LaydioActiveMiniPlayer(hub: hub, zoom: zoom) }
        } else {
            content.safeAreaInset(edge: .bottom, spacing: 0) {
                if active {
                    LaydioActiveMiniPlayer(hub: hub, zoom: zoom)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .padding(.horizontal, 12).padding(.bottom, 54)
                }
            }
        }
    }
}

/// The compact player: cover, title and artist, play or pause and next, with the song's progress as a hairline along the bottom. Tap opens Now Playing
/// (zoomed from the cover); a sideways swipe skips; a long press offers the song's quick actions. Loading shows in place of the play symbol.
struct LaydioMiniPlayer: View {
    static let artworkID = "laydio.nowPlaying.artwork"
    let hub: MusicHub
    let zoom: Namespace.ID
    @State private var drag: CGFloat = 0
    @State private var skipped = 0
    @State private var armed = false
    @State private var lockedHorizontal = false

    var body: some View {
        let player = hub.player
        if let t = player.current {
            HStack(spacing: 12) {
                MusicCoverImage(thumbs: t.thumbnails, size: 40, corner: 8).artwork(of: .derive(t))
                    .matchedTransitionSource(id: Self.artworkID, in: zoom)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: t.title).font(.subheadline.weight(.bold)).foregroundStyle(ColorTokens.textPrimary).lineLimit(1)
                    Text(verbatim: t.displayArtistLine).font(.footnote).foregroundStyle(ColorTokens.textSecondary).lineLimit(1)
                }
                .offset(x: drag * 0.6)
                .opacity(1 - min(0.45, abs(drag) / 260))
                Spacer(minLength: 0)
                Button { player.toggle() } label: {
                    ZStack {
                        if player.isBuffering && player.isPlaying { ProgressView() }
                        else { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.title3.weight(.bold)).contentTransition(.symbolEffect(.replace)) }
                    }
                    .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(LaydioPressStyle()).disabled(hub.room.controlsLocked)
                .accessibilityLabel(player.isPlaying ? MusicA11yLabels.pause : MusicA11yLabels.play)
                .accessibilityValue(player.isBuffering ? Localized.string("Loading") : "")
                Button { player.next(); skipped += 1 } label: {
                    Image(systemName: "forward.fill").font(.body.weight(.bold)).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(LaydioPressStyle()).disabled(hub.room.controlsLocked)
                .accessibilityLabel(Localized.string("Next"))
            }
            .foregroundStyle(ColorTokens.textPrimary)
            .padding(.leading, 12).padding(.trailing, 4)
            .frame(minHeight: 48)
            .overlay(alignment: .bottom) { LaydioMiniProgress(player: player).padding(.horizontal, 14) }
            .contentShape(Rectangle())
            .onTapGesture { hub.expandedPlayer = true }
            .gesture(DragGesture(minimumDistance: LaydioSwipe.slop)
                .onChanged { v in
                    // the swipe's direction is decided once and kept: sideways follows the finger, up is for opening Now Playing
                    if !lockedHorizontal, LaydioSwipe.axis(dx: v.translation.width, dy: v.translation.height) == .horizontal { lockedHorizontal = true }
                    guard lockedHorizontal else { return }
                    drag = LaydioSwipe.follow(v.translation.width, limit: 160)
                    let on = !hub.room.controlsLocked && LaydioSwipe.armed(translation: v.translation.width, width: 390)
                    if on != armed { armed = on }
                }
                .onEnded { v in
                    let wasSideways = lockedHorizontal
                    lockedHorizontal = false; armed = false
                    defer { withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) { drag = 0 } }
                    if !wasSideways {
                        if LaydioSwipe.opensUp(dx: v.translation.width, dy: v.translation.height, predictedDY: v.predictedEndTranslation.height) { hub.expandedPlayer = true }
                        return
                    }
                    guard !hub.room.controlsLocked,
                          LaydioSwipe.commits(translation: v.translation.width, predicted: v.predictedEndTranslation.width, width: 390) else { return }
                    if v.translation.width < 0 { player.next() } else { player.previous() }
                    skipped += 1
                })
            .sensoryFeedback(.selection, trigger: armed) { _, on in on }
            .contextMenu {
                Button { hub.library.toggleLike(t) } label: {
                    Label(hub.library.isLiked(t) ? Localized.string("Remove from Favorites") : Localized.string("Add to Favorites"),
                          systemImage: hub.library.isLiked(t) ? "heart.slash" : "heart")
                }
                if let a = t.album {
                    Button(Localized.string("Go to Album"), systemImage: "square.stack") { hub.open(.album(MusicLinks.album(a, providerID: t.providerID))) }
                }
                if let a = t.artists.first, !a.name.isEmpty {
                    Button(Localized.string("Go to Artist"), systemImage: "music.mic") { hub.open(.artist(MusicLinks.artist(a, providerID: t.providerID))) }
                }
                Divider()
                MusicShuffleMenuContent(hub: hub)
            }
            .sensoryFeedback(.impact(weight: .light), trigger: skipped)
            .accessibilityElement(children: .contain)
            .accessibilityHint(MusicA11yLabels.openPlayerHint)
            .accessibilityAction(named: Localized.string("Open Now Playing")) { hub.expandedPlayer = true }
        }
    }
}

/// The mini player's hairline: its own view, so the position updates redraw only the line.
private struct LaydioMiniProgress: View {
    let player: MusicPlayer
    var body: some View {
        let d = player.duration
        GeometryReader { g in
            LaydioCapsule().fill(ColorTokens.textPrimary.opacity(0.85))
                .frame(width: d > 0 ? g.size.width * CGFloat(min(1, max(0, player.position / d))) : 0, height: 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LaydioCapsule().fill(ColorTokens.textPrimary.opacity(0.12)).frame(height: 2))
        }
        .frame(height: 2)
        .accessibilityHidden(true)
    }
}
#endif

#if os(iOS)
extension ToolbarContent {
    /// iOS 26: a bar button drawn as plain glyph, without the system's round glass plate, so Back and More do not sit as dark discs over the page.
    @ToolbarContentBuilder func laydioPlainBarItem() -> some ToolbarContent {
        if #available(iOS 26.0, *) { self.sharedBackgroundVisibility(.hidden) } else { self }
    }
}
#endif
