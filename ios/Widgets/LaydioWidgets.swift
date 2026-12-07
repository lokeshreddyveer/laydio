import SwiftUI
import WidgetKit
import ActivityKit
import AppIntents

@main
struct LaydioWidgetsBundle: WidgetBundle {
    var body: some Widget {
        LaydioNowPlayingWidget()
        LaydioQuickPlayWidget()
        LaydioPlayLiveActivity()
    }
}

// MARK: shared bits

private let laydioAccent = Color(red: 0.96, green: 0.36, blue: 0.30)

private func cover(_ size: CGFloat? = nil) -> some View {
    Group {
        if let u = LaydioSharedStore.artworkURL, let img = UIImage(contentsOfFile: u.path) {
            Image(uiImage: img).resizable().scaledToFill()
        } else {
            ZStack { Color.white.opacity(0.1); Image(systemName: "music.note").foregroundStyle(.secondary) }
        }
    }
    .frame(width: size, height: size)
    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
}

private struct Controls: View {
    let playing: Bool
    var body: some View {
        HStack(spacing: 18) {
            Button(intent: LaydioPreviousIntent()) { Image(systemName: "backward.fill") }
            Button(intent: LaydioPlayPauseIntent()) { Image(systemName: playing ? "pause.fill" : "play.fill").font(.title2) }
            Button(intent: LaydioNextIntent()) { Image(systemName: "forward.fill") }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
    }
}

// MARK: Now Playing

struct NowPlayingEntry: TimelineEntry {
    let date: Date
    let song: LaydioNowPlayingSnapshot
}

struct NowPlayingProvider: TimelineProvider {
    func placeholder(in context: Context) -> NowPlayingEntry {
        NowPlayingEntry(date: Date(), song: LaydioNowPlayingSnapshot(hasTrack: true, title: "Song title", artist: "Artist", isPlaying: false))
    }
    func getSnapshot(in context: Context, completion: @escaping (NowPlayingEntry) -> Void) {
        completion(NowPlayingEntry(date: Date(), song: LaydioSharedStore.readNowPlaying() ?? .empty))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<NowPlayingEntry>) -> Void) {
        let e = NowPlayingEntry(date: Date(), song: LaydioSharedStore.readNowPlaying() ?? .empty)
        completion(Timeline(entries: [e], policy: .after(Date().addingTimeInterval(15 * 60))))
    }
}

struct LaydioNowPlayingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LaydioNowPlaying", provider: NowPlayingProvider()) { entry in
            NowPlayingView(entry: entry)
                .containerBackground(for: .widget) { LinearGradient(colors: [Color(white: 0.16), Color(white: 0.05)], startPoint: .top, endPoint: .bottom) }
        }
        .configurationDisplayName("Now Playing")
        .description("What is playing in Laydio, with play, pause and skip.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

struct NowPlayingView: View {
    let entry: NowPlayingEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let s = entry.song
        switch family {
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text(s.hasTrack ? s.title : "Laydio").font(.headline).lineLimit(1)
                Text(s.hasTrack ? s.artist : "Nothing playing").font(.caption).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .systemMedium:
            HStack(spacing: 14) {
                cover(110)
                VStack(alignment: .leading, spacing: 6) {
                    Text(s.hasTrack ? s.title : "Nothing playing").font(.headline).foregroundStyle(.white).lineLimit(2)
                    if s.hasTrack { Text(s.artist).font(.subheadline).foregroundStyle(.white.opacity(0.7)).lineLimit(1) }
                    Spacer(minLength: 0)
                    if s.hasTrack { Controls(playing: s.isPlaying) }
                }
                Spacer(minLength: 0)
            }
        default:
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    cover(56)
                    Spacer(minLength: 0)
                    if s.hasTrack { Button(intent: LaydioPlayPauseIntent()) { Image(systemName: s.isPlaying ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 34)).foregroundStyle(laydioAccent) }.buttonStyle(.plain) }
                }
                Spacer(minLength: 0)
                Text(s.hasTrack ? s.title : "Nothing playing").font(.footnote.weight(.semibold)).foregroundStyle(.white).lineLimit(2)
                if s.hasTrack { Text(s.artist).font(.caption2).foregroundStyle(.white.opacity(0.7)).lineLimit(1) }
            }
        }
    }
}

// MARK: Quick Play

struct QuickEntry: TimelineEntry {
    let date: Date
    let items: [LaydioQuickItem]
}

struct QuickProvider: TimelineProvider {
    func placeholder(in context: Context) -> QuickEntry { QuickEntry(date: Date(), items: [LaydioQuickItem(kind: .liked, title: "Liked songs")]) }
    func getSnapshot(in context: Context, completion: @escaping (QuickEntry) -> Void) { completion(QuickEntry(date: Date(), items: LaydioSharedStore.readQuick())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<QuickEntry>) -> Void) {
        completion(Timeline(entries: [QuickEntry(date: Date(), items: LaydioSharedStore.readQuick())], policy: .after(Date().addingTimeInterval(60 * 60))))
    }
}

struct LaydioQuickPlayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LaydioQuickPlay", provider: QuickProvider()) { entry in
            QuickPlayView(entry: entry)
                .containerBackground(for: .widget) { LinearGradient(colors: [Color(white: 0.16), Color(white: 0.05)], startPoint: .top, endPoint: .bottom) }
        }
        .configurationDisplayName("Quick Play")
        .description("Start your liked songs or a playlist in one tap.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct QuickPlayView: View {
    let entry: QuickEntry
    @Environment(\.widgetFamily) private var family

    private func symbol(_ k: LaydioQuickItem.Kind) -> String {
        switch k { case .liked: "heart.fill"; case .shuffleLiked: "shuffle"; case .playlist: "music.note.list"; case .radio: "dot.radiowaves.left.and.right" }
    }

    var body: some View {
        let shown = Array(entry.items.prefix(family == .systemSmall ? 2 : 4))
        if shown.isEmpty {
            Text("Like songs or make a playlist in Laydio to see them here.").font(.footnote).foregroundStyle(.white.opacity(0.7))
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: family == .systemSmall ? 1 : 2), spacing: 8) {
                ForEach(shown) { item in
                    Button(intent: LaydioQuickPlayIntent(kind: item.kind.rawValue, ident: item.ident)) {
                        HStack(spacing: 8) {
                            Image(systemName: symbol(item.kind)).foregroundStyle(laydioAccent)
                            Text(item.title).font(.footnote.weight(.semibold)).lineLimit(1).foregroundStyle(.white)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 44)
                        .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: Live Activity and Dynamic Island

struct LaydioPlayLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LaydioPlayAttributes.self) { context in
            LockScreenPlayer(state: context.state)
                .padding(16)
                .activityBackgroundTint(Color(white: 0.08))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { cover(52) }
                DynamicIslandExpandedRegion(.trailing) {
                    Button(intent: LaydioPlayPauseIntent()) { Image(systemName: context.state.isPlaying ? "pause.fill" : "play.fill").font(.title3) }.buttonStyle(.plain)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.state.title).font(.headline).lineLimit(1)
                        Text(context.state.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) { ActivityProgress(state: context.state) }
            } compactLeading: {
                Image(systemName: "music.note").foregroundStyle(laydioAccent)
            } compactTrailing: {
                Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill").foregroundStyle(laydioAccent)
            } minimal: {
                Image(systemName: "music.note").foregroundStyle(laydioAccent)
            }
        }
    }
}

struct ActivityProgress: View {
    let state: LaydioPlayAttributes.ContentState
    var body: some View {
        if let range = state.timerRange {
            ProgressView(timerInterval: range, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }.tint(laydioAccent)
        } else if state.duration > 0 {
            ProgressView(value: min(state.position, state.duration), total: state.duration).tint(laydioAccent)
        }
    }
}

struct LockScreenPlayer: View {
    let state: LaydioPlayAttributes.ContentState
    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                cover(56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.title).font(.headline).foregroundStyle(.white).lineLimit(1)
                    Text(state.artist).font(.subheadline).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                }
                Spacer(minLength: 0)
                Controls(playing: state.isPlaying)
            }
            ActivityProgress(state: state)
        }
    }
}
