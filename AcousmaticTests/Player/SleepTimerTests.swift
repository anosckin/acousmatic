@testable import Acousmatic
import Foundation
import Testing

@MainActor @Suite(.timeLimit(.minutes(1)))
struct SleepTimerTests {
    private let dracula = Book.sample(title: "Dracula", position: 20)
    private let emma = Book.sample(title: "Emma")
    /// An hour, without chapters.
    private let long = Book.sample(duration: 3600, chapterStarts: [])

    // MARK: - Minutes

    @Test func isOffAtFirst() async throws {
        let player = try await TestPlayer(dracula)
        #expect(await player.timer == nil)
    }

    @Test func aNewTimerHasAllItsTimeLeft() {
        #expect(SleepTimer.lasting(15) == .minutes(15, left: 900))
    }

    @Test func pausesTheBookWhenTheTimeIsUp() async throws {
        let player = try await TestPlayer(long)
        await player.service.play(long.id)
        await player.service.setTimer(.lasting(5))
        await player.listen(for: 299.5)
        #expect(await player.timer == .minutes(5, left: 0.5))
        #expect(await player.state?.isPlaying == true)

        await player.listen(for: 0.5)
        #expect(await player.timer == nil)
        #expect(await player.state == PlayerState(bookId: long.id, isPlaying: false, position: 300))
        #expect(!player.audio.isPlaying)
        #expect(try await player.stored(long)?.position == 300)
    }

    @Test func countsRealMinutesAtAnotherSpeed() async throws {
        let player = try await TestPlayer(long)
        await player.change(Settings(playbackSpeed: 2, skipInterval: 30, bookOrder: .recent))
        await player.service.play(long.id)
        await player.service.setTimer(.lasting(5))
        await player.listen(for: 299)
        #expect(await player.timer == .minutes(5, left: 1))
        await player.listen(for: 1)
        #expect(await player.timer == nil)
        #expect(await player.state == PlayerState(bookId: long.id, isPlaying: false, position: 600))
    }

    @Test func waitsForABookToPlay() async throws {
        let player = try await TestPlayer(long)
        await player.service.setTimer(.lasting(5))
        player.time.advance(by: 3600)
        await player.service.play(long.id)
        #expect(await player.timer == .minutes(5, left: 300))
        await player.listen(for: 10)
        #expect(await player.timer == .minutes(5, left: 290))
    }

    @Test func doesNotCountTimeSpentPaused() async throws {
        let player = try await TestPlayer(long)
        await player.service.play(long.id)
        await player.service.setTimer(.lasting(5))
        await player.listen(for: 100)
        await player.service.pause()
        player.time.advance(by: 3600)
        await player.service.play(long.id)
        #expect(await player.timer == .minutes(5, left: 200))
        await player.listen(for: 199.5)
        #expect(await player.state?.isPlaying == true)
        await player.listen(for: 0.5)
        #expect(await player.state?.isPlaying == false)
    }

    @Test func doesNotCountAPhoneCall() async throws {
        let player = try await TestPlayer(long)
        await player.service.play(long.id)
        await player.service.setTimer(.lasting(5))
        await player.listen(for: 100)
        player.audio.isPlaying = false
        await player.audio.send(.changed)
        player.time.advance(by: 3600)
        await player.audio.send(.interruptionEnded(shouldResume: true))
        await player.listen(for: 10)
        #expect(await player.timer == .minutes(5, left: 190))
    }

    @Test func setWhilePausedItStartsWithTheBook() async throws {
        let player = try await TestPlayer(long)
        await player.service.play(long.id)
        await player.service.pause()
        await player.service.setTimer(.lasting(5))
        player.time.advance(by: 3600)
        await player.service.play(long.id)
        await player.listen(for: 1)
        #expect(await player.timer == .minutes(5, left: 299))
    }

    @Test func changingTheDateDoesNotMoveIt() async throws {
        let player = try await TestPlayer(long)
        await player.service.play(long.id)
        await player.service.setTimer(.lasting(5))
        await player.listen(for: 10)
        player.time.changeDate(by: 86400)
        await player.listen(for: 10)
        #expect(await player.timer == .minutes(5, left: 280))
        player.time.changeDate(by: -2 * 86400)
        await player.listen(for: 10)
        #expect(await player.timer == .minutes(5, left: 270))
    }

    @Test func aNewTimerReplacesTheOldOne() async throws {
        let player = try await TestPlayer(long)
        await player.service.play(long.id)
        await player.service.setTimer(.lasting(5))
        await player.listen(for: 100)
        await player.service.setTimer(.lasting(10))
        #expect(await player.timer == .minutes(10, left: 600))
        await player.listen(for: 1)
        #expect(await player.timer == .minutes(10, left: 599))
    }

    @Test func turnedOffItLetsTheBookPlayOn() async throws {
        let player = try await TestPlayer(long)
        await player.service.play(long.id)
        await player.service.setTimer(.lasting(5))
        await player.listen(for: 100)
        await player.service.setTimer(nil)
        #expect(await player.timer == nil)
        await player.listen(for: 400)
        #expect(await player.state == PlayerState(bookId: long.id, isPlaying: true, position: 500))
    }

    @Test func runsOnInAnotherBook() async throws {
        let player = try await TestPlayer(long, dracula)
        await player.service.play(long.id)
        await player.service.setTimer(.lasting(5))
        await player.listen(for: 100)
        await player.service.play(dracula.id)
        #expect(await player.timer == .minutes(5, left: 200))
        await player.listen(for: 200)
        #expect(await player.state == PlayerState(bookId: dracula.id, isPlaying: false, position: 220))
    }

    @Test func waitsForTheNextBookWhenTheOpenOneIsDeleted() async throws {
        let player = try await TestPlayer(long, dracula)
        await player.service.play(long.id)
        await player.service.setTimer(.lasting(5))
        await player.listen(for: 100)
        try await player.library.delete(long.id)
        await wait(for: "the book to close") { await player.state == nil }
        player.time.advance(by: 3600)
        await player.service.play(dracula.id)
        #expect(await player.state?.isPlaying == true)
        #expect(await player.timer == .minutes(5, left: 200))
    }

    // MARK: - Chapters

    @Test func pausesAtTheEndOfTheChapter() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        await player.service.setTimer(.chapters(1))
        await player.listen(for: 79)
        #expect(await player.state?.isPlaying == true)
        await player.listen(for: 5)
        #expect(await player.timer == nil)
        // Right at the start of the next one, even though the audio stops a moment late.
        #expect(await player.state == PlayerState(bookId: dracula.id, isPlaying: false, position: 100))
        #expect(player.audio.position == 100)
        #expect(try await player.stored(dracula)?.position == 100)
    }

    @Test func playsTheNextChapterAfterwards() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        await player.service.setTimer(.chapters(1))
        await player.listen(for: 100)
        await player.service.play(dracula.id)
        await player.listen(for: 150)
        #expect(await player.state == PlayerState(bookId: dracula.id, isPlaying: true, position: 250))
    }

    @Test func countsDownTheChapters() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        await player.service.setTimer(.chapters(2))
        await player.listen(for: 79)
        #expect(await player.timer == .chapters(2))
        await player.listen(for: 2)
        #expect(await player.timer == .chapters(1))
        await player.listen(for: 200)
        #expect(await player.timer == nil)
        #expect(await player.state == PlayerState(bookId: dracula.id, isPlaying: false, position: 200))
    }

    @Test(arguments: [0.5, 2, 3.5])
    func stopsInTheSamePlaceAtAnotherSpeed(speed: Double) async throws {
        let player = try await TestPlayer(dracula)
        await player.change(Settings(playbackSpeed: speed, skipInterval: 30, bookOrder: .recent))
        await player.service.play(dracula.id)
        await player.service.setTimer(.chapters(2))
        await player.listen(for: 300 / speed)
        #expect(await player.state == PlayerState(bookId: dracula.id, isPlaying: false, position: 200))
    }

    @Test(arguments: [1, 3])
    func theLastChapterEndsWithTheBook(count: Int) async throws {
        let book = Book.sample(position: 250)
        let player = try await TestPlayer(book)
        await player.service.play(book.id)
        await player.service.setTimer(.chapters(count))
        await player.listen(for: 60)
        #expect(await player.timer == nil)
        #expect(await player.state == PlayerState(bookId: book.id, isPlaying: false, position: 300))
    }

    @Test func aBookWithoutChaptersPlaysToItsEnd() async throws {
        let book = Book.sample(chapterStarts: [], position: 20)
        let player = try await TestPlayer(book)
        await player.service.setTimer(.chapters(1))
        await player.service.play(book.id)
        await player.listen(for: 100)
        #expect(await player.state?.isPlaying == true)
        await player.listen(for: 300)
        #expect(await player.state?.isPlaying == false)
        #expect(await player.timer == nil)
    }

    @Test func chaptersWaitForABookToPlay() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.setTimer(.chapters(1))
        await player.service.play(dracula.id)
        #expect(await player.timer == .chapters(1))
        await player.listen(for: 100)
        #expect(await player.state == PlayerState(bookId: dracula.id, isPlaying: false, position: 100))
    }

    @Test func aJumpToAnotherChapterCountsFromThere() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        await player.service.setTimer(.chapters(1))
        await player.service.skipChapter(dracula.id, .forward)
        #expect(await player.timer == .chapters(1))
        await player.listen(for: 99)
        #expect(await player.state?.isPlaying == true)
        await player.listen(for: 5)
        #expect(await player.state == PlayerState(bookId: dracula.id, isPlaying: false, position: 200))
    }

    @Test func aJumpBackKeepsTheNumberOfChapters() async throws {
        let book = Book.sample(position: 150)
        let player = try await TestPlayer(book)
        await player.service.play(book.id)
        await player.service.setTimer(.chapters(2))
        await player.service.seek(book.id, 50)
        #expect(await player.timer == .chapters(2))
        await player.listen(for: 300)
        #expect(await player.state == PlayerState(bookId: book.id, isPlaying: false, position: 200))
    }

    @Test func turnedOffTheNextChapterPlays() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        await player.service.setTimer(.chapters(1))
        await player.service.setTimer(nil)
        await player.listen(for: 100)
        #expect(await player.state == PlayerState(bookId: dracula.id, isPlaying: true, position: 120))
    }

    @Test func minutesDoNotStopAtTheEndOfAChapter() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        await player.service.setTimer(.chapters(1))
        await player.service.setTimer(.lasting(5))
        await player.listen(for: 100)
        #expect(await player.state == PlayerState(bookId: dracula.id, isPlaying: true, position: 120))
    }

    @Test func pausingDoesNotMissAChapterThatJustStarted() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        await player.service.setTimer(.chapters(2))
        await player.listen(for: 79.5)
        // Into the next chapter, and paused before that was reported.
        player.audio.position = 100.2
        await player.service.pause()
        #expect(await player.timer == .chapters(1))
        await player.service.play(dracula.id)
        #expect(await player.timer == .chapters(1))
    }

    @Test func pausingInsideAChapterKeepsTheCount() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        await player.service.setTimer(.chapters(2))
        await player.listen(for: 10)
        await player.service.pause()
        await player.service.play(dracula.id)
        #expect(await player.timer == .chapters(2))
        await player.listen(for: 200)
        #expect(await player.state?.position == 200)
    }

    @Test func aBookMovedAtTheVeryEndOfTheChapterStaysWhereItWasMoved() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        await player.service.setTimer(.chapters(1))
        await player.service.seek(dracula.id, 250)
        // From before the jump, but it only gets there now.
        await player.audio.send(.reachedStop)
        #expect(await player.timer == nil)
        #expect(await player.state?.position == 250)
    }
}
