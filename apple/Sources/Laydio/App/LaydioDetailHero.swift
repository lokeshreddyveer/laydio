import SwiftUI

/// How a detail page's picture is drawn at the top of the page on iPhone and iPad.
enum LaydioHeroArt: Equatable, Sendable {
    /// An album, a playlist or a song: a large square cover.
    case square
    /// A person with no usable photo: the round initials or avatar.
    case round
    /// A film or series: a 2 : 3 poster, over the film's backdrop when there is one.
    case poster
    /// A person with a photo: the photo runs edge to edge from the top of the screen, the name set over its lower edge.
    case banner
    /// A page with no picture of its own (a language, an era, a collection): the words only, no placeholder tile.
    case none
}

/// Sizes of the hero, worked out from the width the page column has. Pure, so the numbers are testable and every page agrees.
enum LaydioHeroMetrics {
    /// The side of the picture (the width, for a poster).
    static func side(_ style: LaydioHeroArt, width: CGFloat, wide: Bool) -> CGFloat {
        let w = max(0, width.isFinite ? width : 0)
        switch (style, wide) {
        case (.square, false): return min(w * 0.78, 340)
        case (.round, false): return min(w * 0.56, 230)
        case (.poster, false): return min(w * 0.44, 196)
        case (.banner, _): return w
        case (.none, _): return 0
        case (.square, true): return min(max(w * 0.3, 220), 320)
        case (.round, true): return min(max(w * 0.24, 180), 260)
        case (.poster, true): return min(max(w * 0.22, 170), 240)
        }
    }

    /// How tall the photo or the film still is below the navigation bar.
    static func pictureHeight(_ style: LaydioHeroArt, width: CGFloat, wide: Bool) -> CGFloat {
        let w = max(0, width.isFinite ? width : 0)
        switch style {
        case .banner: return wide ? 300 : min(w * 0.9, 380)
        default: return wide ? 340 : min(w * 0.62, 300)
        }
    }

    /// The room left above a poster so it sits over the lower half of the film still.
    static func posterLift(pictureHeight: CGFloat, posterHeight: CGFloat) -> CGFloat { max(16, pictureHeight - posterHeight * 0.55) }
}

/// When a drag from the leading edge counts as Back: far enough (or flung), and mostly sideways.
enum LaydioEdgeSwipe {
    static func goesBack(dx: CGFloat, dy: CGFloat, predictedDX: CGFloat) -> Bool {
        guard dx > 0, abs(dy) < max(60, dx * 0.6) else { return false }
        return dx > 80 || predictedDX > 180
    }
}

#if os(iOS)
/// The top of every detail page on iPhone and iPad: the picture large, an atmosphere washed from the picture's own colours behind it (worked out
/// off the main thread and cached; dark enough for white text by construction), an eyebrow, the title in the page's editorial size, the page's own
/// lines and its actions. Scrolled away, the title moves into the navigation bar with a Play button beside it, so playing never needs a scroll back.
///
/// The atmosphere is drawn behind the hero and reaches up under the bars and out to both screen edges: it scrolls with the page and nothing is
/// animated while it rests. Reduce Transparency drops the blurred copy of the cover; Increase Contrast darkens the wash.
struct LaydioDetailHero<Art: View, Info: View, Actions: View>: View {
    let title: String
    var eyebrow = ""
    var style: LaydioHeroArt = .square
    /// The pictures the colours come from (the cover, the poster, the portrait).
    var tint: [MusicThumbnail] = []
    /// The banner's photo.
    var photo: [MusicThumbnail] = []
    var photoSubject: MusicArtworkSubject?
    /// A film's wide still, drawn sharp behind the top of the page.
    var backdrop: String?
    /// False when the info block carries the title itself (a playlist renamed in place).
    var drawsTitle = true
    /// Plays the page: the navigation bar's Play once the header has scrolled away, and Command-Return.
    var onPlay: (() -> Void)?
    @ViewBuilder var art: (CGFloat) -> Art
    @ViewBuilder var info: () -> Info
    @ViewBuilder var actions: () -> Actions

    @Environment(\.musicLayoutClass) private var layoutClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var width: CGFloat = 360
    @State private var height: CGFloat = 560
    /// Where the hero's top rests on screen (the bottom of the navigation bar), read once from the first layout.
    @State private var restTop: CGFloat?
    @State private var collapsed = false
    @State private var palette: MusicArtworkPalette
    @State private var paletteFor: String?

    init(title: String, eyebrow: String = "", style: LaydioHeroArt = .square, tint: [MusicThumbnail] = [], photo: [MusicThumbnail] = [],
         photoSubject: MusicArtworkSubject? = nil, backdrop: String? = nil, drawsTitle: Bool = true, onPlay: (() -> Void)? = nil,
         @ViewBuilder art: @escaping (CGFloat) -> Art, @ViewBuilder info: @escaping () -> Info, @ViewBuilder actions: @escaping () -> Actions) {
        self.title = title; self.eyebrow = eyebrow
        // A banner needs a photo; without one the person keeps the round picture.
        self.style = style == .banner && photo.isEmpty ? .round : style
        self.tint = tint; self.photo = photo; self.photoSubject = photoSubject
        self.backdrop = backdrop?.isEmpty == true ? nil : backdrop
        self.drawsTitle = drawsTitle; self.onPlay = onPlay
        self.art = art; self.info = info; self.actions = actions
        let address = Self.address(tint.isEmpty ? photo : tint)
        _palette = State(initialValue: MusicArtworkPaletteMemory.shared.get(address) ?? .neutral)
    }

    private var wide: Bool { layoutClass != .compact }
    private var banner: Bool { style == .banner }
    private var side: CGFloat { LaydioHeroMetrics.side(style, width: width, wide: wide) }
    private var artHeight: CGFloat { style == .poster ? side * 1.5 : side }
    /// The photo or still under the bar, when the page has one.
    private var hasPicture: Bool { banner || backdrop != nil }
    private var pictureHeight: CGFloat { LaydioHeroMetrics.pictureHeight(style, width: width, wide: wide) }
    private var navBottom: CGFloat { restTop ?? 100 }
    /// How far the atmosphere reaches above the hero: under the bars, and further for a pull past the top.
    private static var lift: CGFloat { 420 }

    var body: some View {
        Group { if wide { wideBody } else { phoneBody } }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { s in
                if abs(s.width - width) > 0.5 { width = s.width }
                if abs(s.height - height) > 0.5 { height = s.height }
            }
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { y in
                // Only a resting first layout says where the bar ends; a page restored part-way down keeps the default until it is seen at rest.
                if restTop == nil, y > 20, y < 200 { restTop = y }
            }
            .background(alignment: .top) { atmosphere }
            .background { playShortcut }
            .accessibilityElement(children: .contain)
            .navigationTitle(collapsed ? title : "")
            .toolbar {
                if collapsed, onPlay != nil {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { onPlay?() } label: {
                            Image(systemName: "play.fill").font(.subheadline.weight(.bold)).foregroundStyle(ColorTokens.onAccent(ColorTokens.accent))
                                .frame(width: 32, height: 32).background(ColorTokens.accent, in: Circle())
                        }
                        .accessibilityLabel(Localized.string("Play %@", title))
                    }
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: collapsed)
            .task(id: Self.address(tint.isEmpty ? photo : tint)) { await loadPalette() }
    }

    // MARK: layouts

    /// iPhone (and a narrow iPad window): the picture centred and large, then the words and the actions on the page's leading edge.
    private var phoneBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            if banner {
                titleBlock(onPicture: true)
                    .frame(maxWidth: .infinity, minHeight: pictureHeight - 8, alignment: .bottomLeading)
            } else {
                if style != .none {
                    artView
                        .frame(maxWidth: .infinity)
                        .padding(.top, backdrop != nil ? LaydioHeroMetrics.posterLift(pictureHeight: pictureHeight, posterHeight: artHeight) : 4)
                        .padding(.bottom, 6)
                }
                if drawsTitle { titleBlock(onPicture: false).padding(.top, style == .none ? 12 : 0) }
            }
            collapseMarker
            info()
            actions().padding(.top, 4)
        }
    }

    /// iPad: the picture beside the words (or the photo across the page with the name on it), never the phone column stretched.
    private var wideBody: some View {
        VStack(alignment: .leading, spacing: 16) {
            if banner {
                titleBlock(onPicture: true)
                    .frame(maxWidth: .infinity, minHeight: pictureHeight - 8, alignment: .bottomLeading)
            }
            HStack(alignment: .bottom, spacing: 28) {
                if !banner, style != .none { artView }
                VStack(alignment: .leading, spacing: 10) {
                    if !banner, drawsTitle { titleBlock(onPicture: false) }
                    collapseMarker
                    info()
                    actions().padding(.top, 4)
                }
                .frame(maxWidth: 680, alignment: .leading)
                Spacer(minLength: 0)
            }
            .padding(.top, backdrop != nil ? LaydioHeroMetrics.posterLift(pictureHeight: pictureHeight, posterHeight: artHeight) * 0.6 : 8)
        }
    }

    private var artView: some View {
        art(side)
            .frame(width: side, height: artHeight)
            .shadow(color: Color.black.opacity(0.5), radius: 26, y: 14)
    }

    @ViewBuilder private func titleBlock(onPicture: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if !eyebrow.isEmpty {
                Text(verbatim: eyebrow.uppercased()).font(Typography.eyebrow).tracking(1.4)
                    .foregroundStyle(onPicture ? Color.white.opacity(0.82) : ColorTokens.textSecondary)
            }
            if !title.isEmpty {
                Text(verbatim: title)
                    .font(onPicture ? .system(.largeTitle, weight: .black) : .system(.title, weight: .heavy))
                    .foregroundStyle(onPicture ? Color.white : ColorTokens.textPrimary)
                    .lineLimit(3).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .shadow(color: onPicture ? Color.black.opacity(0.45) : .clear, radius: 12, y: 2)
    }

    /// Under the title: once it passes under the navigation bar, the bar takes the title and the Play button.
    private var collapseMarker: some View {
        let limit = navBottom
        return Color.clear.frame(height: 0).accessibilityHidden(true)
            .onGeometryChange(for: Bool.self) { $0.frame(in: .global).minY < limit } action: { collapsed = $0 }
    }

    /// Command-Return plays the page from anywhere on it (a hardware keyboard on iPad).
    @ViewBuilder private var playShortcut: some View {
        if let onPlay {
            Button(action: onPlay) { EmptyView() }
                .keyboardShortcut(.return, modifiers: .command)
                .frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)
        }
    }

    // MARK: atmosphere

    private var atmosphere: some View {
        let lift = Self.lift
        let pictureTop = max(0, lift - navBottom)
        return LaydioDetailAtmosphere(palette: palette, tint: tint, photo: banner ? photo : [], photoSubject: photoSubject, backdrop: backdrop,
                                      pictureTop: pictureTop, pictureHeight: hasPicture ? navBottom + pictureHeight : 0)
            .frame(height: lift + height + 120)
            .containerRelativeFrame(.horizontal)
            .offset(y: -lift)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    // MARK: palette

    static func address(_ thumbs: [MusicThumbnail]) -> String { MusicArtworkService.pickThumbnail(thumbs, neededPixels: 64) ?? "" }

    private func loadPalette() async {
        let a = Self.address(tint.isEmpty ? photo : tint)
        guard a != paletteFor else { return }
        if a.isEmpty { apply(.neutral, a); return }
        if let known = MusicArtworkPaletteMemory.shared.get(a) { apply(known, a); return }
        let p = await MusicArtworkPaletteCache.shared.palette(for: a)
        guard !Task.isCancelled else { return }
        apply(p ?? .neutral, a)
    }

    private func apply(_ p: MusicArtworkPalette, _ a: String) {
        paletteFor = a
        guard p != palette else { return }
        if reduceMotion { palette = p } else { withAnimation(.easeInOut(duration: 0.5)) { palette = p } }
    }
}

/// The ground behind a detail page's top: the page colour washed from above with the picture's own colour, a soft copy of the cover (or the person's
/// photo, or the film's still, sharp), faded into the page below. Static while it rests; redrawn only when the picture changes.
struct LaydioDetailAtmosphere: View {
    let palette: MusicArtworkPalette
    var tint: [MusicThumbnail] = []
    var photo: [MusicThumbnail] = []
    var photoSubject: MusicArtworkSubject?
    var backdrop: String?
    /// Where the photo or still starts inside this view (the top of the screen) and how tall it is.
    var pictureTop: CGFloat = 0
    var pictureHeight: CGFloat = 0
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var increased: Bool { contrast == .increased }

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(stops: [.init(color: palette.base.color, location: 0), .init(color: palette.base.color.opacity(0.78), location: 0.4),
                                   .init(color: palette.glow.color.opacity(0.35), location: 0.72), .init(color: .clear, location: 1)],
                           startPoint: .top, endPoint: .bottom)
            if pictureHeight > 0 {
                VStack(spacing: 0) {
                    Color.clear.frame(height: pictureTop)
                    picture
                        .frame(height: pictureHeight).frame(maxWidth: .infinity).clipped()
                        // The words sit on the lower part of the picture: it darkens there, then fades into the page.
                        .overlay(LinearGradient(stops: [.init(color: .clear, location: 0.35), .init(color: Color.black.opacity(increased ? 0.8 : 0.6), location: 1)],
                                                startPoint: .top, endPoint: .bottom))
                        .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.7), .init(color: .clear, location: 1)],
                                             startPoint: .top, endPoint: .bottom))
                    Spacer(minLength: 0)
                }
            } else if !tint.isEmpty, !reduceTransparency {
                MusicCoverImage(thumbs: tint, corner: 0, pixelHint: 96).artwork(of: nil, slot: .backdrop)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .blur(radius: 70).scaleEffect(1.3).opacity(palette.isMonochrome ? 0.22 : 0.34).clipped()
                    .overlay(Color.black.opacity(0.18))
            }
            if increased { Color.black.opacity(0.28) }
        }
        .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.62), .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
    }

    @ViewBuilder private var picture: some View {
        if let backdrop {
            MusicCoverImage(thumbs: [MusicThumbnail(url: backdrop, width: 1280, height: 720)], size: nil, corner: 0, pixelHint: 1280)
                .artwork(of: nil, slot: .filmHero)
                .opacity(0.78)
        } else {
            portrait
        }
    }

    /// The person's photo, faces kept in view (they sit high in a portrait).
    private var portrait: MusicCoverImage {
        var cover = MusicCoverImage(thumbs: photo, artworkClass: .artistPortrait, size: nil, corner: 0, seed: photoSubject?.name, subject: photoSubject, slot: .filmHero)
        cover.focus = .top
        return cover
    }
}

/// A playable page's tracks with the source named, as every hero's Play does.
enum LaydioHeroPlay {
    @MainActor static func play(_ hub: MusicHub, _ tracks: [MusicTrack], name: String?, id: String? = nil) -> (() -> Void)? {
        guard !tracks.isEmpty else { return nil }
        return { hub.play(tracks, at: 0, sourceName: name, sourceID: id) }
    }
}
#endif

// MARK: - hero actions (iPhone and iPad)

#if os(iOS)
/// Marks the page's main buttons (Play, Shuffle): they share the first row of `LaydioHeroActionsLayout` at equal widths.
struct LaydioHeroPrimaryKey: LayoutValueKey { static let defaultValue = false }

/// A detail page's actions composed for a phone: the main buttons (Play, Shuffle) side by side across the full width, then every other action on one compact
/// row of icon plates under them (a second row only if they truly cannot fit). Never the desktop flow where the main buttons and the icons wrap together.
struct LaydioHeroActionsLayout: Layout {
    var spacing: CGFloat = 10

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 350
        return CGSize(width: width, height: arrange(width, subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let a = arrange(bounds.width, subviews)
        for (i, f) in a.frames {
            subviews[i].place(at: CGPoint(x: bounds.minX + f.minX, y: bounds.minY + f.minY), proposal: ProposedViewSize(f.size))
        }
    }

    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (frames: [Int: CGRect], height: CGFloat) {
        var frames: [Int: CGRect] = [:]
        var y: CGFloat = 0
        let primary = subviews.indices.filter { subviews[$0][LaydioHeroPrimaryKey.self] }
        if !primary.isEmpty {
            let w = max(0, (width - spacing * CGFloat(primary.count - 1)) / CGFloat(primary.count))
            let h = primary.map { subviews[$0].sizeThatFits(ProposedViewSize(width: w, height: nil)).height }.max() ?? 0
            var x: CGFloat = 0
            for i in primary { frames[i] = CGRect(x: x, y: 0, width: w, height: h); x += w + spacing }
            y = h
        }
        var x: CGFloat = 0, rowH: CGFloat = 0, startedRow = false
        for i in subviews.indices where !subviews[i][LaydioHeroPrimaryKey.self] {
            let s = subviews[i].sizeThatFits(.unspecified)
            guard s.width > 0, s.height > 0 else { frames[i] = CGRect(x: 0, y: y, width: 0, height: 0); continue }
            if !startedRow { y += y > 0 ? spacing : 0; startedRow = true }
            if x > 0, x + s.width > width { x = 0; y += rowH + spacing; rowH = 0 }
            frames[i] = CGRect(x: x, y: y, width: min(s.width, width), height: s.height)
            x += s.width + spacing; rowH = max(rowH, s.height)
        }
        return (frames, y + rowH)
    }
}

/// The hero's action block on a phone: the layout above, with every secondary action drawn as its icon (the words stay its spoken label).
struct LaydioHeroActions<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        LaydioHeroActionsLayout { content }
            .labelStyle(.iconOnly)
    }
}
#endif
