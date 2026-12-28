import Testing
import Foundation
@testable import Laydio

@Suite("Hostile lyric timestamps")
struct LyricTimestampFuzzTests {
    @Test func absurdTimesNeverCrashTheParsers() {
        let lrc = [
            "[offset:-9223372036854775808]\n[00:01.00] hello",
            "[153722867280913:00] x",
            "[00:99999999999999999999] x",
            "[offset:9223372036854775807]\n[00:01.00]a"
        ]
        for text in lrc { _ = MusicLyricsParsers.parseLRC(text) }
        for s in ["inf", "nan", "1e30", "-1e400s", "1e400s", "9223372036854775807", "99999999999999:59"] {
            _ = MusicTime.parseMs(s)
            _ = MusicLyricsIO.int64(s)
            _ = MusicLyricsIO.seconds(s)
        }
        #expect(MusicTime.parseMs("inf") == nil)
        #expect(MusicLyricsIO.int64("1e30") == nil)
        #expect(MusicTime.parseMs("1:02.5") == 62_500)
    }
}

@Suite("Automix key matching")
struct AutomixKeyMatchTests {
    @Test func aSemitoneOrTwoApartIsNotHarmonic() {
        #expect(!MusicAutomixPlanner.keysCompatible((0, false), (1, false)))
        #expect(!MusicAutomixPlanner.keysCompatible((0, false), (2, false)))
        #expect(MusicAutomixPlanner.keysCompatible((0, false), (7, false)))
        #expect(MusicAutomixPlanner.keysCompatible((0, false), (5, false)))
    }
}
