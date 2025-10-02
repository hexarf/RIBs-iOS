import Foundation

/// A lightweight AsyncStream-based subject that just passes values through
/// (no current value, no replay).
public final class AsyncPassthroughSubject<Value> {
    private var continuations: [AsyncStream<Value>.Continuation] = []
    private let lock = NSLock()
    private var finished = false

    public init() {}

    public var stream: AsyncStream<Value> {
        AsyncStream { continuation in
            lock.lock()
            if finished {
                lock.unlock()
                continuation.finish()
                return
            }
            continuations.append(continuation)
            lock.unlock()
        }
    }

    public func send(_ value: Value) {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }
        let targets = continuations
        lock.unlock()
        for c in targets {
            _ = c.yield(value)
        }
    }

    public func finish() {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }
        finished = true
        let targets = continuations
        continuations.removeAll()
        lock.unlock()
        for c in targets {
            c.finish()
        }
    }
}
