import Testing
import CoreGraphics
@testable import Laydio

@Suite("Flow rows")
struct FlowRowsTests {
    @Test func aChildWiderThanTheRowIsCutToTheRow() {
        #expect(MusicFlowRows.width(ideal: 500, maxWidth: 300) == 300)
        #expect(MusicFlowRows.width(ideal: 120, maxWidth: 300) == 120)
    }

    @Test func childrenWrapAndNothingPassesTheTrailingEdge() {
        let sizes = [CGSize(width: 120, height: 20), CGSize(width: 120, height: 20), CGSize(width: 120, height: 20)]
        let laid = MusicFlowRows.place(sizes, maxWidth: 300, spacing: 10)
        #expect(laid.frames[1].maxX <= 300)
        #expect(laid.frames[2].minX == 0 && laid.frames[2].minY == 30)
        #expect(laid.size == CGSize(width: 250, height: 50))
    }

    @Test func aClampedLongChipSitsOnItsOwnRowWithinTheWidth() {
        let clamped = MusicFlowRows.width(ideal: 600, maxWidth: 320)
        let laid = MusicFlowRows.place([CGSize(width: 80, height: 20), CGSize(width: clamped, height: 20), CGSize(width: 60, height: 20)], maxWidth: 320, spacing: 8)
        #expect(laid.frames.allSatisfy { $0.maxX <= 320 })
        #expect(laid.frames[1].minX == 0)
    }

    @Test func centeredRowsCentreShorterChildren() {
        let laid = MusicFlowRows.place([CGSize(width: 50, height: 40), CGSize(width: 50, height: 20)], maxWidth: 300, spacing: 4, centered: true)
        #expect(laid.frames[1].minY == 10)
    }
}
