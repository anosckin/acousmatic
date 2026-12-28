/// A stream for one listener, where sending returns once the value has been
/// handled. That's when the listener asks for the next one.
actor Handoff<Value: Sendable> {
    private var waiting: [(value: Value, onHandled: CheckedContinuation<Void, Never>)] = []
    private var listener: CheckedContinuation<Value?, Never>?
    private var onHandled: CheckedContinuation<Void, Never>?

    nonisolated var stream: AsyncStream<Value> {
        AsyncStream { await self.next() }
    }

    func send(_ value: Value) async {
        await withCheckedContinuation { continuation in
            if let listener {
                self.listener = nil
                onHandled = continuation
                listener.resume(returning: value)
            } else {
                waiting.append((value, continuation))
            }
        }
    }

    func next() async -> Value? {
        onHandled?.resume()
        onHandled = nil
        guard waiting.isEmpty else {
            let next = waiting.removeFirst()
            onHandled = next.onHandled
            return next.value
        }
        return await withCheckedContinuation { listener = $0 }
    }
}
