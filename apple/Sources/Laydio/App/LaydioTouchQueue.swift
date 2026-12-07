import SwiftUI

/// The touch queue's sections by absolute row index, so a move or a removal names the row the player knows. On screen they run in play order:
/// History, Now Playing, Up Next (Play next rows first, then the album or playlist the person chose), then Autoplay, each autoplay row saying why it is there.
struct LaydioQueueLayout: Equatable {
    var history: [Int] = []
    var upNext: [Int] = []
    var autoplay: [Int] = []

    init(rows: [MusicQueue.Entry], current: Int?) {
        guard let c = current else { upNext = Array(rows.indices); return }
        for i in rows.indices {
            if i < c { history.append(i) }
            else if i > c { if rows[i].auto { autoplay.append(i) } else { upNext.append(i) } }
        }
    }

    /// The player's final index for a move inside one section (`onMove` gives a destination offset in the section's own list).
    static func target(section: [Int], from: Int, toOffset: Int) -> (from: Int, to: Int)? {
        guard section.indices.contains(from) else { return nil }
        let final = toOffset > from ? toOffset - 1 : toOffset
        guard final != from, section.indices.contains(final) else { return nil }
        return (section[from], section[final])
    }
}

#if os(iOS)
/// The queue on iPhone and iPad: what is playing, what comes next, what Autoplay added and why, and what already played.
/// Tap a row to play it; swipe left to remove, right for Play Next (or Keep on an autoplay row); Edit to drag rows into a new order.
/// Shuffle, Repeat and the Autoplay switch sit at the top, each with its state in words for VoiceOver.
struct LaydioTouchQueue: View {
    let hub: MusicHub
    var accent: Color = ColorTokens.accent
    @State private var editing = false
    enum Tab { case next, history }
    @State private var tab: Tab = .next
    @State private var moved = 0

    private var player: MusicPlayer { hub.player }
    private var locked: Bool { hub.room.controlsLocked || player.isRoomGuest }

    var body: some View {
        let rows = player.rows
        let layout = LaydioQueueLayout(rows: rows, current: player.index)
        VStack(spacing: 0) {
            controls
            List {
                switch tab {
                case .next:
                    if layout.upNext.isEmpty && layout.autoplay.isEmpty {
                        Text(Localized.string("Nothing else is queued.")).font(.subheadline).foregroundStyle(Color.white.opacity(0.5))
                            .listRowBackground(Color.clear).listRowSeparator(.hidden)
                    }
                    ForEach(layout.upNext, id: \.self) { i in row(rows[i], at: i) }
                        .onMove { from, to in move(layout.upNext, from, to) }
                        .onDelete { set in remove(layout.upNext, set) }
                    autoplaySection(rows, layout.autoplay)
                case .history:
                    let past = Array(layout.history.suffix(50))
                    if past.isEmpty {
                        Text(Localized.string("Nothing has played yet.")).font(.subheadline).foregroundStyle(Color.white.opacity(0.5))
                            .listRowBackground(Color.clear).listRowSeparator(.hidden)
                    }
                    ForEach(Array(past.reversed()), id: \.self) { i in row(rows[i], at: i, played: true).moveDisabled(true) }
                        .onDelete { set in remove(Array(past.reversed()), set) }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.editMode, .constant(editing ? .active : .inactive))
            .onChange(of: locked) { _, now in if now { editing = false } } // a host taking control ends a local edit
            .sensoryFeedback(.selection, trigger: moved)
        }
        .foregroundStyle(Color.white)
        .tint(accent)
    }

    // MARK: controls

    private var controls: some View {
        VStack(spacing: 12) {
            HStack(spacing: 4) {
                tabButton(Localized.string("Playing Next"), .next)
                tabButton(Localized.string("History"), .history)
            }
            .padding(3).background(Color.white.opacity(0.09), in: Capsule())
            HStack {
                Text(Localized.string("Queue")).font(.title3.weight(.heavy))
                Spacer()
                if player.canUndoQueueEdit {
                    Button { player.undoQueueEdit() } label: { Image(systemName: "arrow.uturn.backward").frame(width: 44, height: 44) }
                        .accessibilityLabel(Localized.string("Undo"))
                }
                if tab == .next {
                    Button(Localized.string("Clear")) { player.clearUpcoming() }
                        .font(.body.weight(.medium)).foregroundStyle(Color.white.opacity(0.6))
                        .frame(minWidth: 44, minHeight: 44)
                        .disabled(LaydioQueueLayout(rows: player.rows, current: player.index).upNext.isEmpty)
                }
                Menu {
                    Button(editing ? Localized.string("Done") : Localized.string("Edit"), systemImage: "arrow.up.arrow.down") { withAnimation { editing.toggle() } }
                    Button(Localized.string("Remove autoplay songs"), systemImage: "infinity", role: .destructive) { player.clearAutoAdded() }
                        .disabled(!player.rows.contains { $0.auto })
                    if let back = player.backTitle {
                        Button(Localized.string("Back to %@", back), systemImage: "arrow.uturn.left") { player.restorePreviousQueue() }
                    }
                } label: {
                    Image(systemName: "ellipsis").font(.body.weight(.bold)).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(Localized.string("Queue options"))
            }
            .disabled(locked)
            if locked {
                Text(Localized.string("The host controls the queue.")).font(.footnote).foregroundStyle(Color.white.opacity(0.6))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 6)
    }

    private func tabButton(_ title: String, _ t: Tab) -> some View {
        let on = tab == t
        return Button { withAnimation(.smooth(duration: 0.2)) { tab = t } } label: {
            Text(verbatim: title).font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 38)
                .foregroundStyle(on ? Color.white : Color.white.opacity(0.65))
                .background(on ? Color.white.opacity(0.18) : .clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: on)
    }

    private var repeatTitle: String {
        switch player.repeatMode { case .off, .all: Localized.string("Repeat"); case .one: Localized.string("Repeat one") }
    }

    // MARK: sections

    @ViewBuilder private func autoplaySection(_ rows: [MusicQueue.Entry], _ idx: [Int]) -> some View {
        let on = hub.library.settings.endlessPlayback
        Section {
            ForEach(idx, id: \.self) { i in row(rows[i], at: i) }
                .onMove { from, to in move(idx, from, to) }
                .onDelete { set in remove(idx, set) }
            if !on {
                Text(Localized.string("Autoplay is off. Music stops after the last song in the queue."))
                    .font(.footnote).foregroundStyle(Color.white.opacity(0.55))
                    .listRowBackground(Color.clear).listRowSeparator(.hidden)
            } else if idx.isEmpty {
                Text(Localized.string("When the queue runs low, Autoplay adds songs in the same language, by the same composer and singers, then similar music."))
                    .font(.footnote).foregroundStyle(Color.white.opacity(0.55))
                    .listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
        } header: {
            HStack(spacing: 6) {
                Image(systemName: "infinity").font(.caption.weight(.heavy))
                header(Localized.string("Autoplay"))
            }
        }
    }

    private func header(_ s: String) -> some View {
        Text(verbatim: s).font(.subheadline.weight(.semibold)).foregroundStyle(Color.white.opacity(0.6))
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: rows

    private func row(_ e: MusicQueue.Entry, at i: Int, playing: Bool = false, played: Bool = false) -> some View {
        let t = e.track
        let failed = player.failedUIDs.contains(t.uid)
        return Button { if !playing { player.jump(to: i) } } label: {
            HStack(spacing: 12) {
                MusicCoverImage(thumbs: t.thumbnails, size: 46, corner: 6, pixelHint: 138).artwork(of: .derive(t))
                    .overlay {
                        if playing {
                            Image(systemName: player.isPlaying ? "waveform" : "pause.fill").font(.callout.weight(.bold)).foregroundStyle(.white)
                                .symbolEffect(.variableColor.iterative, isActive: player.isPlaying)
                                .frame(width: 46, height: 46).background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: t.title).font(.body.weight(playing ? .heavy : .semibold)).lineLimit(1)
                        .foregroundStyle(playing ? accent : Color.white.opacity(played ? 0.55 : 1))
                    subtitle(e, failed: failed)
                }
                Spacer(minLength: 0)
                if e.queued { badge(Localized.string("Next")) }
            }
            .contentShape(Rectangle())
            .frame(minHeight: 52)
        }
        .buttonStyle(.plain)
        .disabled(locked)
        .listRowBackground(playing ? Color.white.opacity(0.08) : Color.clear)
        .listRowSeparatorTint(Color.white.opacity(0.08))
        .swipeActions(edge: .trailing) {
            if !playing, !locked {
                Button(role: .destructive) { player.remove(at: i) } label: { Label(Localized.string("Remove"), systemImage: "trash") }
            }
        }
        .swipeActions(edge: .leading) {
            if !playing, !played, !locked {
                if e.auto {
                    Button { player.keepRow(id: e.id) } label: { Label(Localized.string("Keep"), systemImage: "pin") }.tint(accent)
                } else {
                    Button { player.moveToPlayNext(from: i) } label: { Label(Localized.string("Play Next"), systemImage: "text.line.first.and.arrowtriangle.forward") }.tint(accent)
                }
            }
        }
        .contextMenu {
            if !playing, !locked {
                Button(Localized.string("Play Now"), systemImage: "play") { player.jump(to: i) }
                if !played { Button(Localized.string("Play Next"), systemImage: "text.line.first.and.arrowtriangle.forward") { player.moveToPlayNext(from: i) } }
                if e.auto { Button(Localized.string("Keep in Queue"), systemImage: "pin") { player.keepRow(id: e.id) } }
                Button(Localized.string("Remove from Queue"), systemImage: "trash", role: .destructive) { player.remove(at: i) }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(playing ? .isSelected : [])
        .accessibilityHint(playing ? "" : Localized.string("Plays this song"))
    }

    @ViewBuilder private func subtitle(_ e: MusicQueue.Entry, failed: Bool) -> some View {
        if failed, let why = player.failureReason(for: e.track.uid) {
            Label(why, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(ColorTokens.danger).lineLimit(1)
        } else if e.auto, let reason = e.reason {
            Text(verbatim: e.track.displayArtistLine + " · " + reason).font(.footnote).foregroundStyle(Color.white.opacity(0.55)).lineLimit(1)
        } else {
            Text(verbatim: e.track.displayArtistLine).font(.footnote).foregroundStyle(Color.white.opacity(0.6)).lineLimit(1)
        }
    }

    private func badge(_ s: String) -> some View {
        Text(verbatim: s).font(.caption2.weight(.heavy)).textCase(.uppercase)
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(accent.opacity(0.22), in: LaydioCapsule())
            .foregroundStyle(accent)
    }

    // MARK: edits

    private func move(_ section: [Int], _ from: IndexSet, _ to: Int) {
        guard let f = from.first, let m = LaydioQueueLayout.target(section: section, from: f, toOffset: to) else { return }
        player.moveUpcoming(from: m.from, to: m.to)
        moved += 1
    }

    /// Removes from the end first, so the earlier indices stay valid.
    private func remove(_ section: [Int], _ set: IndexSet) {
        for k in set.sorted(by: >) where section.indices.contains(k) { player.remove(at: section[k]) }
    }
}
#endif
