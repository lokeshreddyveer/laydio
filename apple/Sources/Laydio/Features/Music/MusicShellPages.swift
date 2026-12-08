import SwiftUI

// The two places the shell adds beside Listen Now, Search and Library. The pages themselves live in MusicExploreView.swift and MusicRadioView.swift;
// both show only what the person's own sources and library already hold.

/// Explore: charts and new releases for a country, languages, and every mood and genre as a cover tile.
struct MusicExplorePage: View {
    @Bindable var hub: MusicHub
    var body: some View { ExploreScreen(hub: hub) }
}

/// Radio: start an endless mix from a song, an artist or a genre you already know. Nothing is invented; with no songs yet, the page says how to get some.
struct MusicRadioPage: View {
    @Bindable var hub: MusicHub
    var body: some View {
        #if os(iOS)
        // iPhone and iPad: live internet radio beside the song stations.
        LaydioRadioScreen(hub: hub)
        #else
        MusicRadioView(hub: hub)
        #endif
    }
}
