import Foundation
import Network
@testable import Laydio

/// Loopback-only fixtures: nothing here listens on a real interface, advertises, or touches the Keychain, UserDefaults or real paired devices.

@MainActor func eventually(_ seconds: Double = 8, _ condition: @MainActor () -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        if condition() { return true }
        try? await Task.sleep(nanoseconds: 5_000_000)
    }
    return condition()
}

func loopbackEndpoint(_ port: UInt16) -> NWEndpoint { .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!) }

/// A connection that speaks raw frames, so a test can say things a real device never would.
@MainActor final class RawPeer {
    let transport: MusicRemoteTransport
    private(set) var frames: [Data] = []
    private(set) var closed = false
    private(set) var ready = false

    init(port: UInt16) {
        transport = MusicRemoteTransport(connection: NWConnection(to: loopbackEndpoint(port), using: MusicRemoteNetwork.tcpParameters()))
        transport.onReady = { [weak self] in self?.ready = true }
        transport.onFrame = { [weak self] f in self?.frames.append(f) }
        transport.onClosed = { [weak self] _ in self?.closed = true }
        transport.start()
    }

    func send(_ data: Data) { transport.send(data) }
    func send(_ text: String) { transport.send(Data(text.utf8)) }
    func close() { transport.close(nil) }
}

@MainActor final class FakeRemotePlayer: MusicRemoteControllable {
    var commands: [String] = []
    func remoteSnapshot() -> MusicRemoteState { .idle }
    func remotePlay() { commands.append("play") }
    func remotePause() { commands.append("pause") }
    func remoteNext() { commands.append("next") }
    func remotePrevious() { commands.append("previous") }
    func remoteSeek(to seconds: TimeInterval) { commands.append("seek") }
    func remoteSetVolume(_ volume: Float) { commands.append("volume") }
    func remotePlayQueue(_ tracks: [MusicTrack], startAt: Int) { commands.append("queue") }
}

@MainActor final class LoopbackClock { var now = Date(timeIntervalSince1970: 2_000_000) }

/// A loopback listener that accepts connections and never says anything: a device that does not answer.
@MainActor final class SilentListener {
    private let listener: NWListener
    private var held: [NWConnection] = []
    private(set) var port: UInt16 = 0

    init() throws {
        let params = MusicRemoteNetwork.tcpParameters()
        params.requiredInterfaceType = .loopback
        listener = try NWListener(using: params)
        listener.newConnectionHandler = { [weak self] c in
            c.start(queue: .main)
            MainActor.assumeIsolated { self?.held.append(c) }
        }
        listener.stateUpdateHandler = { [weak self, listener] state in
            if case .ready = state { MainActor.assumeIsolated { self?.port = listener.port?.rawValue ?? 0 } }
        }
        listener.start(queue: .main)
    }

    func waitUntilListening() async -> Bool { await eventually { self.port != 0 } }
    func stop() { listener.cancel(); held.forEach { $0.cancel() }; held = [] }
}
