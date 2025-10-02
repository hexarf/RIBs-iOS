//
//  Copyright (c) 2017. Uber
//  Licensed under the Apache License, Version 2.0
//

import Foundation

/// The lifecycle stages of a router scope.
public enum RouterLifecycle {
    case didLoad
}

/// The scope of a `Router`, defining various lifecycles of a `Router`.
public protocol RouterScope: AnyObject {

    /// A stream that emits values when the router scope reaches its corresponding life-cycle stages.
    /// This stream completes when the router scope is deallocated.
    var lifecycle: AsyncStream<RouterLifecycle> { get }
}

/// The base protocol for all routers.
public protocol Routing: RouterScope {

    /// The base interactable associated with this `Router`.
    var interactable: Interactable { get }

    /// The list of children routers of this `Router`.
    var children: [Routing] { get }

    /// Loads the `Router`.
    func load()

    /// Attaches the given router as a child.
    func attachChild(_ child: Routing)

    /// Detaches the given router from the tree.
    func detachChild(_ child: Routing)
}

/// The base class of all routers that does not own view controllers, representing application states.
///
/// A router acts on inputs from its corresponding interactor, to manipulate application state, forming a tree of
/// routers. Router drives the lifecycle of its owned `Interactor`.
open class Router<InteractorType>: Routing {

    /// The corresponding `Interactor` owned by this `Router`.
    public let interactor: InteractorType

    /// The base `Interactable` associated with this `Router`.
    public let interactable: Interactable

    /// The list of children `Router`s of this `Router`.
    public final var children: [Routing] = []

    /// The stream that emits values when the router scope reaches its corresponding life-cycle stages.
    public final var lifecycle: AsyncStream<RouterLifecycle> {
        lifecycleSubject.stream
    }

    /// Initializer.
    ///
    /// - parameter interactor: The corresponding `Interactor` of this `Router`.
    public init(interactor: InteractorType) {
        self.interactor = interactor
        guard let interactable = interactor as? Interactable else {
            fatalError("\(interactor) should conform to \(Interactable.self)")
        }
        self.interactable = interactable
    }

    /// Loads the `Router`.
    public final func load() {
        guard !didLoadFlag else {
            return
        }
        didLoadFlag = true
        internalDidLoad()
        didLoad()
    }

    /// Called when the router has finished loading.
    open func didLoad() {
        // No-op
    }

    /// Attaches the given router as a child.
    public final func attachChild(_ child: Routing) {
        assert(!(children.contains { $0 === child }), "Attempt to attach child: \(child), which is already attached to \(self).")

        children.append(child)

        // Activate child first before loading.
        child.interactable.activate()
        child.load()
    }

    /// Detaches the given `Router` from the tree.
    public final func detachChild(_ child: Routing) {
        child.interactable.deactivate()
        children.removeElementByReference(child)
    }

    // MARK: - Internal

    func internalDidLoad() {
        bindSubtreeActiveState()
        lifecycleSubject.send(.didLoad)
    }

    // MARK: - Private

    private let lifecycleSubject = AsyncPassthroughSubject<RouterLifecycle>()
    private var didLoadFlag: Bool = false
    private var subtreeTask: Task<Void, Never>?

    private func bindSubtreeActiveState() {
        // Observe interactor activeness and propagate to subtree.
        subtreeTask?.cancel()
        subtreeTask = Task { [weak self] in
            guard let self else { return }
            for await isActive in self.interactable.isActiveStream {
                self.setSubtreeActive(isActive)
            }
        }
    }

    private func setSubtreeActive(_ active: Bool) {
        if active {
            iterateSubtree(self) { router in
                if !router.interactable.isActive {
                    router.interactable.activate()
                }
            }
        } else {
            iterateSubtree(self) { router in
                if router.interactable.isActive {
                    router.interactable.deactivate()
                }
            }
        }
    }

    private func iterateSubtree(_ root: Routing, closure: (_ node: Routing) -> ()) {
        closure(root)
        for child in root.children {
            iterateSubtree(child, closure: closure)
        }
    }

    private func detachAllChildren() {
        for child in children {
            detachChild(child)
        }
    }

    deinit {
        interactable.deactivate()

        if !children.isEmpty {
            detachAllChildren()
        }

        lifecycleSubject.finish()
        subtreeTask?.cancel()

        LeakDetector.instance.expectDeallocate(object: interactable)
    }
}
