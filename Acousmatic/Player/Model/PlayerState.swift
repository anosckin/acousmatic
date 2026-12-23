import Foundation

/// What the player is doing with the book it has open.
struct PlayerState: Equatable, Sendable {
    let bookId: UUID
    var isPlaying: Bool
    var position: TimeInterval
}

enum PlayerFailure: Sendable {
    /// `nil` when not even the book's title could be read.
    case cannotPlay(title: String?)
    case placeNotSaved(title: String?)
}

enum SkipDirection: Sendable {
    case back
    case forward
}
