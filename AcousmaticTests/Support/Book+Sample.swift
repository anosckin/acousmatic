@testable import Acousmatic
import Foundation

extension Book {
    /// Five minutes long. The chapters start at 0:00, 1:40 and 3:20 unless told otherwise.
    static func sample(
        id: UUID = UUID(),
        title: String = "Dracula",
        author: String? = "Bram Stoker",
        duration: TimeInterval = 300,
        chapterStarts: [TimeInterval] = [0, 100, 200],
        addedAt: Date = .distantPast,
        position: TimeInterval = 0,
        lastPlayedAt: Date? = nil,
        finishedAt: Date? = nil
    ) -> Book {
        let ends = chapterStarts.dropFirst() + [duration]
        let chapters = zip(chapterStarts, ends).enumerated().map { index, times in
            Chapter(number: index + 1, title: "Part \(index + 1)", start: times.0, end: times.1)
        }
        return Book(
            id: id,
            title: title,
            author: author,
            duration: duration,
            chapters: chapters,
            addedAt: addedAt,
            position: position,
            lastPlayedAt: lastPlayedAt,
            finishedAt: finishedAt
        )
    }
}

/// "2026-03-01T22:00:00Z"
func date(_ text: String) -> Date {
    try! Date(text, strategy: .iso8601)
}
