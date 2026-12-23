import Foundation

/// Pauses the book by itself. Only runs while the book is playing.
enum SleepTimer: Equatable, Sendable {
    /// The length that was picked, and the seconds left of it.
    case minutes(Int, left: TimeInterval)
    /// Chapters to finish, counting the current one.
    case chapters(Int)

    static let quickMinutes = [5, 10, 15, 30, 45, 60]

    static func lasting(_ minutes: Int) -> SleepTimer {
        .minutes(minutes, left: TimeInterval(minutes * 60))
    }
}
