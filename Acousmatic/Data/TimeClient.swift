import Foundation

/// The date, and a clock for measuring how much time has passed.
struct TimeClient: Sendable {
    var now: @Sendable () -> Date
    /// Keeps going at the same pace when the device's date or time is changed.
    var instant: @Sendable () -> ContinuousClock.Instant
}

extension TimeClient {
    static func live() -> Self {
        Self(
            now: { .now },
            instant: { .now }
        )
    }
}
