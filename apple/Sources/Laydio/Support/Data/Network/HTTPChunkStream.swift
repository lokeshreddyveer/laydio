import Foundation

/// A response body as the network delivers it: whole `Data` chunks from a data-task delegate, instead of `URLSession.AsyncBytes`, whose iterator
/// costs one async step per byte (measured 0.50 s per 20 MB in Debug against 0.008 s in bulk).
///
/// - Bounded: when more than `highWater` bytes wait unread, the task is suspended and resumed once the reader has drained below `lowWater`, so a
///   fast network never piles a whole file into memory ahead of a slow reader (the audio proxy's client, a disk write).
/// - Cancellable: cancelling the reading task, or the reader leaving the loop early (its iterator is released), cancels the network task.
/// - Redirects follow the same rules as the rest of the client: the caller's address check, then `RedirectPolicy.next` (an https-to-http move refused, secrets dropped
///   off-origin, plain-HTTP public addresses asked for over HTTPS).
final class HTTPChunkStream: NSObject, URLSessionDataDelegate, AsyncSequence, @unchecked Sendable {
    typealias Element = Data

    static let highWater = 1 << 20
    static let lowWater = 256 << 10

    private let lock = NSLock()
    private var queue: [Data] = []
    private var head = 0
    private var buffered = 0
    private var suspended = false
    private var finished = false
    private var failure: Error?
    private var waiter: CheckedContinuation<Data?, Error>?
    private var response: URLResponse?
    private var responseWaiter: CheckedContinuation<URLResponse, Error>?
    private var task: URLSessionDataTask?
    private let allowRedirect: (@Sendable (URL) -> Bool)?

    private init(allowRedirect: (@Sendable (URL) -> Bool)?) { self.allowRedirect = allowRedirect }

    /// Starts the request and returns once the response head has arrived (or the request failed before it).
    static func open(_ request: URLRequest, session: URLSession, allowRedirect: (@Sendable (URL) -> Bool)? = nil) async throws -> (HTTPChunkStream, URLResponse) {
        let stream = HTTPChunkStream(allowRedirect: allowRedirect)
#if canImport(Darwin)
        let task = session.dataTask(with: request)
        task.delegate = stream
#else
        // Off Apple platforms a task's own delegate is never called (the request just waits), so each request gets a session that listens.
        let task = URLSession(configuration: session.configuration, delegate: stream, delegateQueue: nil).dataTask(with: request)
#endif
        stream.lock.withLock { stream.task = task }
        let response = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<URLResponse, Error>) in
                stream.lock.lock()
                if let r = stream.response { stream.lock.unlock(); c.resume(returning: r); return }
                if let e = stream.failure { stream.lock.unlock(); c.resume(throwing: e); return }
                stream.responseWaiter = c
                stream.lock.unlock()
                task.resume()
            }
        } onCancel: { task.cancel() }
        return (stream, response)
    }

    /// Stops the transfer (the reader is done early). Idempotent.
    func cancel() { lock.withLock { task }?.cancel() }

    // MARK: AsyncSequence

    final class AsyncIterator: AsyncIteratorProtocol {
        private let stream: HTTPChunkStream
        init(_ stream: HTTPChunkStream) { self.stream = stream }
        deinit { stream.cancelIfUnfinished() }
        func next() async throws -> Data? { try await stream.next() }
    }

    func makeAsyncIterator() -> AsyncIterator { AsyncIterator(self) }

    private func cancelIfUnfinished() {
        let t: URLSessionDataTask? = lock.withLock { finished ? nil : task }
        t?.cancel()
    }

    fileprivate func next() async throws -> Data? {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Data?, Error>) in
                lock.lock()
                if head < queue.count {
                    let d = queue[head]
                    queue[head] = Data(); head += 1
                    if head > 64 && head * 2 > queue.count { queue.removeFirst(head); head = 0 }
                    buffered -= d.count
                    let resumeTask = suspended && buffered < Self.lowWater ? task : nil
                    if resumeTask != nil { suspended = false }
                    lock.unlock()
                    resumeTask?.resume()
                    c.resume(returning: d)
                    return
                }
                if let failure { lock.unlock(); c.resume(throwing: failure); return }
                if finished { lock.unlock(); c.resume(returning: nil); return }
                waiter = c
                let resumeTask = suspended ? task : nil
                if resumeTask != nil { suspended = false }
                lock.unlock()
                resumeTask?.resume()
            }
        } onCancel: { [weak self] in self?.cancel() }
    }

    // MARK: URLSessionDataDelegate

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        lock.lock()
        self.response = response
        let w = responseWaiter; responseWaiter = nil
        lock.unlock()
        completionHandler(.allow)
        w?.resume(returning: response)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        if let w = waiter {
            waiter = nil
            lock.unlock()
            w.resume(returning: data)
            return
        }
        queue.append(data)
        buffered += data.count
        let suspendTask = !suspended && buffered > Self.highWater ? task : nil
        if suspendTask != nil { suspended = true }
        lock.unlock()
        suspendTask?.suspend()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
#if !canImport(Darwin)
        session.finishTasksAndInvalidate()   // lets go of this request's own session, which holds this object
#endif
        lock.lock()
        finished = true
        if let error { failure = error }
        let rw = responseWaiter; responseWaiter = nil
        let w = head < queue.count ? nil : waiter
        if w != nil { waiter = nil }
        self.task = nil                      // the task holds this object as its delegate; nothing holds the task after this
        lock.unlock()
        if let rw { rw.resume(throwing: error ?? URLError(.badServerResponse)) }
        if let w { if let error { w.resume(throwing: error) } else { w.resume(returning: nil) } }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        if let allowRedirect, let u = request.url, !allowRedirect(u) { completionHandler(nil); return }
        completionHandler(RedirectPolicy.next(request, after: task.originalRequest ?? request))
    }
}
