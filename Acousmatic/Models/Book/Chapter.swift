import Foundation

struct Chapter: Identifiable, Hashable, Sendable {
    /// Its place in the book, starting at 1.
    let number: Int
    let title: String
    let start: TimeInterval
    let end: TimeInterval

    var id: Int {
        number
    }
}
