@testable import Acousmatic
import Foundation
import Testing

/// Seeking and skipping, in the open book and in one that isn't.
@MainActor @Suite(.timeLimit(.minutes(1)))
struct MovingTests {
    private let dracula = Book.sample(title: "Dracula", position: 150)
    private let emma = Book.sample(title: "Emma", position: 40)

    // MARK: - In the open book

    @Test func seekingMovesTheAudioAndKeepsPlaying() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        await player.service.seek(dracula.id, 210)
        #expect(player.audio.position == 210)
        #expect(await player.state == PlayerState(bookId: dracula.id, isPlaying: true, position: 210))
        #expect(try await player.stored(dracula)?.position == 210)
    }

    @Test func seekingInAPausedBookLeavesItPaused() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        await player.service.pause()
        await player.service.seek(dracula.id, 210)
        #expect(await player.state == PlayerState(bookId: dracula.id, isPlaying: false, position: 210))
        #expect(!player.audio.isPlaying)
        #expect(try await player.stored(dracula)?.position == 210)
    }

    @Test(arguments: [(-10, 0), (0, 0), (300, 300), (1000, 300)] as [(TimeInterval, TimeInterval)])
    func seekingStaysInsideTheBook(target: TimeInterval, position: TimeInterval) async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        await player.service.seek(dracula.id, target)
        #expect(player.audio.position == position)
        #expect(await player.state?.position == position)
    }

    @Test func playingAfterSeekingToTheEndStartsOver() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        await player.service.pause()
        await player.service.seek(dracula.id, 300)
        await player.service.play(dracula.id)
        #expect(await player.state == PlayerState(bookId: dracula.id, isPlaying: true, position: 0))
    }

    @Test func skippingFollowsTheChosenLength() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        await player.service.skip(dracula.id, .forward)
        #expect(await player.state?.position == 180)

        await player.change(Settings(playbackSpeed: 1, skipInterval: 10, bookOrder: .recent))
        await player.service.skip(dracula.id, .back)
        #expect(await player.state?.position == 170)
    }

    /// Ten seconds of the book, however fast it plays.
    @Test func skippingIsAsFarAtAnotherSpeed() async throws {
        let player = try await TestPlayer(dracula)
        await player.change(Settings(playbackSpeed: 2, skipInterval: 10, bookOrder: .recent))
        await player.service.play(dracula.id)
        await player.service.skip(dracula.id, .forward)
        #expect(await player.state?.position == 160)
    }

    @Test func skippingStopsAtBothEnds() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        await player.service.seek(dracula.id, 20)
        await player.service.skip(dracula.id, .back)
        #expect(await player.state?.position == 0)
        await player.service.seek(dracula.id, 280)
        await player.service.skip(dracula.id, .forward)
        #expect(await player.state?.position == 300)
    }

    @Test func quickSkipsAllCount() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        let taps: [SkipDirection] = [.forward, .forward, .back, .forward, .back, .back]
        let skips = taps.map { direction in Task { await player.service.skip(dracula.id, direction) } }
        for skip in skips { await skip.value }
        #expect(player.audio.seeks == [180, 210, 180, 210, 180, 150])
        #expect(await player.state?.position == 150)
    }

    @Test func theNextChapterStartsAtItsBeginning() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        await player.service.skipChapter(dracula.id, .forward)
        #expect(await player.state == PlayerState(bookId: dracula.id, isPlaying: true, position: 200))
    }

    @Test func thePreviousChapterIsTwoTapsAway() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        await player.service.skipChapter(dracula.id, .back)
        #expect(await player.state?.position == 100)
        await player.service.skipChapter(dracula.id, .back)
        #expect(await player.state?.position == 0)
    }

    @Test func thereIsNothingAfterTheLastChapter() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        await player.service.seek(dracula.id, 250)
        await player.service.skipChapter(dracula.id, .forward)
        #expect(await player.state?.position == 250)
    }

    @Test(arguments: [SkipDirection.back, .forward])
    func skippingChaptersStaysPutInABookWithoutThem(direction: SkipDirection) async throws {
        let book = Book.sample(chapterStarts: [], position: 150)
        let player = try await TestPlayer(book)
        await player.service.play(book.id)
        await player.service.skipChapter(book.id, direction)
        #expect(await player.state?.position == 150)
    }

    // MARK: - In a book that isn't open

    @Test func movingAClosedBookChangesItsSavedPlace() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.seek(dracula.id, 210)
        #expect(try await player.stored(dracula)?.position == 210)
        await player.service.skip(dracula.id, .back)
        #expect(try await player.stored(dracula)?.position == 180)
        await player.service.skipChapter(dracula.id, .forward)
        #expect(try await player.stored(dracula)?.position == 200)
        #expect(player.audio.timesOpened == 0)
        #expect(await player.state == nil)

        await player.service.play(dracula.id)
        #expect(await player.state?.position == 200)
    }

    @Test func movingAClosedBookDoesNotDisturbTheOpenOne() async throws {
        let player = try await TestPlayer(dracula, emma)
        await player.service.play(emma.id)
        await player.listen(for: 1)
        await player.service.seek(dracula.id, 210)
        await player.service.skip(dracula.id, .forward)
        #expect(try await player.stored(dracula)?.position == 240)
        #expect(await player.state == PlayerState(bookId: emma.id, isPlaying: true, position: 41))
        #expect(player.audio.position == 41)
    }

    @Test(arguments: [(-10, 0), (1000, 300)] as [(TimeInterval, TimeInterval)])
    func aClosedBookStaysInsideItsLength(target: TimeInterval, position: TimeInterval) async throws {
        let player = try await TestPlayer(dracula)
        await player.service.seek(dracula.id, target)
        #expect(try await player.stored(dracula)?.position == position)
    }

    @Test func movingABookThatIsGoneDoesNothing() async throws {
        let player = try await TestPlayer()
        await player.service.seek(dracula.id, 10)
        #expect(await player.takeFailures().isEmpty)
        #expect(try await player.stored(dracula) == nil)
    }

    @Test func saysSoWhenTheNewPlaceOfAClosedBookIsNotStored() async throws {
        let player = try await TestPlayer(dracula)
        player.saveError.value = Failure()
        await player.service.seek(dracula.id, 210)
        #expect(await player.takeFailures() == [.placeNotSaved(title: "Dracula")])
        #expect(try await player.stored(dracula)?.position == 150)
    }

    @Test func saysSoWhenAClosedBookCannotBeRead() async throws {
        let player = try await TestPlayer(dracula) { $0.fetch = { _ in throw Failure() } }
        await player.service.skip(dracula.id, .forward)
        #expect(await player.takeFailures() == [.placeNotSaved(title: nil)])
    }
}
