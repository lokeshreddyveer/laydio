import Foundation
#if canImport(Network)
import Network
#endif

/// How the device is connected right now.
enum NetworkLink: Equatable, Sendable { case none, wifi, cellular, wired, other }

/// Watches the device's connection. Cheap: the system tells it when something changes, and it does nothing in between.
@MainActor final class NetworkWatch {
    private(set) var link: NetworkLink = .other          // assumed online until the system says otherwise
    var isOnline: Bool { link != .none }
    var onChange: (_ old: NetworkLink, _ new: NetworkLink) -> Void = { _, _ in }
#if canImport(Network)
    private let monitor = NWPathMonitor()
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        monitor.pathUpdateHandler = { [weak self] path in
            let next = NetworkWatch.link(of: path)
            Task { @MainActor in self?.apply(next) }
        }
        monitor.start(queue: DispatchQueue(label: "com.laydio.music.networkwatch", qos: .utility))
    }

#else
    /// Off Apple platforms the host app watches the connection and reports it here.
    func start() {}
    func report(_ next: NetworkLink) { apply(next) }
#endif

    private var seenFirst = false

    private func apply(_ next: NetworkLink) {
        // The system's first answer is the starting state, not a change: nothing was disturbed, so nothing should restart.
        if !seenFirst { seenFirst = true; link = next; return }
        let old = link
        guard next != old else { return }
        link = next
        onChange(old, next)
    }

#if canImport(Network)
    nonisolated static func link(of path: NWPath) -> NetworkLink {
        guard path.status == .satisfied else { return .none }
        if path.usesInterfaceType(.wifi) { return .wifi }
        if path.usesInterfaceType(.cellular) { return .cellular }
        if path.usesInterfaceType(.wiredEthernet) { return .wired }
        return .other
    }
#endif
}
