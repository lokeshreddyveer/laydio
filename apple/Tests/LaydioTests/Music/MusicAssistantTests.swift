import Testing
import Foundation
@testable import Laydio

@MainActor
@Suite("Music assistant actions") struct MusicAssistantTests {
    @Test func titlesReadWell() {
        #expect(MusicAssistantAction.play(query: "Kesariya", kind: "song", shuffle: true).title == "Shuffle “Kesariya” in Music")
        #expect(MusicAssistantAction.country("worldwide").title == "Show worldwide charts in Music")
        #expect(MusicAssistantAction.country("in").title == "Show the charts of IN in Music")
    }

    @Test func everyScreenNameMapsToASection() {
        for s in MusicAssistantAction.screens { #expect(MusicAssistantBridge.section(for: s) != nil, "\(s)") }
        #expect(MusicAssistantBridge.section(for: "nope") == nil)
    }
}
