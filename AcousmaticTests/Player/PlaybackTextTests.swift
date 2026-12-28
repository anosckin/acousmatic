@testable import Acousmatic
import Foundation
import Testing

/// Times and speeds as text. They follow the device's language, so these check
/// the units and the rounding and leave the wording to the system.
struct PlaybackTextTests {
    private func clock(_ seconds: Int, _ pattern: Duration.TimeFormatStyle.Pattern) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: pattern))
    }

    private func length(_ seconds: Int, _ units: Set<Duration.UnitsFormatStyle.Unit>) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: units, width: .narrow))
    }

    @Test(arguments: [(0, 0), (0.9, 0), (65, 65), (599.99, 599), (3599.99, 3599)])
    func aClockHasMinutesAndWholeSeconds(time: TimeInterval, seconds: Int) {
        #expect(time.clockText == clock(seconds, .minuteSecond))
    }

    @Test(arguments: [(3600, 3600), (3661.5, 3661), (36000, 36000)])
    func aClockHasHoursFromAnHourUp(time: TimeInterval, seconds: Int) {
        #expect(time.clockText == clock(seconds, .hourMinuteSecond))
    }

    @Test(arguments: [(0, 0), (-5, 0), (59.9, 59), (3599.9, 3599)])
    func aLengthUnderAnHourHasSeconds(time: TimeInterval, seconds: Int) {
        #expect(time.lengthText == length(seconds, [.minutes, .seconds]))
    }

    @Test(arguments: [(3600, 3600), (31_259, 31_259), (360_000, 360_000)])
    func aLongerLengthHasHoursAndMinutes(time: TimeInterval, seconds: Int) {
        #expect(time.lengthText == length(seconds, [.hours, .minutes]))
    }

    @Test(arguments: [(1, 1), (1.5, 1), (1.25, 2), (0.95, 2), (3.5, 1)])
    func aSpeedHasOneDecimalOrTwoWhenItNeedsThem(speed: Double, decimals: Int) {
        #expect(speed.speedText == "\(speed.formatted(.number.precision(.fractionLength(decimals))))×")
    }
}
