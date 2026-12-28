import Foundation
import Testing
import CryptoKit
@testable import Laydio

private func hex(_ s: String) -> Data {
    let c = Array(s.filter { !$0.isWhitespace })
    return Data(stride(from: 0, to: c.count, by: 2).map { UInt8(String(c[$0...$0 + 1]), radix: 16)! })
}

/// The published test vectors of draft-irtf-cfrg-cpace (version 21), cipher suite X25519 with SHA-512, appendix A and B.
@Suite("CPace test vectors")
struct MusicPakeVectorTests {
    let prs = Data("Password".utf8)
    let ci = hex("0b415f696e69746961746f720b425f726573706f6e646572")
    let sid = hex("7e4b4791d6a8ef019b936c79fb7f2c57")

    @Test func lengthPrefixesMatchTheDraft() {
        #expect(MusicPake.prependLen(Data()) == hex("00"))
        #expect(MusicPake.prependLen(Data("1234".utf8)) == hex("0431323334"))
        #expect(MusicPake.prependLen(Data(0..<127)).prefix(2) == hex("7f00"))
        #expect(MusicPake.prependLen(Data(0..<128)).prefix(3) == hex("800100"))
        #expect(MusicPake.lvCat(Data("1234".utf8), Data("5".utf8), Data(), Data("678".utf8)) == hex("043132333401350003363738"))
        #expect(MusicPake.transcriptIR(Data("123".utf8), Data("PartyA".utf8), Data("234".utf8), Data("PartyB".utf8)) == hex("03313233065061727479410332333406506172747942"))
    }

    @Test func theGeneratorStringIsPaddedToABlock() {
        let s = MusicPake.generatorString(prs: prs, ci: ci, sid: sid)
        #expect(s.count == 170)
        #expect(s.prefix(11) == hex("0843506163653235350850") .prefix(11))
    }

    @Test func theGeneratorMatches() {
        #expect(MusicPake.generator(prs: prs, ci: ci, sid: sid) == hex("d04bf6d41f6a289632a2e929fa29bebd51092512a7829fdde7d314b62f05a73f"))
    }

    @Test func theSharesAndSessionKeyMatch() throws {
        let a = try MusicPake.Exchange(prs: prs, ci: ci, sid: sid, scalar: hex("21b4f4bd9e64ed355c3eb676a28ebedaf6d8f17bdc365995b319097153044080"))
        let b = try MusicPake.Exchange(prs: prs, ci: ci, sid: sid, scalar: hex("848b0779ff415f0af4ea14df9dd1d3c29ac41d836c7808896c4eba19c51ac40a"))
        #expect(a.share == hex("1d13c89278cdadd826f6d8d7f887701430f8380ddc17611cdd6dc989ce0c9f32"))
        #expect(b.share == hex("248cccf6d5cdc3646f0ad593f9e6cef4e69d4945f8372e623512ecea32185623"))
        let adA = Data("ADa".utf8), adB = Data("ADb".utf8)
        let expected = hex("6e19b875f7a561d6b3ca3dbb9ef42ac55de3e717881018204b8922b4d5e53bb2aa82c300bea7b65d2b671da71922ddf6472301b79bc270adfa8bf413285f2263")
        #expect(try a.sessionKey(peerShare: b.share, ownAssociated: adA, peerAssociated: adB, initiator: true) == expected)
        #expect(try b.sessionKey(peerShare: a.share, ownAssociated: adB, peerAssociated: adA, initiator: false) == expected)
    }

    @Test func aWrongPasswordGivesADifferentKey() throws {
        let a = try MusicPake.Exchange(prs: prs, ci: ci, sid: sid)
        let b = try MusicPake.Exchange(prs: Data("Passw0rd".utf8), ci: ci, sid: sid)
        let ka = try a.sessionKey(peerShare: b.share, ownAssociated: Data(), peerAssociated: Data(), initiator: true)
        let kb = try b.sessionKey(peerShare: a.share, ownAssociated: Data(), peerAssociated: Data(), initiator: false)
        #expect(ka != kb)
    }

    @Test func aDifferentSessionIdGivesADifferentKey() throws {
        let a = try MusicPake.Exchange(prs: prs, ci: ci, sid: sid)
        let b = try MusicPake.Exchange(prs: prs, ci: ci, sid: hex("00112233445566778899aabbccddeeff"))
        let ka = try a.sessionKey(peerShare: b.share, ownAssociated: Data(), peerAssociated: Data(), initiator: true)
        let kb = try b.sessionKey(peerShare: a.share, ownAssociated: Data(), peerAssociated: Data(), initiator: false)
        #expect(ka != kb)
    }

    @Test func lowOrderSharesAbortTheExchange() throws {
        let a = try MusicPake.Exchange(prs: prs, ci: ci, sid: sid)
        // u0, u1, u2, u3, u4, u5 and u7 of the draft's appendix B.1.10 must trigger the abort.
        let bad = ["0000000000000000000000000000000000000000000000000000000000000000",
                   "0100000000000000000000000000000000000000000000000000000000000000",
                   "ecffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f",
                   "e0eb7a7c3b41b8ae1656e3faf19fc46ada098deb9c32b1fd866205165f49b800",
                   "5f9c95bca3508c24b1d0b1559c83ef5b04445cc4581c8e86d8224eddd09f1157",
                   "edffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f",
                   "eeffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f"]
        for u in bad {
            #expect(throws: MusicPake.Failure.self) { try a.sessionKey(peerShare: hex(u), ownAssociated: Data(), peerAssociated: Data(), initiator: true) }
        }
    }

    @Test func aShareOfTheWrongLengthIsRefused() throws {
        let a = try MusicPake.Exchange(prs: prs, ci: ci, sid: sid)
        #expect(throws: MusicPake.Failure.self) { try a.sessionKey(peerShare: Data(count: 31), ownAssociated: Data(), peerAssociated: Data(), initiator: true) }
    }
}

@Suite("Field arithmetic modulo 2^255 - 19")
struct Field25519Tests {
    @Test func multiplicationAndInverseAgree() {
        var x = Field25519(littleEndian: hex("03998087bdb1a2617bbe25ef5a7c18cd4f84f902328701790958755ee4aed153"))
        for _ in 0..<20 {
            #expect(x * x.inverted() == Field25519(1))
            x = x * x + Field25519(7)
        }
    }

    @Test func subtractionWrapsAndZeroIsStable() {
        let a = Field25519(5), b = Field25519(9)
        #expect(a - b + b == a)
        #expect(Field25519.zero - Field25519.zero == Field25519.zero)
        #expect((Field25519.zero - Field25519(1)).littleEndianBytes == hex("ecffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f"))
    }

    @Test func squaresAndNonSquaresAreTold() {
        #expect(Field25519(4).legendre() == Field25519(1))
        #expect(Field25519(2).legendre() == Field25519.zero - Field25519(1), "2 is not a square mod 2^255-19")
        #expect(Field25519.zero.legendre() == Field25519.zero)
    }

    @Test func aKnownProductMatches() {
        // (p - 1)^2 = 1 (mod p), and (p - 1) * 2 = p - 2.
        let minusOne = Field25519.zero - Field25519(1)
        #expect(minusOne * minusOne == Field25519(1))
        #expect((minusOne * Field25519(2)).littleEndianBytes == hex("ebffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f"))
    }
}
