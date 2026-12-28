@testable import Acousmatic
import Foundation
import Testing

struct BookTests {
    private let book = Book.sample()
    private let withoutChapters = Book.sample(chapterStarts: [])

    // MARK: - Current chapter

    @Test(arguments: [
        (0, 1), (50, 1), (99.9, 1),
        (100, 2), (199.9, 2),
        (200, 3), (300, 3),
    ])
    func findsTheChapterAtAPosition(position: TimeInterval, number: Int) {
        #expect(book.chapter(at: position)?.number == number)
    }

    @Test func aHairBeforeAChapterCountsAsThatChapter() {
        #expect(book.chapter(at: 99.99)?.number == 2)
    }

    @Test func timeBeforeTheFirstChapterBelongsToIt() {
        let book = Book.sample(chapterStarts: [10, 100])
        #expect(book.chapter(at: 0)?.number == 1)
        #expect(book.chapter(after: 0)?.number == 2)
        #expect(book.chaptersLeft(at: 0) == 2)
    }

    @Test func aBookWithoutChaptersHasNoCurrentNextOrPreviousOne() {
        #expect(withoutChapters.chapter(at: 50) == nil)
        #expect(withoutChapters.chapter(after: 50) == nil)
        #expect(withoutChapters.chapter(before: 50) == nil)
    }

    // MARK: - Next and previous chapter

    @Test(arguments: [(0, 2), (99.9, 2), (99.99, 3), (100, 3), (150, 3)])
    func findsTheNextChapter(position: TimeInterval, number: Int) {
        #expect(book.chapter(after: position)?.number == number)
    }

    @Test(arguments: [200, 250, 300] as [TimeInterval])
    func nothingComesAfterTheLastChapter(position: TimeInterval) {
        #expect(book.chapter(after: position) == nil)
    }

    @Test(arguments: [103.5, 150, 199] as [TimeInterval])
    func goingBackReturnsToTheStartOfTheChapterFirst(position: TimeInterval) {
        #expect(book.chapter(before: position)?.number == 2)
    }

    @Test(arguments: [99.99, 100, 101, 103] as [TimeInterval])
    func goingBackNearTheStartOfAChapterReachesTheOneBefore(position: TimeInterval) {
        #expect(book.chapter(before: position)?.number == 1)
    }

    @Test(arguments: [0, 2, 50] as [TimeInterval])
    func goingBackInTheFirstChapterStaysInIt(position: TimeInterval) {
        #expect(book.chapter(before: position)?.number == 1)
    }

    // MARK: - Chapters left

    @Test(arguments: [(0, 3), (99.9, 3), (100, 2), (200, 1), (300, 1)])
    func countsTheChaptersLeftWithTheCurrentOne(position: TimeInterval, count: Int) {
        #expect(book.chaptersLeft(at: position) == count)
    }

    @Test func noChaptersAreLeftInABookWithoutThem() {
        #expect(withoutChapters.chaptersLeft(at: 0) == 0)
    }

    @Test(arguments: [(1, 0, 100), (2, 0, 200), (1, 99, 100), (1, 100, 200), (1, 150, 200)])
    func findsWhereANumberOfChaptersIsOver(count: Int, position: TimeInterval, end: TimeInterval) {
        #expect(book.end(ofChapters: count, from: position) == end)
    }

    /// The audio stops there by itself.
    @Test(arguments: [(3, 0), (4, 0), (2, 100), (1, 200), (1, 300)])
    func theEndOfTheBookIsNotTheStartOfAChapter(count: Int, position: TimeInterval) {
        #expect(book.end(ofChapters: count, from: position) == nil)
    }

    @Test func chaptersOfABookWithoutThemHaveNoEnd() {
        #expect(withoutChapters.end(ofChapters: 1, from: 0) == nil)
    }

    // MARK: - Positions

    @Test(arguments: [(0, 0.0 ... 100), (99.9, 0 ... 100), (100, 100 ... 200), (300, 200 ... 300)])
    func theSliderCoversTheCurrentChapter(position: TimeInterval, range: ClosedRange<TimeInterval>) {
        #expect(book.scrubRange(at: position) == range)
    }

    @Test func theSliderCoversABookWithoutChaptersFromStartToEnd() {
        #expect(withoutChapters.scrubRange(at: 150) == 0 ... 300)
    }

    @Test(arguments: [(-0.1, 0), (0, 0), (150, 150), (300, 300), (300.1, 300)])
    func aPositionStaysInsideTheBook(position: TimeInterval, clamped: TimeInterval) {
        #expect(book.clamp(position) == clamped)
    }

    @Test(arguments: [(0, false), (299, false), (299.1, true), (300, true)])
    func theLastSecondIsTheEndOfTheBook(position: TimeInterval, isEnd: Bool) {
        #expect(book.isEnd(position) == isEnd)
    }

    // MARK: - Finished and last used

    @Test func gettingToTheEndDoesNotMakeABookFinished() {
        #expect(!Book.sample(position: 300).isFinished)
        #expect(Book.sample(position: 10, finishedAt: date("2026-03-01T22:00:00Z")).isFinished)
    }

    @Test func aBookIsLastUsedWhenItWasPlayedOrAdded() {
        let (earlier, later) = (date("2026-03-01T22:00:00Z"), date("2026-03-01T22:00:01Z"))
        #expect(Book.sample(addedAt: earlier).lastUsedAt == earlier)
        #expect(Book.sample(addedAt: earlier, lastPlayedAt: later).lastUsedAt == later)
        #expect(Book.sample(addedAt: later, lastPlayedAt: earlier).lastUsedAt == later)
    }

    // MARK: - The same recording

    @Test func anotherCopyOfTheFileIsTheSameRecording() {
        let copy = Book.sample(chapterStarts: [], addedAt: date("2026-03-01T22:00:00Z"), position: 50)
        #expect(book.isSameRecording(as: copy))
        #expect(Book.sample(author: nil).isSameRecording(as: .sample(author: nil)))
    }

    @Test func anotherTitleAuthorOrLengthIsAnotherRecording() {
        #expect(!book.isSameRecording(as: .sample(title: "Dracula, Part 2")))
        #expect(!book.isSameRecording(as: .sample(author: "Someone Else")))
        #expect(!book.isSameRecording(as: .sample(author: nil)))
        #expect(!book.isSameRecording(as: .sample(duration: 360)))
    }

    @Test(arguments: [(299.1, true), (300.9, true), (299, false), (301, false)])
    func lengthsLessThanASecondApartAreTheSame(duration: TimeInterval, isSame: Bool) {
        #expect(book.isSameRecording(as: .sample(duration: duration)) == isSame)
    }
}
