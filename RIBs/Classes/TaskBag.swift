// TaskBag.swift
import Foundation

/// Represents a group of Task resources that are cancelled together.
public final class TaskBag {
    private let lock = NSLock()
    private var cancellers: [() -> Void] = []

    public init() {}

    /// Adds a Task to the bag.
    @discardableResult
    public func insert<T>(_ task: Task<T, Never>) -> Task<T, Never> {
        lock.lock()
        cancellers.append { task.cancel() }
        lock.unlock()
        return task
    }

    /// Cancels all tasks in the bag and removes them.
    public func cancelAll() {
        lock.lock()
        let toCancel = cancellers
        cancellers.removeAll()
        lock.unlock()
        toCancel.forEach { $0() }
    }

    deinit {
        cancelAll()
    }
}
