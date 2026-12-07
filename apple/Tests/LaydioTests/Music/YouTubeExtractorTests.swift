import Foundation
import Testing
@testable import Laydio

// Offline tests for the extractor pieces: client table and order, whole-file probe ranges and playability classification.

@Suite struct YouTubeExtractorTests {
    // MARK: client table and order

    @Test func tableHasTheCurrentWholeFileClients() {
        let t = YTMClientTable.builtIn
        #expect(t[.iosProducer]?.clientName == "IOS_PRODUCER")
        #expect(t[.iosProducer]?.clientID == "92")
        #expect(t[.iosProducer]?.clientVersion == "0.147.945")
        #expect(t[.visionOS]?.clientVersion == "1.02")
        #expect(t[.tvSamsung]?.osName == "Tizen")
        #expect(t[.androidVR]?.clientVersion == "1.65.10")
        #expect(t[.iosProducer]?.useWebPoTokens == false)
    }

    @Test func guestOrderPutsWholeFileClientsFirstAndCappedOnesLast() {
        let o = YTMClientOrder.guest
        #expect(o.first == .visionOS)
        #expect(o.firstIndex(of: .iosProducer)! < o.firstIndex(of: .ios)!)
        #expect(o.firstIndex(of: .iosProducer)! < o.firstIndex(of: .androidVR)!)
        #expect(o.suffix(2) == [.ios, .androidVR])
        #expect(!o.contains(.tvSamsung))
    }

    @Test func probeReadsStartBoundaryMiddleAndTail() {
        let r = YTMClientOrder.probeRanges(length: 3_000_000)
        #expect(r.count == 4)
        #expect(r[0].lowerBound == 0)
        #expect(r[1].lowerBound == 1_048_576)
        #expect(r[2].lowerBound == 1_500_000)
        #expect(r[3] == 2_999_744...2_999_999)
        // A small file has no boundary probe, and an empty one has none at all.
        #expect(YTMClientOrder.probeRanges(length: 500_000).count == 3)
        #expect(YTMClientOrder.probeRanges(length: 0).isEmpty)
        #expect(YTMClientOrder.probeRanges(length: 100).allSatisfy { $0.upperBound <= 99 })
    }

    // MARK: playability

    @Test func classifiesTheAnswersSeenLive() {
        #expect(YouTubePlayability.from(status: "OK", reason: nil) == .playable)
        #expect(YouTubePlayability.from(status: "LOGIN_REQUIRED", reason: "Sign in to confirm you’re not a bot") == .botCheck)
        #expect(YouTubePlayability.from(status: "UNPLAYABLE", reason: "Sign in to confirm you're not a bot.") == .botCheck)
        #expect(YouTubePlayability.from(status: "UNPLAYABLE", reason: "The page needs to be reloaded.") == .tokenRequired)
        #expect(YouTubePlayability.from(status: "LOGIN_REQUIRED", reason: "Please sign in") == .signInRequired)
        #expect(YouTubePlayability.from(status: "ERROR", reason: "This video is unavailable") == .unavailable(.removed))
        #expect(YouTubePlayability.from(status: "AGE_VERIFICATION_REQUIRED", reason: nil) == .ageRestricted)
        #expect(YouTubePlayability.from(status: "UNPLAYABLE", reason: "This video is not available in your country") == .unavailable(.regionLocked))
        #expect(YouTubePlayability.from(status: "UNPLAYABLE", reason: "Available with Music Premium") == .unavailable(.premiumOnly))
    }

    @Test func onlyUnchangeableCausesBecomeVerdicts() {
        #expect(YouTubePlayability.botCheck.verdict == nil)
        #expect(YouTubePlayability.tokenRequired.verdict == nil)
        #expect(YouTubePlayability.signInRequired.verdict == nil)
        #expect(YouTubePlayability.ageRestricted.verdict == .ageRestricted)
        #expect(YouTubePlayability.unavailable(.removed).verdict == .removed)
        #expect(YouTubePlayability.botCheck.isRetryable && !YouTubePlayability.unavailable(.removed).isRetryable)
    }
    // Laydio: the entry-point discovery, attestation, UMP and streaming-request tests are gone with the components they tested (see MIGRATION.md).
}
