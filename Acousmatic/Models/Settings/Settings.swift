import Foundation

/// How the library sorts its books. The raw values are what's saved.
enum BookOrder: String, Sendable {
    /// Last played or added first.
    case recent
    case title
}

/// Applies to every book.
struct Settings: Sendable, Equatable {
    var playbackSpeed: Double
    /// Seconds the back and forward buttons jump.
    var skipInterval: Int
    var bookOrder: BookOrder

    static let `default` = Settings(playbackSpeed: 1, skipInterval: 30, bookOrder: .recent)
    static let speedRange: ClosedRange<Double> = 0.5 ... 3.5
    static let speedStep = 0.05
    /// The ones people pick most, one tap away.
    static let quickSpeeds: [Double] = [0.7, 1, 1.2, 1.5, 1.7, 2]
    static let skipRange: ClosedRange<Double> = 5 ... 90
    static let skipStep = 5.0
    static let quickSkips: [Double] = [10, 15, 30, 45, 60, 90]

    /// How long a stretch of a book really takes to hear. Half as long at 2×.
    func listeningTime(for length: TimeInterval) -> TimeInterval {
        length / playbackSpeed
    }
}
