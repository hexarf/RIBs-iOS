//
//  Licensed under the Apache License, Version 2.0
//

import Foundation
import UIKit

/// Leak detection status.
public enum LeakDetectionStatus {
    case InProgress
    case DidComplete
}

/// The default time values used for leak detection expectations.
public struct LeakDefaultExpectationTime {
    public static let deallocation = 1.0
    public static let viewDisappear = 5.0
}

/// The handle for a scheduled leak detection.
public protocol LeakDetectionHandle {
    /// Cancel the scheduled detection.
    func cancel()
}

/// An expectation based leak detector.
public class LeakDetector {

    /// The singleton instance.
    public static private(set) var instance = LeakDetector()

    // This is used internally to be able to set mock instance in unit-tests.
    static func setInstance(_ newInstance: LeakDetector) {
        instance = newInstance
    }

    /// The status of leak detection as an AsyncStream.
    public var status: AsyncStream<LeakDetectionStatus> {
        statusSubject.stream
    }

    /// Sets up an expectation for the given object to be deallocated within the given time.
    @discardableResult
    public func expectDeallocate(object: AnyObject, inTime time: TimeInterval = LeakDefaultExpectationTime.deallocation) -> LeakDetectionHandle {
        incrementExpectationCount()

        let objectDescription = String(describing: object)
        let objectId = String(ObjectIdentifier(object).hashValue) as NSString
        trackingObjects.setObject(object, forKey: objectId)

        let handle = LeakDetectionHandleImpl { [weak self] in
            self?.decrementExpectationCount()
        }

        Executor.execute(withDelay: time) { [weak self] in
            guard let self else { return }
            if !handle.cancelled {
                let didDeallocate = (self.trackingObjects.object(forKey: objectId) == nil)
                let message = "<\(objectDescription): \(objectId)> has leaked. Objects are expected to be deallocated at this time: \(self.trackingObjects)"

                if self.disableLeakDetector {
                    if !didDeallocate {
                        print("Leak detection is disabled. This should only be used for debugging purposes.")
                        print(message)
                    }
                } else {
                    assert(didDeallocate, message)
                }
            }

            self.decrementExpectationCount()
        }

        return handle
    }

    /// Sets up an expectation for the given view controller to disappear within the given time.
    @discardableResult
    public func expectViewControllerDisappear(viewController: UIViewController, inTime time: TimeInterval = LeakDefaultExpectationTime.viewDisappear) -> LeakDetectionHandle {
        incrementExpectationCount()

        let handle = LeakDetectionHandleImpl { [weak self] in
            self?.decrementExpectationCount()
        }

        Executor.execute(withDelay: time) { [weak self, weak viewController] in
            guard let self, let viewController, !handle.cancelled else {
                self?.decrementExpectationCount()
                return
            }
            let viewDidDisappear = (!viewController.isViewLoaded || viewController.view.window == nil)
            let message = "\(viewController) appearance has leaked. Either its parent router who does not own a view controller was detached, but failed to dismiss the leaked view controller; or the view controller is reused and re-added to window, yet the router is not re-attached but re-created. Objects are expected to be deallocated at this time: \(self.trackingObjects)"

            if self.disableLeakDetector {
                if !viewDidDisappear {
                    print("Leak detection is disabled. This should only be used for debugging purposes.")
                    print(message)
                }
            } else {
                assert(viewDidDisappear, message)
            }

            self.decrementExpectationCount()
        }

        return handle
    }

    // MARK: - Internal Interface

    // Test override for leak detectors.
    static var disableLeakDetectorOverride: Bool = false

    #if DEBUG
    /// Reset the state of Leak Detector, internal for UI test only.
    func reset() {
        trackingObjects.removeAllObjects()
        expectationCount = 0
        statusSubject.send(.DidComplete)
    }
    #endif

    // MARK: - Private Interface

    private let trackingObjects = NSMapTable<AnyObject, AnyObject>.strongToWeakObjects()
    private var expectationCount: Int = 0 {
        didSet {
            let status: LeakDetectionStatus = expectationCount > 0 ? .InProgress : .DidComplete
            statusSubject.send(status)
        }
    }
    private let statusSubject = AsyncCurrentValueSubject<LeakDetectionStatus>(.DidComplete)

    lazy var disableLeakDetector: Bool = {
        if let environmentValue = ProcessInfo().environment["DISABLE_LEAK_DETECTION"] {
            let lowercase = environmentValue.lowercased()
            return lowercase == "yes" || lowercase == "true"
        }
        return LeakDetector.disableLeakDetectorOverride
    }()

    private func incrementExpectationCount() {
        expectationCount += 1
    }

    private func decrementExpectationCount() {
        expectationCount = max(0, expectationCount - 1)
    }
}

fileprivate class LeakDetectionHandleImpl: LeakDetectionHandle {

    var cancelled: Bool {
        return cancelledFlag
    }

    private var cancelledFlag: Bool = false
    let cancelClosure: (() -> ())?

    init(cancelClosure: (() -> ())? = nil) {
        self.cancelClosure = cancelClosure
    }

    func cancel() {
        cancelledFlag = true
        cancelClosure?()
    }
}
