import Foundation
import Testing
import CryptoKit
@testable import Laydio

/// The pairing and room handshakes built on CPace: what a wrong code, a replay, another version or another identity can and cannot do.
@Suite("Pairing and room handshakes")
struct MusicHandshakeTests {
    private let cn = Data(repeating: 1, count: 16), hn = Data(repeating: 2, count: 16)

    private func remote(_ controllerSecret: Data, _ hostSecret: Data, mode: MusicRemoteHandshake.Mode = .pair, controllerID: String = "c",
                        hostMode: MusicRemoteHandshake.Mode? = nil) throws -> (MusicRemoteHandshake.Keys, MusicRemoteHandshake.Keys) {
        let c = try MusicRemoteHandshake.exchange(mode: mode, secret: controllerSecret, controllerID: controllerID, hostID: "h", controllerNonce: cn, hostNonce: hn)
        let h = try MusicRemoteHandshake.exchange(mode: hostMode ?? mode, secret: hostSecret, controllerID: "c", hostID: "h", controllerNonce: cn, hostNonce: hn)
        return (try MusicRemoteHandshake.keys(c, peerShare: h.share, mode: mode, controller: true), try MusicRemoteHandshake.keys(h, peerShare: c.share, mode: hostMode ?? mode, controller: false))
    }

    private func same(_ a: SymmetricKey, _ b: SymmetricKey) -> Bool { a.withUnsafeBytes { Data($0) } == b.withUnsafeBytes { Data($0) } }

    @Test func theSameCodeGivesTheSameKeys() throws {
        let (c, h) = try remote(Data("123456".utf8), Data("123456".utf8))
        #expect(same(c.controllerToHost, h.controllerToHost) && same(c.hostToController, h.hostToController) && same(c.pairKey, h.pairKey))
        #expect(!same(c.controllerToHost, c.hostToController), "each direction has its own key")
    }

    @Test func aWrongCodeGivesDifferentKeys() throws {
        let (c, h) = try remote(Data("123456".utf8), Data("123457".utf8))
        #expect(!same(c.controllerToHost, h.controllerToHost) && !same(c.pairKey, h.pairKey))
    }

    @Test func aPairedKeyWorksAsThePasswordForLaterSessions() throws {
        let key = Data((0..<32).map { UInt8($0) })
        let (c, h) = try remote(key, key, mode: .session)
        #expect(same(c.controllerToHost, h.controllerToHost))
        var other = key; other[0] ^= 1
        let (c2, h2) = try remote(key, other, mode: .session)
        #expect(!same(c2.controllerToHost, h2.controllerToHost))
    }

    @Test func aRecordedRunDoesNotWorkInANewOne() throws {
        let old = try MusicRemoteHandshake.exchange(mode: .pair, secret: Data("123456".utf8), controllerID: "c", hostID: "h", controllerNonce: cn, hostNonce: hn)
        let fresh = try MusicRemoteHandshake.exchange(mode: .pair, secret: Data("123456".utf8), controllerID: "c", hostID: "h", controllerNonce: Data(repeating: 9, count: 16), hostNonce: hn)
        let replayed = try MusicRemoteHandshake.keys(fresh, peerShare: old.share, mode: .pair, controller: true)
        let hostSide = try MusicRemoteHandshake.keys(old, peerShare: fresh.share, mode: .pair, controller: false)
        #expect(!same(replayed.controllerToHost, hostSide.controllerToHost))
    }

    @Test func bothPartiesIdentitiesAreBoundIn() throws {
        let (c, h) = try remote(Data("123456".utf8), Data("123456".utf8), controllerID: "someone-else")
        #expect(!same(c.controllerToHost, h.controllerToHost))
    }

    @Test func aPairingRunAndASessionRunNeverShareKeys() throws {
        let secret = Data("123456".utf8)
        let (c, h) = try remote(secret, secret, mode: .pair, hostMode: .session)
        #expect(!same(c.controllerToHost, h.controllerToHost), "the mode is part of the exchange, so one cannot be passed off as the other")
    }

    @Test func aFakeHostLearnsOnlyWhetherItsOneGuessWasRight() throws {
        let truth = Data("424242".utf8)
        let victim = try MusicRemoteHandshake.exchange(mode: .pair, secret: truth, controllerID: "c", hostID: "h", controllerNonce: cn, hostNonce: hn)
        var matches = 0
        for guess in 0..<60 {
            let code = Data(String(format: "%06d", 424_200 + guess).utf8)
            let fake = try MusicRemoteHandshake.exchange(mode: .pair, secret: code, controllerID: "c", hostID: "h", controllerNonce: cn, hostNonce: hn)
            let v = try MusicRemoteHandshake.keys(victim, peerShare: fake.share, mode: .pair, controller: true)
            let f = try MusicRemoteHandshake.keys(fake, peerShare: victim.share, mode: .pair, controller: false)
            if same(v.controllerToHost, f.controllerToHost) { matches += 1 }
        }
        #expect(matches == 1, "only the one correct guess agrees")
    }

    // MARK: messages and versions

    @Test func aHelloOfAnotherVersionIsNotUnderstoodAndNeverAnswered() {
        let v1 = Data(#"{"v":1,"mode":"pair","deviceID":"a","name":"n","publicKey":"AAAA","nonce":"AAAA"}"#.utf8)
        #expect(throws: MusicRemoteError.unsupportedVersion) { try MusicRemoteHello.decode(v1) }
        let v3 = Data(#"{"v":3,"mode":"pair","deviceID":"a","name":"n","publicKey":"","nonce":"AAAAAAAAAAAAAAAAAAAAAA=="}"#.utf8)
        #expect(throws: MusicRemoteError.unsupportedVersion) { try MusicRemoteHello.decode(v3) }
    }

    @Test func theRefusalAVersionOneDeviceCanReadSaysToUpdate() throws {
        let obj = try #require(try JSONSerialization.jsonObject(with: MusicRemoteHello.refusalForVersionOne()) as? [String: Any])
        #expect(obj["v"] as? Int == 1)
        #expect((obj["error"] as? String)?.contains("Update both devices") == true)
        #expect(obj["deviceID"] != nil && obj["name"] != nil && obj["publicKey"] != nil && obj["nonce"] != nil && obj["mode"] != nil)
    }

    @Test func helloFieldsAreChecked() throws {
        func hello(_ key: Data, nonce: Data = Data(count: 16)) throws -> Data {
            try JSONEncoder().encode(MusicRemoteHello(mode: .pair, deviceID: "a", name: "n", publicKey: key, nonce: nonce))
        }
        _ = try MusicRemoteHello.decode(try hello(Data()))
        _ = try MusicRemoteHello.decode(try hello(Data(count: 32)))
        #expect(throws: MusicRemoteError.self) { try MusicRemoteHello.decode(try hello(Data(count: 31))) }
        #expect(throws: MusicRemoteError.self) { try MusicRemoteHello.decode(try hello(Data(), nonce: Data(count: 4))) }
        #expect(throws: MusicRemoteError.self) { try MusicRemoteHello.decode(Data(repeating: 0x20, count: MusicRemoteLimits.maxFrame + 1)) }
        #expect(throws: MusicRemoteError.self) { try MusicRemoteShare.decode(try JSONEncoder().encode(MusicRemoteShare(publicKey: Data(count: 5)))) }
        _ = try MusicRemoteShare.decode(try JSONEncoder().encode(MusicRemoteShare(publicKey: Data(count: 32))))
    }

    // MARK: handshake limits

    @Test func anAddressCannotHoldMoreThanTwoOpenHandshakes() {
        var g = MusicHandshakeGate()
        let first = g.admit(address: "a", now: 0), second = g.admit(address: "a", now: 0.1), third = g.admit(address: "a", now: 0.2)
        let other = g.admit(address: "b", now: 0.2)
        g.release(address: "a")
        let again = g.admit(address: "a", now: 0.3)
        #expect(first && second)
        #expect(!third, "a third unfinished handshake is refused")
        #expect(other, "another address is not affected")
        #expect(again)
    }

    @Test func anAddressCannotOpenConnectionsWithoutEnd() {
        var g = MusicHandshakeGate()
        var accepted = 0
        for i in 0..<30 { if g.admit(address: "a", now: Double(i) * 0.1) { accepted += 1; g.release(address: "a") } }
        let later = g.admit(address: "a", now: 20)
        #expect(accepted == MusicHandshakeGate.perAddressArrivals)
        #expect(later, "the window passes and it may try again")
    }

    @Test func theGateDoesNotGrowWithoutBound() {
        var g = MusicHandshakeGate()
        for i in 0..<2000 { let a = "10.0.\(i / 200).\(i % 200)"; if g.admit(address: a, now: Double(i)) { g.release(address: a) } }
        #expect(g.openCount == 0)
    }
}

@Suite("Room identity and join proof")
struct RoomJoinProofTests {
    @MainActor private func identity() -> MusicRoomIdentity { MusicRoomIdentity(store: MusicRemoteMemoryStore()) }

    @Test @MainActor func aGuestIdIsMadeFromItsKeyAndStaysTheSame() {
        let store = MusicRemoteMemoryStore()
        let a = MusicRoomIdentity(store: store), b = MusicRoomIdentity(store: store)
        #expect(a.deviceID == b.deviceID, "the key is kept, so the id is stable")
        #expect(a.deviceID.count == 32)
        #expect(identity().deviceID != a.deviceID)
    }

    @Test @MainActor func aProperJoinIsAccepted() throws {
        let me = identity()
        let binding = Data(repeating: 7, count: 32)
        let proof = try #require(me.joinProof(binding: binding, hostID: "host"))
        let m = MusicRoomMessage.join(id: me.deviceID, name: "Me", key: proof.key, sig: proof.sig)
        #expect(MusicRoomHandshake.verifiesJoin(m, binding: binding, hostID: "host"))
    }

    @Test @MainActor func aJoinCopiedIntoAnotherRunOrRoomIsRefused() throws {
        let me = identity()
        let proof = try #require(me.joinProof(binding: Data(repeating: 7, count: 32), hostID: "host"))
        let m = MusicRoomMessage.join(id: me.deviceID, name: "Me", key: proof.key, sig: proof.sig)
        #expect(!MusicRoomHandshake.verifiesJoin(m, binding: Data(repeating: 8, count: 32), hostID: "host"), "another run of the handshake")
        #expect(!MusicRoomHandshake.verifiesJoin(m, binding: Data(repeating: 7, count: 32), hostID: "other host"), "another host")
    }

    @Test @MainActor func repeatingSomeoneElsesIdWithYourOwnKeyIsRefused() throws {
        let victim = identity(), attacker = identity()
        let binding = Data(repeating: 7, count: 32)
        let proof = try #require(attacker.joinProof(binding: binding, hostID: "host"))
        let forged = MusicRoomMessage.join(id: victim.deviceID, name: "Victim", key: proof.key, sig: proof.sig)
        #expect(!MusicRoomHandshake.verifiesJoin(forged, binding: binding, hostID: "host"), "the id must be the one made from the key")
        let victimsKey = try #require(victim.joinProof(binding: binding, hostID: "host")).key
        let withVictimsKey = MusicRoomMessage.join(id: victim.deviceID, name: "Victim", key: victimsKey, sig: proof.sig)
        #expect(!MusicRoomHandshake.verifiesJoin(withVictimsKey, binding: binding, hostID: "host"), "and the signature must be made with it")
    }

    @Test @MainActor func anAttackerSigningTheVictimsIdWithItsOwnKeyIsRefused() throws {
        let victim = identity()
        let binding = Data(repeating: 7, count: 32)
        let own = Curve25519.Signing.PrivateKey()
        let sig = try own.signature(for: MusicRoomHandshake.joinPayload(binding: binding, guestID: victim.deviceID, hostID: "host"))
        let m = MusicRoomMessage.join(id: victim.deviceID, name: "Victim", key: own.publicKey.rawRepresentation, sig: sig)
        #expect(!MusicRoomHandshake.verifiesJoin(m, binding: binding, hostID: "host"), "a valid signature is not enough: the id must belong to the key")
    }

    @Test func aJoinWithMissingOrDamagedPartsIsRefused() {
        let binding = Data(repeating: 1, count: 32)
        var m = MusicRoomMessage(kind: .join); m.id = "x"
        #expect(!MusicRoomHandshake.verifiesJoin(m, binding: binding, hostID: "h"))
        m.key = Data(count: 32); m.sig = Data(count: 63)
        #expect(!MusicRoomHandshake.verifiesJoin(m, binding: binding, hostID: "h"))
    }

    @Test func aRoomHelloOfAnotherVersionIsRefused() throws {
        let v1 = Data(#"{"v":1,"deviceID":"a","name":"n","publicKey":"AAAA","nonce":"AAAA"}"#.utf8)
        #expect(throws: MusicRoomError.unsupportedVersion) { try MusicRoomHello.decode(v1) }
        let refusal = try #require(try JSONSerialization.jsonObject(with: MusicRoomHello.refusalForVersionOne()) as? [String: Any])
        #expect(refusal["v"] as? Int == 1)
        #expect((refusal["error"] as? String)?.contains("Update both devices") == true)
    }
}

@Suite("Peers of another version")
struct PeerVersionTests {
    private func peer(_ v: Int?) -> MusicPeer { MusicPeer(id: "a", name: "A", endpoint: .hostPort(host: "127.0.0.1", port: 9), version: v) }

    @Test func aPeerOfAnotherVersionIsNotConnectedTo() {
        #expect(peer(2).speaks(2))
        #expect(!peer(1).speaks(2))
        #expect(!peer(3).speaks(2))
        #expect(peer(nil).speaks(2), "a peer that does not say is tried, and the handshake itself refuses another version")
    }
}

@Suite("Window limiter")
struct WindowLimiterTests {
    @Test func allowsTheLimitThenRefusesUntilTheWindowPasses() {
        var l = MusicWindowLimiter(limit: 3, window: 30)
        let a = l.allow(at: 0), b = l.allow(at: 1), c = l.allow(at: 2), d = l.allow(at: 3)
        #expect(a && b && c)
        #expect(!d)
        let e = l.allow(at: 31)
        #expect(e)
    }
}

@Suite("Names in the handshake")
struct HandshakeNameTests {
    @Test func aNameChangedOnTheWayBreaksTheKeys() throws {
        let cn = MusicRemoteHandshake.randomNonce(), hn = MusicRemoteHandshake.randomNonce()
        let c = try MusicRemoteHandshake.exchange(mode: .pair, secret: Data("123456".utf8), controllerID: "c", hostID: "h", controllerNonce: cn, hostNonce: hn)
        let h = try MusicRemoteHandshake.exchange(mode: .pair, secret: Data("123456".utf8), controllerID: "c", hostID: "h", controllerNonce: cn, hostNonce: hn)
        let honest = try MusicRemoteHandshake.keys(c, peerShare: h.share, mode: .pair, controller: true, ownName: "Phone", peerName: "Kitchen Mac")
        let host = try MusicRemoteHandshake.keys(h, peerShare: c.share, mode: .pair, controller: false, ownName: "Kitchen Mac", peerName: "Phone")
        #expect(honest.controllerToHost.withUnsafeBytes { Data($0) } == host.controllerToHost.withUnsafeBytes { Data($0) })
        let c2 = try MusicRemoteHandshake.exchange(mode: .pair, secret: Data("123456".utf8), controllerID: "c", hostID: "h", controllerNonce: cn, hostNonce: hn)
        let h2 = try MusicRemoteHandshake.exchange(mode: .pair, secret: Data("123456".utf8), controllerID: "c", hostID: "h", controllerNonce: cn, hostNonce: hn)
        let renamed = try MusicRemoteHandshake.keys(c2, peerShare: h2.share, mode: .pair, controller: true, ownName: "Phone", peerName: "Evil Mac")
        let host2 = try MusicRemoteHandshake.keys(h2, peerShare: c2.share, mode: .pair, controller: false, ownName: "Kitchen Mac", peerName: "Phone")
        #expect(renamed.controllerToHost.withUnsafeBytes { Data($0) } != host2.controllerToHost.withUnsafeBytes { Data($0) })
    }
}

@MainActor @Suite("Paired devices from the first protocol")
struct LegacyPairedTests {
    @Test func aKeyFromTheFirstProtocolIsDroppedAndANewOneKept() throws {
        let store = MusicRemoteMemoryStore()
        let old = MusicPairedDevice(deviceID: "old", name: "Old", role: .controller, key: Data(count: 32), pairedAt: Date())
        let list = MusicPairedDevices(store: store)
        list.add(deviceID: "new", name: "New", role: .controller, key: Data(repeating: 1, count: 32))
        var all = list.devices; all.append(old)
        store.write("remote-paired-devices", try JSONEncoder().encode(all))
        let reloaded = MusicPairedDevices(store: store)
        #expect(reloaded.record("old", role: .controller) == nil)
        #expect(reloaded.record("new", role: .controller) != nil)
    }
}

@Suite("Connection budget")
struct ConnectionBudgetTests {
    @Test func idleHandshakesCannotTakeTheSeatsOfEstablishedSessions() {
        #expect(MusicHandshakeGate.hasRoom(handshaking: 3, established: 3, maxHandshakes: 4, maxEstablished: 4))
        #expect(!MusicHandshakeGate.hasRoom(handshaking: 4, established: 0, maxHandshakes: 4, maxEstablished: 4), "handshake budget is full")
        #expect(!MusicHandshakeGate.hasRoom(handshaking: 0, established: 4, maxHandshakes: 4, maxEstablished: 4), "no seat left")
        // Four idle sockets leave all four seats for controllers: the total is the two budgets, not one shared number.
        #expect(MusicHandshakeGate.hasRoom(handshaking: 3, established: 0, maxHandshakes: 4, maxEstablished: 4))
    }
}
