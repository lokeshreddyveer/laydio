import Foundation
import CryptoKit

// CPace, the balanced password-authenticated key exchange chosen by the IRTF's Crypto Forum Research Group
// (draft-irtf-cfrg-cpace, cipher suite CPACE-X25519-SHA512). Used for the six-digit pairing and room codes: the code never leaves the
// device and cannot be tested offline by someone who only watches or answers the handshake; each connection lets a guesser test exactly
// one code.
//
// The group operations are CryptoKit's own X25519. What CryptoKit does not offer is the map from the password to a curve point
// (Elligator 2, RFC 9380), so that one step uses the small field-arithmetic type below. Both are checked against the draft's published
// test vectors in the unit tests.

enum MusicPake {
    static let dsi = Data("CPace255".utf8)
    static let dsiISK = Data("CPace255_ISK".utf8)
    static let sInBytes = 128   // SHA-512 input block

    enum Failure: Error, Equatable { case badPoint, lowOrder }

    // MARK: string helpers (draft appendix A)

    static func prependLen(_ data: Data) -> Data {
        var length = data.count, out = Data()
        while true {
            if length < 128 { out.append(UInt8(length)) } else { out.append(UInt8(length & 0x7f) + 0x80) }
            length >>= 7
            if length == 0 { break }
        }
        return out + data
    }

    static func lvCat(_ parts: Data...) -> Data { parts.reduce(Data()) { $0 + prependLen($1) } }

    /// For the initiator/responder setting: the initiator's message first, then the responder's.
    static func transcriptIR(_ ya: Data, _ ada: Data, _ yb: Data, _ adb: Data) -> Data { lvCat(ya, ada) + lvCat(yb, adb) }

    static func generatorString(prs: Data, ci: Data, sid: Data) -> Data {
        let pad = max(0, sInBytes - 1 - prependLen(prs).count - prependLen(dsi).count)
        return lvCat(dsi, prs, Data(count: pad), ci, sid)
    }

    // MARK: the generator

    /// The point both sides derive from the password, as an encoded u-coordinate.
    static func generator(prs: Data, ci: Data, sid: Data) -> Data {
        let hash = Data(SHA512.hash(data: generatorString(prs: prs, ci: ci, sid: sid)).prefix(32))
        let r = Field25519(littleEndian: hash)        // the top bit is ignored, as RFC 7748's decodeUCoordinate does
        return elligator2(r).littleEndianBytes
    }

    /// RFC 9380's Elligator 2 map for Curve25519 (non-square Z = 2), keeping only the u-coordinate.
    static func elligator2(_ r: Field25519) -> Field25519 {
        let a = Field25519(486662)
        let one = Field25519(1), two = Field25519(2)
        let v = (Field25519.zero - a) * (one + two * r.squared()).inverted()
        let epsilon = (v.squared() * v + a * v.squared() + v).legendre()   // 1, -1, or 0
        let halfA = Field25519(243331)
        return epsilon * v - (one - epsilon) * halfA
    }

    // MARK: one side of an exchange

    struct Exchange {
        private let scalar: Curve25519.KeyAgreement.PrivateKey
        /// The message to send: g^y, 32 bytes.
        let share: Data
        private let sid: Data

        /// `scalar` is for tests; real use leaves it nil and a fresh random one is taken.
        init(prs: Data, ci: Data, sid: Data, scalar: Data? = nil) throws {
            let g = generator(prs: prs, ci: ci, sid: sid)
            let key = try scalar.map { try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: $0) } ?? Curve25519.KeyAgreement.PrivateKey()
            self.scalar = key
            self.sid = sid
            self.share = try Self.multiply(key, g)
        }

        private static func multiply(_ key: Curve25519.KeyAgreement.PrivateKey, _ u: Data) throws -> Data {
            guard u.count == 32, let peer = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: u),
                  let shared = try? key.sharedSecretFromKeyAgreement(with: peer) else { throw Failure.lowOrder }
            let bytes = shared.withUnsafeBytes { Data($0) }
            // An all-zero result means the other side sent a low-order point: the exchange is abandoned.
            guard bytes.contains(where: { $0 != 0 }) else { throw Failure.lowOrder }
            return bytes
        }

        /// The 64-byte intermediate session key once the other side's share has arrived. `initiator` says which share came first.
        func sessionKey(peerShare: Data, ownAssociated: Data, peerAssociated: Data, initiator: Bool) throws -> Data {
            guard peerShare.count == 32 else { throw Failure.badPoint }
            let k = try Self.multiply(scalar, peerShare)
            let transcript = initiator
                ? transcriptIR(share, ownAssociated, peerShare, peerAssociated)
                : transcriptIR(peerShare, peerAssociated, share, ownAssociated)
            return Data(SHA512.hash(data: lvCat(dsiISK, sid, k) + transcript))
        }
    }
}

/// The keys one run of the exchange gives, one per direction, and a value both sides can sign or compare to bind something else to this run.
struct MusicPakeKeys: Sendable {
    let initiatorToResponder: SymmetricKey
    let responderToInitiator: SymmetricKey
    /// Kept by both devices after a first pairing, to prove themselves later (the pairing code is not reused).
    let longTerm: SymmetricKey
    /// Different for every run and the same on both sides.
    let binding: Data
}

extension MusicPake {
    /// Everything that must match on both sides for the keys to match: the protocol and mode, both parties' ids, and a session id built
    /// from a fresh value from each side (so a recorded run can never be played again).
    static func context(label: String, initiatorID: String, responderID: String, initiatorNonce: Data, responderNonce: Data) -> (ci: Data, sid: Data) {
        (lvCat(Data(label.utf8), Data(initiatorID.utf8), Data(responderID.utf8)), initiatorNonce + responderNonce)
    }

    static func keys(from isk: Data, label: String) -> MusicPakeKeys {
        let ikm = SymmetricKey(data: isk)
        func derive(_ name: String) -> SymmetricKey {
            HKDF<SHA256>.deriveKey(inputKeyMaterial: ikm, salt: Data(label.utf8), info: Data(name.utf8), outputByteCount: 32)
        }
        let binding = derive("binding").withUnsafeBytes { Data($0) }
        return MusicPakeKeys(initiatorToResponder: derive("i2r"), responderToInitiator: derive("r2i"), longTerm: derive("long-term"), binding: binding)
    }
}

// MARK: field arithmetic modulo 2^255 - 19

/// Just enough arithmetic for the password-to-point map: four 64-bit limbs, fully reduced after every operation. The loops run for a fixed
/// number of steps whatever the value, so the work does not depend on the password.
struct Field25519: Equatable {
    var l: (UInt64, UInt64, UInt64, UInt64)

    static let p: (UInt64, UInt64, UInt64, UInt64) = (0xffff_ffff_ffff_ffed, 0xffff_ffff_ffff_ffff, 0xffff_ffff_ffff_ffff, 0x7fff_ffff_ffff_ffff)
    static let zero = Field25519(limbs: (0, 0, 0, 0))

    static func == (a: Field25519, b: Field25519) -> Bool { a.l.0 == b.l.0 && a.l.1 == b.l.1 && a.l.2 == b.l.2 && a.l.3 == b.l.3 }

    private init(limbs: (UInt64, UInt64, UInt64, UInt64)) { l = limbs }
    init(_ small: UInt64) { l = (small, 0, 0, 0) }

    /// 32 bytes, least significant first; bit 255 is dropped and the rest reduced.
    init(littleEndian data: Data) {
        var w = [UInt64](repeating: 0, count: 4)
        for (i, byte) in data.prefix(32).enumerated() { w[i / 8] |= UInt64(byte) << UInt64(8 * (i % 8)) }
        w[3] &= 0x7fff_ffff_ffff_ffff
        self = Field25519.reduced((w[0], w[1], w[2], w[3]))
    }

    var littleEndianBytes: Data {
        var out = Data()
        for limb in [l.0, l.1, l.2, l.3] { for s in 0..<8 { out.append(UInt8((limb >> UInt64(8 * s)) & 0xff)) } }
        return out
    }

    /// Subtracts p when the value is p or more (a value below 2^256 needs at most two rounds).
    private static func reduced(_ v: (UInt64, UInt64, UInt64, UInt64)) -> Field25519 {
        var x = [v.0, v.1, v.2, v.3]
        for _ in 0..<2 {
            let pp = [p.0, p.1, p.2, p.3]
            var d = [UInt64](repeating: 0, count: 4)
            var borrow: UInt64 = 0
            for i in 0..<4 {
                let (r1, b1) = x[i].subtractingReportingOverflow(pp[i])
                let (r2, b2) = r1.subtractingReportingOverflow(borrow)
                d[i] = r2; borrow = (b1 ? 1 : 0) | (b2 ? 1 : 0)
            }
            // borrow == 0 means x >= p: take the difference. Chosen with a mask, not a branch.
            let mask = 0 &- (1 &- borrow)
            for i in 0..<4 { x[i] = (d[i] & mask) | (x[i] & ~mask) }
        }
        return Field25519(limbs: (x[0], x[1], x[2], x[3]))
    }

    static func + (a: Field25519, b: Field25519) -> Field25519 {
        let x = [a.l.0, a.l.1, a.l.2, a.l.3], y = [b.l.0, b.l.1, b.l.2, b.l.3]
        var s = [UInt64](repeating: 0, count: 4)
        var carry: UInt64 = 0
        for i in 0..<4 {
            let (r1, c1) = x[i].addingReportingOverflow(y[i])
            let (r2, c2) = r1.addingReportingOverflow(carry)
            s[i] = r2; carry = (c1 ? 1 : 0) | (c2 ? 1 : 0)
        }
        // Both inputs are below p < 2^255, so the sum fits in 256 bits (carry is 0).
        return reduced((s[0], s[1], s[2], s[3]))
    }

    static func - (a: Field25519, b: Field25519) -> Field25519 {
        // a - b = a + (p - b); p - b is computed for b < p, and equals p (reduced to 0 by +) when b is 0.
        let pp = [p.0, p.1, p.2, p.3], y = [b.l.0, b.l.1, b.l.2, b.l.3]
        var d = [UInt64](repeating: 0, count: 4)
        var borrow: UInt64 = 0
        for i in 0..<4 {
            let (r1, b1) = pp[i].subtractingReportingOverflow(y[i])
            let (r2, b2) = r1.subtractingReportingOverflow(borrow)
            d[i] = r2; borrow = (b1 ? 1 : 0) | (b2 ? 1 : 0)
        }
        return a + Field25519(limbs: (d[0], d[1], d[2], d[3]))
    }

    static func * (a: Field25519, b: Field25519) -> Field25519 {
        let x = [a.l.0, a.l.1, a.l.2, a.l.3], y = [b.l.0, b.l.1, b.l.2, b.l.3]
        var t = [UInt64](repeating: 0, count: 9)
        for i in 0..<4 {
            var carry: UInt64 = 0
            for j in 0..<4 {
                let (hi, lo) = x[i].multipliedFullWidth(by: y[j])
                let (s1, c1) = lo.addingReportingOverflow(t[i + j])
                let (s2, c2) = s1.addingReportingOverflow(carry)
                t[i + j] = s2
                carry = hi &+ (c1 ? 1 : 0) &+ (c2 ? 1 : 0)
            }
            t[i + 4] = carry
        }
        // 2^256 = 38 (mod p): fold the high four limbs onto the low four.
        var r = [UInt64](repeating: 0, count: 5)
        var carry: UInt64 = 0
        for i in 0..<4 {
            let (hi, lo) = t[i + 4].multipliedFullWidth(by: 38)
            let (s1, c1) = lo.addingReportingOverflow(t[i])
            let (s2, c2) = s1.addingReportingOverflow(carry)
            r[i] = s2
            carry = hi &+ (c1 ? 1 : 0) &+ (c2 ? 1 : 0)
        }
        r[4] = carry
        // r[4] is at most about 38 + 1; fold it once more (r[4] * 38 fits in one limb).
        var carry2 = r[4] &* 38
        for i in 0..<4 {
            let (s, c) = r[i].addingReportingOverflow(carry2)
            r[i] = s
            carry2 = c ? 1 : 0
        }
        // A last carry out means the value wrapped past 2^256: add 38 again (the low limbs are then tiny, so this cannot carry).
        r[0] = r[0] &+ carry2 &* 38
        return reduced((r[0], r[1], r[2], r[3]))
    }

    func squared() -> Field25519 { self * self }

    /// self^e for a fixed public exponent, given as little-endian limbs. The same steps run for every base.
    private func power(_ e: [UInt64]) -> Field25519 {
        var result = Field25519(1)
        for limb in e.reversed() {
            for bit in stride(from: 63, through: 0, by: -1) {
                result = result.squared()
                let product = result * self
                let take = (limb >> UInt64(bit)) & 1
                let mask = 0 &- take
                result = Field25519(limbs: (
                    (product.l.0 & mask) | (result.l.0 & ~mask), (product.l.1 & mask) | (result.l.1 & ~mask),
                    (product.l.2 & mask) | (result.l.2 & ~mask), (product.l.3 & mask) | (result.l.3 & ~mask)))
            }
        }
        return result
    }

    /// 1/self, by Fermat (p - 2). Zero stays zero.
    func inverted() -> Field25519 {
        power([0xffff_ffff_ffff_ffeb, 0xffff_ffff_ffff_ffff, 0xffff_ffff_ffff_ffff, 0x7fff_ffff_ffff_ffff])
    }

    /// 1 for a non-zero square, -1 for a non-square, 0 for 0 (self^((p-1)/2)).
    func legendre() -> Field25519 {
        power([0xffff_ffff_ffff_fff6, 0xffff_ffff_ffff_ffff, 0xffff_ffff_ffff_ffff, 0x3fff_ffff_ffff_ffff])
    }
}
