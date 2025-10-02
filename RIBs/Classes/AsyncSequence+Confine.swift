import Foundation

/// AsyncSequence extensions to confine an upstream sequence to an interactor scope lifecycle.
public extension AsyncSequence {

    /// Confines the sequence to the lifecycle of the given interactor scope.
    /// - Note: Values produced while inactive are ignored, but the latest value is cached.
    ///         When the scope becomes active, the latest cached value (if any) is yielded once,
    ///         and then subsequent values are yielded while active.
    func confined(to interactorScope: InteractorScope) -> AsyncStream<Element> {
        AsyncStream { continuation in
            let lock = NSLock()
            var latest: Element?
            var isActive = interactorScope.isActive

            // This stream is known to be non-throwing (AsyncStream<Bool>).
            let activenessTask = Task {
                for await active in interactorScope.isActiveStream {
                    lock.lock()
                    isActive = active
                    let cached = latest
                    lock.unlock()

                    if active, let cached {
                        _ = continuation.yield(cached)
                    }
                }
                // If the activeness stream finishes, we also finish this confined stream.
                continuation.finish()
            }

            // The upstream `self` can be a throwing AsyncSequence. Handle errors.
            let valuesTask = Task {
                do {
                    for try await value in self {
                        lock.lock()
                        latest = value
                        let active = isActive
                        lock.unlock()

                        if active {
                            _ = continuation.yield(value)
                        }
                    }
                    // Upstream finished normally: we don't auto-finish here because activeness may still toggle.
                    // The confined stream will be finished when the activeness stream finishes.
                } catch {
                    // If upstream throws, finish this confined stream.
                    continuation.finish()
                }
            }

            continuation.onTermination = { @Sendable _ in
                activenessTask.cancel()
                valuesTask.cancel()
            }
        }
    }
}
