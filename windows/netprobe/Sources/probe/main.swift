import Foundation
import FoundationNetworking

func say(_ s: String) { FileHandle.standardOutput.write(Data((s + "\n").utf8)) }

final class Listener: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    let name: String
    var done: CheckedContinuation<Void, Never>?
    init(_ name: String) { self.name = name }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        say("\(name): head \((response as? HTTPURLResponse)?.statusCode ?? -1)"); completionHandler(.allow)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) { say("\(name): \(data.count) bytes") }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        say("\(name): complete \(error.map { String(describing: $0) } ?? "ok")"); done?.resume(); done = nil
    }
}

let url = URL(string: "https://itunes.apple.com/search?term=daft+punk&limit=2")!
func finish(_ name: String, _ work: @escaping @Sendable () async -> Void) async {
    say("== \(name)")
    let flag = Flag()
    Task.detached { await work(); flag.set() }
    for _ in 0..<150 { if flag.isSet { return }; try? await Task.sleep(nanoseconds: 100_000_000) }
    say("\(name): HUNG")
}
final class Flag: @unchecked Sendable {
    private let lock = NSLock(); private var value = false
    func set() { lock.lock(); value = true; lock.unlock() }
    var isSet: Bool { lock.lock(); defer { lock.unlock() }; return value }
}

await finish("completion handler") {
    await withCheckedContinuation { c in
        URLSession(configuration: .ephemeral).dataTask(with: url) { d, r, e in
            say("handler: \(d?.count ?? -1) bytes \(e.map { String(describing: $0) } ?? "ok")"); c.resume()
        }.resume()
    }
}
await finish("session delegate") {
    let l = Listener("session")
    let s = URLSession(configuration: .ephemeral, delegate: l, delegateQueue: nil)
    await withCheckedContinuation { c in l.done = c; s.dataTask(with: url).resume() }
}
await finish("task delegate") {
    let l = Listener("task")
    let s = URLSession(configuration: .ephemeral)
    await withCheckedContinuation { c in l.done = c; let t = s.dataTask(with: url); t.delegate = l; t.resume() }
}
await finish("configured like the app") {
    let c = URLSessionConfiguration.ephemeral
    c.httpMaximumConnectionsPerHost = 4
    c.timeoutIntervalForRequest = 15
    do { let (d, _) = try await URLSession(configuration: c).data(from: url); say("app config: \(d.count) bytes") } catch { say("app config: \(error)") }
}
