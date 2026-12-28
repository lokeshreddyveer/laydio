import Testing
import Foundation
@testable import Laydio

/// Lyric lines follow the reader's text size on iPhone and iPad, but never grow past what fits.
struct LyricsDynamicTypeTests {
    @Test func theDefaultSizeLeavesLyricsAsDesigned() {
        #expect(MusicDynamicTypeScale.factor(1) == 1)
    }

    @Test func largerTextMakesLyricsLargerUpToACeiling() {
        #expect(MusicDynamicTypeScale.factor(1.3) == 1.3)
        #expect(MusicDynamicTypeScale.factor(3.1) == MusicDynamicTypeScale.ceiling, "the largest accessibility size is held")
    }

    @Test func smallerTextNeverShrinksLyricsBelowTheDesign() {
        #expect(MusicDynamicTypeScale.factor(0.8) == 1)
    }
}
