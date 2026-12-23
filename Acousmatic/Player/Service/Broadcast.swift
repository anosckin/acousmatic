import Foundation

/// Sends each value to everyone listening. One AsyncStream can only feed one
/// listener, and several screens follow the player at once.
struct Broadcast<Value: Sendable> {
    private var listeners: [AsyncStream<Value>.Continuation] = []

    mutating func stream(buffering policy: AsyncStream<Value>.Continuation.BufferingPolicy) -> AsyncStream<Value> {
        let (stream, continuation) = AsyncStream.makeStream(of: Value.self, bufferingPolicy: policy)
        listeners.append(continuation)
        return stream
    }

    mutating func send(_ value: Value) {
        // Screens that have gone away are dropped here.
        listeners.removeAll { listener in
            if case .terminated = listener.yield(value) { true } else { false }
        }
    }
}
