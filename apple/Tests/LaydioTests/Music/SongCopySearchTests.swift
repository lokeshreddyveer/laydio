import Testing
@testable import Laydio

@Suite("Song page: copy search")
struct SongCopySearchTests {
    @Test func aSearchStartsFromIdleAndAgainAfterAnEmptyOne() {
        #expect(MusicSongLoad.idle.canSearchCopies(foundNothing: false))
        #expect(MusicSongLoad.loaded.canSearchCopies(foundNothing: true))
    }

    @Test func aRunningSearchOrAFruitfulOneIsNotRestarted() {
        #expect(!MusicSongLoad.loading.canSearchCopies(foundNothing: false))
        #expect(!MusicSongLoad.loading.canSearchCopies(foundNothing: true))
        #expect(!MusicSongLoad.loaded.canSearchCopies(foundNothing: false))
    }
}
