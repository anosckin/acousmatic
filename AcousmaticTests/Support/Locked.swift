import os

/// A value that the app's actors and the test can both reach.
final class Locked<Value: Sendable>: Sendable {
    private let storage: OSAllocatedUnfairLock<Value>

    init(_ value: Value) {
        storage = OSAllocatedUnfairLock(initialState: value)
    }

    var value: Value {
        get { storage.withLock { $0 } }
        set { storage.withLock { $0 = newValue } }
    }

    func change(_ change: @Sendable (inout Value) -> Void) {
        storage.withLock { change(&$0) }
    }
}
