import Foundation

struct Book: Identifiable, Hashable, Sendable {
    let id: UUID
    let title: String
    let author: String?
    let duration: TimeInterval
    /// In order, and empty when the file has none.
    let chapters: [Chapter]
    /// Long ago for books from before the app kept this.
    let addedAt: Date
    /// Where to pick up again.
    var position: TimeInterval = 0
    /// `nil` until the book is first played.
    var lastPlayedAt: Date?
    /// Only set by marking the book as finished, not by getting to its end.
    var finishedAt: Date?

    enum Field: Sendable {
        case title
    }
}

extension Book {
    var isFinished: Bool {
        finishedAt != nil
    }

    /// The last time it was played or, for a new book, added.
    var lastUsedAt: Date {
        max(lastPlayedAt ?? .distantPast, addedAt)
    }

    /// The player can stop a moment short of the length the file claims.
    func isEnd(_ position: TimeInterval) -> Bool {
        duration - position < 1
    }

    /// The same audiobook, even if it came from another copy of the file.
    func isSameRecording(as other: Book) -> Bool {
        title == other.title && author == other.author && abs(duration - other.duration) < 1
    }

    func chapter(at position: TimeInterval) -> Chapter? {
        // Seeking to a chapter can land a hair before it starts.
        chapters.last { $0.start <= position + 0.05 } ?? chapters.first
    }

    /// `nil` in the last chapter.
    func chapter(after position: TimeInterval) -> Chapter? {
        guard let current = chapter(at: position) else { return nil }
        return chapters.first { $0.start > current.start }
    }

    /// Goes back to the start of the current chapter first. From there it's the
    /// one before, like the back button in any music player.
    func chapter(before position: TimeInterval) -> Chapter? {
        guard let current = chapter(at: position) else { return nil }
        if position - current.start > 3 { return current }
        return chapters.last { $0.start < current.start } ?? current
    }

    /// Counts the current one. 0 when the file has no chapters.
    func chaptersLeft(at position: TimeInterval) -> Int {
        guard let current = chapter(at: position) else { return 0 }
        return chapters.count { $0.start >= current.start }
    }

    /// Where that many chapters are over, counting the current one. `nil` when
    /// that's the end of the book.
    func end(ofChapters count: Int, from position: TimeInterval) -> TimeInterval? {
        guard let current = chapter(at: position) else { return nil }
        return chapters.filter { $0.start > current.start }.dropFirst(count - 1).first?.start
    }

    /// What the scrubber covers: the current chapter, or the whole book when
    /// the file has no chapters.
    func scrubRange(at position: TimeInterval) -> ClosedRange<TimeInterval> {
        chapter(at: position).map { $0.start ... $0.end } ?? 0 ... duration
    }

    func clamp(_ position: TimeInterval) -> TimeInterval {
        min(max(position, 0), duration)
    }
}
