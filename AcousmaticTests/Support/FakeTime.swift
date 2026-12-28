@testable import Acousmatic
import Foundation

/// Stands still until the test moves it. The date and the clock are separate,
/// because someone can change the date on their device.
final class FakeTime: Sendable {
    private let state: Locked<(date: Date, instant: ContinuousClock.Instant)>

    init(_ date: Date = date("2026-03-01T22:00:00Z")) {
        state = Locked((date, .now))
    }

    var client: TimeClient {
        TimeClient(now: { self.now }, instant: { self.state.value.instant })
    }

    var now: Date {
        state.value.date
    }

    func advance(by seconds: TimeInterval) {
        state.change {
            $0.date += seconds
            $0.instant += .seconds(seconds)
        }
    }

    func changeDate(by seconds: TimeInterval) {
        state.change { $0.date += seconds }
    }
}
