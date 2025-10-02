//
//  Licensed under the Apache License, Version 2.0
//

import Foundation

/// Defines the base class for a sequence of steps that execute a flow through the application RIB tree.
///
/// At each step of a `Workflow` is a pair of value and actionable item. The value can be used to make logic decisions.
/// The actionable item is invoked to perform logic for the step. Typically the actionable item is the `Interactor` of a RIB.
///
/// A workflow should always start at the root of the tree.
open class Workflow<ActionableItemType> {

    /// Called when the last step is completed.
    open func didComplete() {
        // No-op
    }

    /// Called when the `Workflow` is forked.
    open func didFork() {
        // No-op
    }

    /// Called when the `Workflow` receives an error.
    open func didReceiveError(_ error: Error) {
        // No-op
    }

    /// Initializer.
    public init() {}

    private let subject = AsyncPassthroughSubject<(ActionableItemType, ())>()

    /// Execute the given closure as the root step.
    ///
    /// - parameter onStep: The closure to execute for the root step.
    /// - returns: The next step.
    public final func onStep<NextActionableItemType, NextValueType>(_ onStep: @escaping (ActionableItemType) -> AsyncStream<(NextActionableItemType, NextValueType)>) -> Step<ActionableItemType, NextActionableItemType, NextValueType> {
        return Step(workflow: self, stream: subject.stream)
            .onStep { (actionableItem: ActionableItemType, _) in
                onStep(actionableItem)
            }
    }

    /// Subscribe and start the `Workflow` sequence.
    ///
    /// - parameter actionableItem: The initial actionable item for the first step.
    @discardableResult
    public final func subscribe(_ actionableItem: ActionableItemType) -> Task<Void, Never> {
        subject.send((actionableItem, ()))
        // Return a no-op task for API symmetry with Rx version.
        return Task { }
    }
}

/// Defines a single step in a `Workflow`.
///
/// A step may produce a next step with a new value and actionable item, eventually forming a sequence of `Workflow` steps.
///
/// Steps are asynchronous by nature.
open class Step<WorkflowActionableItemType, ActionableItemType, ValueType> {

    private let workflow: Workflow<WorkflowActionableItemType>
    private var stream: AsyncStream<(ActionableItemType, ValueType)>

    fileprivate init(workflow: Workflow<WorkflowActionableItemType>, stream: AsyncStream<(ActionableItemType, ValueType)>) {
        self.workflow = workflow
        self.stream = stream
    }

    /// Executes the given closure for this step.
    ///
    /// - parameter onStep: The closure to execute for the `Step`.
    /// - returns: The next step.
    public final func onStep<NextActionableItemType, NextValueType>(_ onStep: @escaping (ActionableItemType, ValueType) -> AsyncStream<(NextActionableItemType, NextValueType)>) -> Step<WorkflowActionableItemType, NextActionableItemType, NextValueType> {

        let nextStream: AsyncStream<(NextActionableItemType, NextValueType)> = AsyncStream { continuation in
            let task = Task {
                // Take the first element from the current step.
                var first: (ActionableItemType, ValueType)?
                var iterator = stream.makeAsyncIterator()
                first = try? await iterator.next().map { $0 }

                guard let (actionableItem, value) = first else {
                    continuation.finish()
                    return
                }

                // If actionable item is an Interactable, wait until it is active.
                if let interactable = actionableItem as? Interactable {
                    if !interactable.isActive {
                        for await isActive in interactable.isActiveStream {
                            if isActive { break }
                        }
                    }
                }

                // Invoke user closure and take the first element it produces.
                var nextIterator = onStep(actionableItem, value).makeAsyncIterator()
                if let produced = try? await nextIterator.next() {
                    _ = continuation.yield(produced)
                }

                continuation.finish()
            }

            continuation.onTermination = { @Sendable _ in
                task.cancel()
            }
        }

        return Step<WorkflowActionableItemType, NextActionableItemType, NextValueType>(workflow: workflow, stream: nextStream)
    }

    /// Executes the given closure when the `Step` produces an error.
    /// - Note: AsyncStream doesn't throw; this is a no-op preserved for API compatibility.
    @discardableResult
    public final func onError(_ onError: @escaping ((Error) -> ())) -> Step<WorkflowActionableItemType, ActionableItemType, ValueType> {
        return self
    }

    /// Commit the steps of the `Workflow` sequence.
    @discardableResult
    public final func commit() -> Workflow<WorkflowActionableItemType> {
        // Launch a task that consumes one value to trigger didComplete.
        Task { [weak workflow] in
            var iterator = stream.makeAsyncIterator()
            _ = try? await iterator.next()
            workflow?.didComplete()
        }
        return workflow
    }

    /// Convert the `Workflow` into an AsyncStream.
    public final func asAsyncStream() -> AsyncStream<(ActionableItemType, ValueType)> {
        return stream
    }
}

/// `Workflow` related AsyncSequence extensions.
public extension AsyncSequence {

    /// Fork the step from this AsyncSequence whose element is (ActionableItemType, ValueType).
    func fork<WorkflowActionableItemType, ActionableItemType, ValueType>(_ workflow: Workflow<WorkflowActionableItemType>) -> Step<WorkflowActionableItemType, ActionableItemType, ValueType>? where Element == (ActionableItemType, ValueType) {
        workflow.didFork()
        // Erase to AsyncStream
        let stream = AsyncStream<(ActionableItemType, ValueType)> { continuation in
            let task = Task {
                for try await value in self {
                    _ = continuation.yield(value)
                }
                continuation.finish()
            }
            continuation.onTermination = { @Sendable _ in
                task.cancel()
            }
        }
        return Step(workflow: workflow, stream: stream)
    }
}
