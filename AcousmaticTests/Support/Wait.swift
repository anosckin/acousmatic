import Testing

/// For what arrives in its own time, like a change that comes through a stream.
/// Fails the test when it takes far longer than it should, even on a busy Mac.
func wait(
    for what: Comment,
    sourceLocation: SourceLocation = #_sourceLocation,
    until condition: () async throws -> Bool
) async rethrows {
    let deadline = ContinuousClock.now + .seconds(15)
    while try await !condition() {
        guard ContinuousClock.now < deadline else {
            Issue.record("Waited too long for \(what)", sourceLocation: sourceLocation)
            return
        }
        try? await Task.sleep(for: .milliseconds(1))
    }
}
