import Foundation

extension TimeInterval {
    /// "4:05", or "1:04:05" from an hour up.
    var clockText: String {
        let duration = Duration.seconds(rounded(.down))
        return self < 3600
            ? duration.formatted(.time(pattern: .minuteSecond))
            : duration.formatted(.time(pattern: .hourMinuteSecond))
    }
}

extension TimeInterval {
    /// "8h 40m", and "37m 48s" once there's less than an hour.
    var lengthText: String {
        let duration = Duration.seconds(Swift.max(self, 0).rounded(.down))
        return self < 3600
            ? duration.formatted(.units(allowed: [.minutes, .seconds], width: .narrow))
            : duration.formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }
}

extension Double {
    /// "1.0×" or "1.25×"
    var speedText: String {
        "\(formatted(.number.precision(.fractionLength(1 ... 2))))×"
    }
}
