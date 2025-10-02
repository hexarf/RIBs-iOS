//
//  Licensed under the Apache License, Version 2.0
//

import Foundation

/// The base protocol of all workers that perform a self-contained piece of logic.
///
/// `Worker`s are always bound to an `Interactor`. A `Worker` can only start if its bound `Interactor` is active.
/// It is stopped when its bound interactor is deactivated.
public protocol Working: AnyObject {

    /// Starts the `Worker`.
    ///
    /// If the bound `InteractorScope` is active, this method starts the `Worker` immediately. Otherwise the `Worker`
    /// will start when its bound `Interactor` scope becomes active.
    ///
    /// - parameter interactorScope: The interactor scope this worker is bound to.
    func start(_ interactorScope: InteractorScope)

    /// Stops the worker.
    ///
    /// Unlike `start`, this method always stops the worker immediately.
    func stop()

    /// Indicates if the worker is currently started.
    var isStarted: Bool { get }

    /// The lifecycle of this worker.
    ///
    /// Subscription to this stream always immediately returns the last event. This stream terminates after the
    /// `Worker` is deallocated.
    var isStartedStream: AsyncStream<Bool> { get }
}

/// The base `Worker` implementation.
open class Worker: Working {

    /// Indicates if the `Worker` is started.
    public final var isStarted: Bool {
        isStartedSubject.value
    }

    /// The lifecycle stream of this `Worker`.
    public final var isStartedStream: AsyncStream<Bool> {
        isStartedSubject.stream
    }

    /// Initializer.
    public init() {
        // No-op
    }

    /// Starts the `Worker`.
    public final func start(_ interactorScope: InteractorScope) {
        guard !isStarted else {
            return
        }

        stop()

        isStartedSubject.send(true)

        // Create a separate scope struct to avoid passing the given scope instance (to prevent retain cycles).
        let weakInteractorScope = WeakInteractorScope(sourceScope: interactorScope)
        bind(to: weakInteractorScope)
    }

    /// Called when the the worker has started.
    ///
    /// Subclasses should override this method and implement any logic that they would want to execute when the `Worker` starts.
    ///
    /// - parameter interactorScope: The interactor scope this `Worker` is bound to.
    open func didStart(_ interactorScope: InteractorScope) {
        // No-op
    }

    /// Stops the worker.
    public final func stop() {
        guard isStarted else {
            return
        }

        isStartedSubject.send(false)
        executeStop()
    }

    /// Called when the worker has stopped.
    ///
    /// Subclasses should override this method and implement any cleanup logic that they might want to execute when the `Worker` stops.
    open func didStop() {
        // No-op
    }

    // MARK: - Private

    private let isStartedSubject = AsyncCurrentValueSubject<Bool>(false)
    fileprivate var taskBag: TaskBag?
    private var interactorBindingTask: Task<Void, Never>?

    private func bind(to interactorScope: InteractorScope) {
        unbindInteractor()

        interactorBindingTask = Task { [weak self] in
            guard let self else { return }
            for await isActive in interactorScope.isActiveStream {
                if isActive {
                    if self.isStarted {
                        self.executeStart(interactorScope)
                    }
                } else {
                    self.executeStop()
                }
            }
        }
    }

    private func executeStart(_ interactorScope: InteractorScope) {
        taskBag = TaskBag()
        didStart(interactorScope)
    }

    private func executeStop() {
        taskBag?.cancelAll()
        taskBag = nil
        didStop()
    }

    private func unbindInteractor() {
        interactorBindingTask?.cancel()
        interactorBindingTask = nil
    }

    deinit {
        stop()
        unbindInteractor()
        isStartedSubject.finish()
    }
}

fileprivate class WeakInteractorScope: InteractorScope {

    weak var sourceScope: InteractorScope?

    var isActive: Bool {
        return sourceScope?.isActive ?? false
    }

    var isActiveStream: AsyncStream<Bool> {
        if let stream = sourceScope?.isActiveStream {
            return stream
        } else {
            return AsyncStream { continuation in
                continuation.yield(false)
                continuation.finish()
            }
        }
    }

    fileprivate init(sourceScope: InteractorScope) {
        self.sourceScope = sourceScope
    }
}
