//
//  Copyright (c) 2017. Uber Technologies
//  Licensed under the Apache License, Version 2.0 (the "License");
//

import Foundation
import UIKit

/// Protocol defining the activeness of an interactor's scope.
public protocol InteractorScope: AnyObject {

    /// Indicates if the interactor is active.
    var isActive: Bool { get }

    /// The lifecycle of this interactor.
    ///
    /// - note: Subscription to this stream always immediately returns the last event.
    ///   This stream terminates after the interactor is deallocated.
    var isActiveStream: AsyncStream<Bool> { get }
}

/// The base protocol for all interactors.
public protocol Interactable: InteractorScope {

    /// Activate this interactor.
    ///
    /// - note: This method is internally invoked by the corresponding router. Application code should never explicitly invoke this method.
    func activate()

    /// Deactivate this interactor.
    ///
    /// - note: This method is internally invoked by the corresponding router. Application code should never explicitly invoke this method.
    func deactivate()
}

/// An `Interactor` defines a unit of business logic that corresponds to a router unit.
///
/// An `Interactor` has a lifecycle driven by its owner router. When the corresponding router is attached to its
/// parent, its interactor becomes active. And when the router is detached from its parent, its `Interactor` resigns
/// active.
///
/// An `Interactor` should only perform its business logic when it's currently active.
open class Interactor: Interactable {

    /// Indicates if the interactor is active.
    public final var isActive: Bool {
        isActiveSubject.value
    }

    /// A stream notifying on the lifecycle of this interactor.
    public final var isActiveStream: AsyncStream<Bool> {
        isActiveSubject.stream
    }

    /// Initializer.
    public init() {
        // No-op
    }

    /// Activate the `Interactor`.
    ///
    /// - note: This method is internally invoked by the corresponding router. Application code should never explicitly invoke this method.
    public final func activate() {
        guard !isActive else {
            return
        }

        activenessTasks = TaskBag()
        isActiveSubject.send(true)
        didBecomeActive()
    }

    /// The interactor did become active.
    ///
    /// - note: This method is driven by the attachment of this interactor's owner router. Subclasses should override this method to setup subscriptions and initial states.
    open func didBecomeActive() {
        // No-op
    }

    /// Deactivate this `Interactor`.
    ///
    /// - note: This method is internally invoked by the corresponding router. Application code should never explicitly invoke this method.
    public final func deactivate() {
        guard isActive else {
            return
        }

        willResignActive()

        activenessTasks?.cancelAll()
        activenessTasks = nil

        isActiveSubject.send(false)
    }

    /// Called when the `Interactor` will resign the active state.
    ///
    /// This method is driven by the detachment of this interactor's owner router. Subclasses should override this
    /// method to cleanup any resources and states of the `Interactor`. The default implementation does nothing.
    open func willResignActive() {
        // No-op
    }

    // MARK: - Task management

    /// Store a Task to be automatically cancelled when this interactor deactivates.
    @discardableResult
    public final func storeTask<T>(_ task: Task<T, Never>) -> Task<T, Never> {
        if let bag = activenessTasks {
            bag.insert(task)
        } else {
            task.cancel()
            print("Task immediately cancelled, since \(self) is inactive.")
        }
        return task
    }

    // MARK: - Private

    private let isActiveSubject = AsyncCurrentValueSubject<Bool>(false)
    fileprivate var activenessTasks: TaskBag?

    deinit {
        if isActive {
            deactivate()
        }
        isActiveSubject.finish()
    }
}
