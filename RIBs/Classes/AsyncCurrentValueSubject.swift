import Foundation

/// A lightweight AsyncStream-based subject that holds the latest value and
/// immediately yields it to new subscribers, then yields subsequent values.
public final class AsyncCurrentValueSubject<Value> {
    private var continuations: [AsyncStream<Value>.Continuation] = []
    private let lock = NSLock()
    private var finished = false
    private(set) public var value: Value

    public init(_ value: Value) {
        self.value = value
    }

    public var stream: AsyncStream<Value> {
        AsyncStream { continuation in
            lock.lock()
            if finished {
                lock.unlock()
                continuation.finish()
                return
            }
            continuations.append(continuation)
            let current = value
            lock.unlock()

            // Immediately yield the current value to new subscribers.
            continuation.yield(current)
        }
    }

    public func send(_ newValue: Value) {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }
        value = newValue
        let targets = continuations
        lock.unlock()
        for c in targets {
            _ = c.yield(newValue)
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
