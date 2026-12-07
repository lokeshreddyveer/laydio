import SwiftUI

// Downloads: what is saved for offline listening, what is in progress, and how much space it takes.

enum MusicDownloadStatus: Equatable {
    case waiting, active, done, failed, paused

    /// Reads a state by its name so this screen does not depend on the exact enum the download manager uses.
    static func classify(_ description: String) -> MusicDownloadStatus {
        let s = description.lowercased()
        if s.contains("fail") || s.contains("error") { return .failed }
        if s.contains("complet") || s.contains("done") || s.contains("finish") { return .done }
        if s.contains("paus") { return .paused }
        if s.contains("queue") || s.contains("wait") || s.contains("pending") { return .waiting }
        return .active
    }
    /// The state the download manager reports, read by its type: a new case is a compile error here, not a silent change of meaning.
    static func of(_ state: MusicDownloadItem.State) -> MusicDownloadStatus {
        switch state {
        case .queued: .waiting
        case .resolving, .downloading: .active
        case .paused: .paused
        case .done: .done
        case .failed: .failed
        }
    }
    /// Why a failed download failed, when the manager said.
    static func reason(_ state: MusicDownloadItem.State) -> String? { if case .failed(let r) = state, !r.isEmpty { r } else { nil } }
    var text: String {
        switch self { case .waiting: "Waiting"; case .active: "Downloading"; case .done: "Saved"; case .failed: "Failed"; case .paused: "Paused" }
    }
}

enum MusicDownloadsLogic {
    static func percent(_ progress: Double) -> Int { Int((min(1, max(0, progress.isFinite ? progress : 0)) * 100).rounded()) }
    /// Total size of the given files; missing files count as zero.
    static func totalBytes(_ urls: [URL]) -> Int64 {
        urls.reduce(into: Int64(0)) { sum, u in
            sum += Int64((try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
        }
    }
}

struct MusicDownloadsPage: View {
    let hub: MusicHub
    @State private var storageBytes: Int64 = 0
    @Environment(\.laydioAccent) private var accent

    var body: some View {
        #if DEBUG
        let _ = MusicBodyCounter.tick("DownloadsPage")
        #endif
        let items = hub.downloads.items
        let doneTracks = items.filter { MusicDownloadStatus.of($0.state) == .done }.map(\.track)
        MusicScreen(title: Localized.string("Downloads"), trailing: {
            if !items.isEmpty {
                Text(verbatim: Localized.string("%@ used", MusicTime.bytes(storageBytes))).musicText(.secondary).foregroundStyle(ColorTokens.textSecondary)
                    .accessibilityLabel(Text(verbatim: Localized.string("Storage used %@", MusicTime.bytes(storageBytes))))
            }
        }) {
            if items.isEmpty {
                MusicEmptyState(glyph: .offline, title: Localized.string("Nothing downloaded"), message: Localized.string("Use Download in a track's menu to keep it for offline listening."))
                    .frame(maxWidth: .infinity, minHeight: MusicSpace.huge * 7)
            } else {
                if !doneTracks.isEmpty { HStack(spacing: MusicSpace.sm) { MusicPlayShuffleButtons(hub: hub, tracks: doneTracks, sourceName: Localized.string("Downloads")) } }
                MusicDownloadsGroupedView(hub: hub, items: items, offline: doneTracks) { item, offline in
                    #if os(iOS)
                    AnyView(MusicTouchDownloadRow(hub: hub, item: item, offline: offline))
                    #else
                    AnyView(row(item, offline: offline))
                    #endif
                }
            }
        }
        .task(id: items.count * 100_000 + doneTracks.count) { await refreshStorage() }
    }

    private func row(_ item: MusicDownloadItem, offline: [MusicTrack]) -> some View {
        let status = MusicDownloadStatus.of(item.state)
        let t = item.track
        return HStack(spacing: MusicSpace.sm) {
            MusicArtwork(track: t, size: MusicSpace.huge + MusicSpace.xxs, corner: MusicCorner.control)
            VStack(alignment: .leading, spacing: MusicSpace.xxs) {
                Text(verbatim: t.shownTitle).musicText(.card).lineLimit(1)
                Text(verbatim: t.displayArtistLine).musicText(.caption).foregroundStyle(ColorTokens.textSecondary).lineLimit(1)
                if status == .failed, let why = MusicDownloadStatus.reason(item.state) {
                    Text(verbatim: why).musicText(.caption).foregroundStyle(ColorTokens.danger).lineLimit(2)
                }
                if status == .active || status == .waiting || status == .paused {
                    MusicDownloadLiveBar(meter: hub.downloads.meter(for: item.id)).frame(maxWidth: MusicTokens.settingsFieldWidth + MusicSpace.huge)
                }
            }
            Spacer(minLength: 0)
            Group {
                if status == .active { MusicDownloadLivePercent(meter: hub.downloads.meter(for: item.id)) }
                else { Text(verbatim: Localized.string(status.text)) }
            }
            .musicText(.caption).foregroundStyle(status == .failed ? ColorTokens.danger : ColorTokens.textSecondary)
            if status == .done {
                MusicIconButton(systemImage: "play.fill", label: Localized.string("Play %@ offline", t.title), atlas: "control.music.downloadsPlayOffline") {
                    if let i = offline.firstIndex(of: t) { hub.play(offline, at: i) }
                }
                MusicIconButton(systemImage: "trash", label: Localized.string("Remove download of %@", t.title), atlas: "control.music.downloadsRemoveDownloadOf") { hub.downloads.remove(item.id) }
            } else {
                MusicIconButton(systemImage: "xmark.circle", label: Localized.string("Cancel download of %@", t.title), atlas: "control.music.downloadsCancelDownloadOf") { hub.downloads.cancel(item.id) }
                if status == .failed {
                    MusicIconButton(systemImage: "arrow.clockwise", label: Localized.string("Try %@ again", t.title), atlas: "control.music.downloadsTryAgain") { hub.downloads.enqueue(t) }
                }
            }
        }
        .padding(.vertical, MusicSpace.xs)
        .accessibilityElement(children: .contain)
    }

    /// File sizes are read off the main actor's busy path: only when the list or a finished download changes.
    private func refreshStorage() async {
        let urls = hub.downloads.items.compactMap { hub.downloads.localURL(for: $0.track) }
        storageBytes = await Task.detached(priority: .utility) { MusicDownloadsLogic.totalBytes(urls) }.value
    }
}

/// The live parts of a download row. Each reads only its own download's meter, so a progress tick redraws the bar or the number and nothing else on the page.
struct MusicDownloadLiveBar: View {
    let meter: MusicDownloadMeter
    @Environment(\.laydioAccent) private var accent
    var body: some View {
        #if DEBUG
        let _ = MusicBodyCounter.tick("DownloadBar")
        #endif
        ProgressView(value: min(1, max(0, meter.fraction))).tint(accent)
    }
}

struct MusicDownloadLivePercent: View {
    let meter: MusicDownloadMeter
    var body: some View { Text(verbatim: "\(MusicDownloadsLogic.percent(meter.fraction))%").monospacedDigit() }
}

#if os(iOS)
import UIKit

/// A download on iPhone and iPad: the row is one button that plays a saved song offline (Return, Space and Full Keyboard Access reach it), the state
/// reads under the artists, and the actions sit in one menu beside it, also on a long press, instead of a row of small icons that crowds the title
/// on a phone. A download in progress shows its bar and percent; a failed one its reason and Try again.
struct MusicTouchDownloadRow: View {
    let hub: MusicHub
    let item: MusicDownloadItem
    let offline: [MusicTrack]
    @Environment(\.laydioAccent) private var accent
    @ScaledMetric(relativeTo: .body) private var artSize: CGFloat = 48
    @Environment(\.dynamicTypeSize) private var typeSize

    private var status: MusicDownloadStatus { MusicDownloadStatus.of(item.state) }
    private var track: MusicTrack { item.track }
    private var inProgress: Bool { status == .active || status == .waiting || status == .paused }

    var body: some View {
        let t = track
        HStack(spacing: 0) {
            Button(action: activate) { content(t).contentShape(Rectangle()) }
                .buttonStyle(MusicTouchRowButtonStyle())
                .accessibilityLabel(Text(verbatim: spoken(t)))
                .accessibilityHint(status == .done ? Localized.string("Plays this song offline") : "")
                .atlas("control.music.downloadsPlayOffline")
            Menu { actions(t) } label: {
                Image(systemName: "ellipsis").font(.body).foregroundStyle(ColorTokens.textSecondary)
                    .frame(width: MusicTokens.hitTarget, height: MusicTokens.hitTarget).contentShape(Rectangle())
            }
            .menuIndicator(.hidden).accessibilityLabel(Localized.string("More actions for %@", t.shownTitle)).atlas("control.music.downloadsMore")
        }
        .padding(.trailing, -MusicSpace.xs)
        .contextMenu { actions(t) }
    }

    private func content(_ t: MusicTrack) -> some View {
        HStack(spacing: MusicSpace.sm) {
            MusicArtwork(track: t, size: min(artSize, 64), corner: MusicCorner.control)
                .overlay {
                    if status == .failed {
                        RoundedRectangle(cornerRadius: MusicCorner.control, style: .continuous).fill(MusicTokens.scrim)
                        Image(systemName: "exclamationmark.triangle.fill").font(.subheadline).foregroundStyle(ColorTokens.danger)
                    }
                }
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: t.shownTitle).font(.system(.body, weight: .medium)).foregroundStyle(ColorTokens.textPrimary).lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                Text(verbatim: t.displayArtistLine).font(.footnote).foregroundStyle(ColorTokens.textSecondary).lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                if status == .failed, let why = MusicDownloadStatus.reason(item.state) {
                    Text(verbatim: why).font(.footnote).foregroundStyle(ColorTokens.danger).lineLimit(2)
                }
                if inProgress {
                    HStack(spacing: MusicSpace.xs) {
                        MusicDownloadLiveBar(meter: hub.downloads.meter(for: item.id))
                        Group {
                            if status == .active { MusicDownloadLivePercent(meter: hub.downloads.meter(for: item.id)) }
                            else { Text(verbatim: Localized.string(status.text)) }
                        }
                        .font(.caption).foregroundStyle(ColorTokens.textSecondary).lineLimit(1).fixedSize()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if status == .done {
                Image(systemName: "arrow.down.circle.fill").font(.subheadline).foregroundStyle(accent).accessibilityHidden(true)
            } else if status == .failed {
                Text(verbatim: Localized.string(status.text)).font(.caption).foregroundStyle(ColorTokens.danger).lineLimit(1)
            }
        }
        .padding(.vertical, 7)
        .frame(minHeight: 60)
    }

    @ViewBuilder private func actions(_ t: MusicTrack) -> some View {
        if status == .done {
            Button { activate() } label: { Label(Localized.string("Play offline"), systemImage: "play.fill") }
            Button(role: .destructive) { remove() } label: { Label(Localized.string("Remove download"), systemImage: "trash") }
        } else {
            if status == .failed {
                Button { hub.downloads.enqueue(t); UISelectionFeedbackGenerator().selectionChanged() } label: {
                    Label(Localized.string("Try again"), systemImage: "arrow.clockwise")
                }
            }
            Button(role: .destructive) { hub.downloads.cancel(item.id); UINotificationFeedbackGenerator().notificationOccurred(.warning) } label: {
                Label(Localized.string("Cancel download"), systemImage: "xmark.circle")
            }
        }
    }

    private func activate() {
        guard status == .done, let i = offline.firstIndex(of: track) else { return }
        hub.play(offline, at: i)
    }

    private func remove() {
        hub.downloads.remove(item.id)
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }

    private func spoken(_ t: MusicTrack) -> String {
        var parts = [t.shownTitle, t.displayArtistLine, Localized.string(status.text)]
        if status == .failed, let why = MusicDownloadStatus.reason(item.state) { parts.append(why) }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
#endif
