//
//  Copyright
//  Licensed under the Apache License, Version 2.0
//

import Foundation
import UIKit

/// The base protocol for all routers that own their own view controllers.
public protocol ViewableRouting: Routing {
    /// The base view controllable associated with this `Router`.
    var viewControllable: ViewControllable { get }
}

/// The base class of all routers that owns view controllers, representing application states.
open class ViewableRouter<InteractorType, ViewControllerType>: Router<InteractorType>, ViewableRouting {

    /// The corresponding `ViewController` owned by this `Router`.
    public let viewController: ViewControllerType

    /// The base `ViewControllable` associated with this `Router`.
    public let viewControllable: ViewControllable

    /// Initializer.
    public init(interactor: InteractorType, viewController: ViewControllerType) {
        self.viewController = viewController
        guard let viewControllable = viewController as? ViewControllable else {
            fatalError("\(viewController) should conform to \(ViewControllable.self)")
        }
        self.viewControllable = viewControllable

        super.init(interactor: interactor)
    }

    // MARK: - Internal

    override func internalDidLoad() {
        setupViewControllerLeakDetection()
        super.internalDidLoad()
    }

    // MARK: - Private

    private var viewControllerDisappearExpectation: LeakDetectionHandle?
    private var leakTask: Task<Void, Never>?

    private func setupViewControllerLeakDetection() {
        leakTask?.cancel()
        leakTask = Task { [weak self] in
            guard let self else { return }
            for await isActive in self.interactable.isActiveStream {
                self.viewControllerDisappearExpectation?.cancel()
                self.viewControllerDisappearExpectation = nil

                if !isActive {
                    let vc = self.viewControllable.uiviewController
                    self.viewControllerDisappearExpectation = LeakDetector.instance.expectViewControllerDisappear(viewController: vc)
                }
            }
        }
    }

    deinit {
        leakTask?.cancel()
        LeakDetector.instance.expectDeallocate(object: viewControllable.uiviewController, inTime: LeakDefaultExpectationTime.viewDisappear)
    }
}
