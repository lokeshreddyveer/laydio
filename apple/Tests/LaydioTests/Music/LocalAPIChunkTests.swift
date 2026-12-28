import Foundation
import Testing
@testable import Laydio

@Suite struct LocalAPIChunkTests {
    private let head = "POST /v1/command HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: 15\r\n\r\n"

    @Test func aRequestSplitAcrossReadsIsCompleteOnlyOnceTheBodyHasArrived() {
        var data = Data(head.utf8)
        #expect(!MusicLocalAPIRouter.isComplete(data), "headers only, body still to come")
        data.append(Data("{\"name\":".utf8))
        #expect(!MusicLocalAPIRouter.isComplete(data))
        data.append(Data("\"next\"}".utf8))
        #expect(MusicLocalAPIRouter.isComplete(data))
    }

    @Test func aRequestWithoutABodyIsCompleteAtTheBlankLine() {
        #expect(!MusicLocalAPIRouter.isComplete(Data("GET /v1/state HTTP/1.1\r\nHost: x\r\n".utf8)))
        #expect(MusicLocalAPIRouter.isComplete(Data("GET /v1/state HTTP/1.1\r\nHost: x\r\n\r\n".utf8)))
    }
}
