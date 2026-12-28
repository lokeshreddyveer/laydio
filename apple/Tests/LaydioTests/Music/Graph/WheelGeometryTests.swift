import Testing
import CoreGraphics
@testable import Laydio

@Suite("Relationship wheel geometry")
struct WheelGeometryTests {
    @Test func everyNodeStaysInsideAPhoneWidthWheel() {
        for count in 1...12 {
            let g = MusicRelationshipWheel.geometry(side: 343, count: count)
            #expect(g.radius + g.nodeWidth / 2 <= 343 / 2, "count \(count)")
        }
    }

    @Test func aFewNodesOnAWideWheelKeepTheFullWidth() {
        let g = MusicRelationshipWheel.geometry(side: 440, count: 5, maxNode: 104)
        #expect(g.nodeWidth == 104)
    }

    @Test func manyNodesNarrowButNeverBelowTheMinimum() {
        let g = MusicRelationshipWheel.geometry(side: 343, count: 30)
        #expect(g.nodeWidth == 64)
    }
}
