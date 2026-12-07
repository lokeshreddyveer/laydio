import SwiftUI

/// Keys for the rows of a playlist that may hold the same song twice: the song's id and which time it appears.
enum LaydioReorderKeys {
    struct Item { let key: String; let track: MusicTrack }
    static func keyed(_ tracks: [MusicTrack]) -> [Item] {
        var seen: [String: Int] = [:]
        return tracks.map { t in
            let n = seen[t.uid, default: 0]
            seen[t.uid] = n + 1
            return Item(key: "\(t.uid)#\(n)", track: t)
        }
    }
}

#if os(iOS)

/// Reordering one of the person's own playlists by touch: the system list with its drag handles, each move saved as it is made (the playlist page
/// behind shows it at once), and Undo after Done puts the whole order back as it was when the sheet opened.
struct LaydioPlaylistReorderSheet: View {
    let hub: MusicHub
    let id: UUID
    let close: () -> Void
    @State private var before: [MusicTrack]?
    @State private var moves = 0

    var body: some View {
        NavigationStack {
            Group {
                if let p = hub.library.playlist(id: id) {
                    List {
                        ForEach(LaydioReorderKeys.keyed(p.tracks), id: \.key) { item in
                            HStack(spacing: 12) {
                                MusicCoverImage(thumbs: item.track.thumbnails, size: 40, corner: 6).artwork(of: .derive(item.track))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: item.track.title).font(.body).lineLimit(1)
                                    Text(verbatim: item.track.displayArtistLine).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                            .accessibilityElement(children: .combine)
                        }
                        .onMove { from, to in
                            hub.library.move(from: from, to: to, in: id)
                            moves += 1
                        }
                    }
                    .listStyle(.plain)
                    .environment(\.editMode, .constant(.active))
                    .sensoryFeedback(.selection, trigger: moves)
                } else {
                    ContentUnavailableView(Localized.string("Playlist not found"), systemImage: "music.note.list")
                }
            }
            .navigationTitle(Localized.string("Reorder Songs"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(Localized.string("Done")) { finish() } }
            }
        }
        .onAppear { if before == nil { before = hub.library.playlist(id: id)?.tracks } }
    }

    private func finish() {
        if moves > 0, let before {
            let h = hub, pid = id
            MusicToasts.shared.show(Localized.string("Moved. Undo to put it back."), kind: .success, actionTitle: Localized.string("Undo")) {
                h.library.replaceTracks(before, in: pid)
                MusicAnnouncer.shared.announce(Localized.string("Undone"))
            }
        }
        close()
    }
}

#endif
