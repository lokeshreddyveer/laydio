import SwiftUI

/// One titled shelf of Explore: a title (and a quiet line under it when it helps), a "Show all" at the end of the same line, and the content. Every screen's shelves share this header, so titles and "Show all" sit in
/// the same place everywhere. A shelf with nothing to show is not drawn by its caller (an empty optional shelf collapses).
///
/// A Discover shelf also hands over its `state` and a refresh: the shelf then draws its own loading, empty and failed rows, says where its content comes from, and offers to ask again for itself alone.
struct ExploreShelf<Content: View>: View {
    let title: String
    var subtitle: String?
    var onShowAll: (() -> Void)?
    var showAllTitle: String?
    /// The shelf's own state. Nil for a shelf that draws its own states (the older shelves outside Discover).
    var state: DiscoverSectionState?
    /// Asks again for this shelf only. Offered as "Try again" when the shelf failed; there is no always-on refresh button (the one Refresh is in the header).
    var onRefresh: (() -> Void)?
    /// The caller knows its list came back empty: the shelf is not drawn at all (no title, no Show all over nothing).
    var hidden = false
    @ViewBuilder let content: () -> Content
    @Environment(\.exploreLayout) private var layout

    private var quietLine: String? { subtitle?.nilIfEmpty }

    /// A section with nothing to show is hidden, never a title over an empty space: the sources answered with nothing, no source that is on can
    /// fill it, or the caller's own list is empty.
    static func isShown(state: DiscoverSectionState?, hidden: Bool) -> Bool {
        if hidden { return false }
        switch state { case .empty?, .unavailable?: return false; default: return true }
    }

    var body: some View {
        if Self.isShown(state: state, hidden: hidden) { shelf }
    }

    #if os(iOS)
    @Environment(\.musicLayoutClass) private var touchClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title2) private var padHeading: CGFloat = 26
    #endif

    private var shelf: some View {
        VStack(alignment: .leading, spacing: MusicSpace.sm) {
            headingLayout {
                VStack(alignment: .leading, spacing: 2) {
                    #if os(iOS)
                    // touch: the same section heading as Listen Now (22 pt on a phone, 26 on an iPad, both with Dynamic Type)
                    Text(verbatim: title).font(touchClass >= .medium ? .system(size: padHeading, weight: .bold) : .system(.title2, weight: .bold))
                        .foregroundStyle(ColorTokens.textPrimary).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    #else
                    MusicSectionTitle(title: title)
                    #endif
                    if let quietLine { Text(verbatim: quietLine).font(Typography.caption).foregroundStyle(ColorTokens.textSecondary) }
                }
                if !stacksHeading { Spacer(minLength: MusicSpace.sm) }
                if let onShowAll {
                    Button(action: onShowAll) {
                        #if os(iOS)
                        Text(showAllTitle ?? Localized.string("See All")).font(.system(.subheadline, weight: .semibold)).frame(minHeight: MusicTokens.hitTarget)
                        #else
                        HStack(spacing: 4) { Text(showAllTitle ?? Localized.string("Show all")); Image(systemName: "chevron.forward").font(.caption2) }
                        #endif
                    }
                    #if os(iOS)
                    .buttonStyle(.plain).foregroundStyle(ColorTokens.textSecondary)
                    #else
                    .buttonStyle(.plain).foregroundStyle(ColorTokens.accentText)
                    #endif
                    .exploreKeyboardFocus(corner: 6, action: onShowAll).atlas("control.music.exploreShowAll")
                    .accessibilityLabel(Localized.string("Show all %@", title))
                }
            }
            body(for: state)
        }
    }

    /// At the accessibility text sizes (touch) the title takes the whole line and its Show all goes under it, so neither is cut.
    private var stacksHeading: Bool {
        #if os(iOS)
        typeSize.isAccessibilitySize
        #else
        false
        #endif
    }
    private var headingLayout: AnyLayout {
        stacksHeading ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: MusicSpace.sm))
    }

    @ViewBuilder private func body(for state: DiscoverSectionState?) -> some View {
        switch state {
        case .loading?: ExploreShelfSkeleton()
        case .failed?:
            HStack(spacing: MusicSpace.sm) {
                Text(Localized.string("Could not be loaded.")).font(Typography.body).foregroundStyle(ColorTokens.textSecondary)
                if let onRefresh { Button(Localized.string("Try again"), action: onRefresh).musicButton(.secondary, size: .compact).atlas("control.music.exploreShelfRetry") }
            }
        case .unavailable?: EmptyView()
        default: content()
        }
    }
}

/// A row of quiet blocks the size of cards, while a shelf waits for its first answer.
struct ExploreShelfSkeleton: View {
    var body: some View {
        HStack(spacing: MusicSpace.md) { ForEach(0..<4, id: \.self) { _ in MusicSkeletonBlock(width: 190, height: 115) } }
    }
}
