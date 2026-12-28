@testable import Acousmatic
import Foundation
import Testing

@MainActor @Suite(.timeLimit(.minutes(1)))
struct PlaybackTests {
    private let dracula = Book.sample(title: "Dracula", position: 120)
    private let emma = Book.sample(title: "Emma", position: 40)

    // MARK: - Playing and pausing

    @Test func nothingIsOpenAtFirst() async throws {
        let player = try await TestPlayer(dracula)
        #expect(await player.state == nil)
        #expect(player.audio.timesOpened == 0)
    }

    @Test func playingPicksUpWhereTheBookWasLeft() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        #expect(await player.state == PlayerState(bookId: dracula.id, isPlaying: true, position: 120))
        #expect(player.audio.file == TestPlayer.url(of: dracula.id))
        #expect(player.audio.isPlaying)
        #expect(player.audio.position == 120)
        #expect(await player.takeFailures().isEmpty)
    }

    @Test func thePositionFollowsTheAudio() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        await player.listen(for: 3)
        #expect(await player.state?.position == 123)
    }

    @Test func pausingAndPlayingAgainCarriesOnInTheSamePlace() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        await player.listen(for: 3)
        await player.service.pause()
        #expect(await player.state == PlayerState(bookId: dracula.id, isPlaying: false, position: 123))
        #expect(!player.audio.isPlaying)

        await player.service.play(dracula.id)
        #expect(await player.state == PlayerState(bookId: dracula.id, isPlaying: true, position: 123))
        #expect(player.audio.timesOpened == 1)
    }

    @Test func pausingWithNothingOpenDoesNothing() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.pause()
        #expect(await player.state == nil)
        #expect(await player.takeFailures().isEmpty)
    }

    @Test func aBookThatIsGoneDoesNotOpen() async throws {
        let player = try await TestPlayer()
        await player.service.play(dracula.id)
        #expect(await player.state == nil)
        #expect(player.audio.timesOpened == 0)
    }

    // MARK: - The end of the book

    @Test(arguments: [300, 299.5] as [TimeInterval])
    func aBookLeftAtItsEndStartsOver(position: TimeInterval) async throws {
        let book = Book.sample(position: position)
        let player = try await TestPlayer(book)
        await player.service.play(book.id)
        #expect(await player.state == PlayerState(bookId: book.id, isPlaying: true, position: 0))
        #expect(player.audio.position == 0)
    }

    @Test func aBookLeftJustBeforeItsEndPlaysTheLastBit() async throws {
        let book = Book.sample(position: 298)
        let player = try await TestPlayer(book)
        await player.service.play(book.id)
        #expect(await player.state?.position == 298)
    }

    @Test func aBookStopsAtItsEndAndStaysOpen() async throws {
        let book = Book.sample(position: 297)
        let player = try await TestPlayer(book)
        await player.service.play(book.id)
        await player.listen(for: 10)
        #expect(await player.state == PlayerState(bookId: book.id, isPlaying: false, position: 300))

        await player.service.play(book.id)
        #expect(await player.state == PlayerState(bookId: book.id, isPlaying: true, position: 0))
    }

    /// Files can claim to be a little longer than they are.
    @Test func aBookThatEndsEarlyStartsOverToo() async throws {
        let book = Book.sample(position: 297)
        let player = try await TestPlayer(book)
        player.audio.lengths[TestPlayer.url(of: book.id)] = 299.5
        await player.service.play(book.id)
        await player.listen(for: 10)
        #expect(await player.state == PlayerState(bookId: book.id, isPlaying: false, position: 299.5))

        await player.service.play(book.id)
        #expect(await player.state?.position == 0)
    }

    // MARK: - Another book

    @Test func playingAnotherBookReplacesTheOpenOne() async throws {
        let player = try await TestPlayer(dracula, emma)
        await player.service.play(dracula.id)
        await player.listen(for: 2)
        await player.service.play(emma.id)
        #expect(await player.state == PlayerState(bookId: emma.id, isPlaying: true, position: 40))
        #expect(player.audio.file == TestPlayer.url(of: emma.id))
        #expect(player.audio.position == 40)
    }

    @Test func goingBackToTheFirstBookFindsItsPlace() async throws {
        let player = try await TestPlayer(dracula, emma)
        await player.service.play(dracula.id)
        await player.listen(for: 2)
        await player.service.play(emma.id)
        await player.listen(for: 1)
        await player.service.play(dracula.id)
        #expect(await player.state == PlayerState(bookId: dracula.id, isPlaying: true, position: 122))
        #expect(try await player.stored(emma)?.position == 41)
    }

    // MARK: - Speed

    @Test func playsAtTheChosenSpeed() async throws {
        let player = try await TestPlayer(dracula)
        await player.change(Settings(playbackSpeed: 1.5, skipInterval: 30, bookOrder: .recent))
        await player.service.play(dracula.id)
        #expect(player.audio.speed == 1.5)
    }

    @Test func aNewSpeedAppliesWhilePlaying() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        #expect(player.audio.speed == 1)
        await player.change(Settings(playbackSpeed: 2, skipInterval: 30, bookOrder: .recent))
        #expect(player.audio.speed == 2)
        #expect(await player.state?.isPlaying == true)
    }

    @Test func aNewSpeedDoesNotStartAPausedBook() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        await player.service.pause()
        await player.change(Settings(playbackSpeed: 2, skipInterval: 30, bookOrder: .recent))
        #expect(!player.audio.isPlaying)
        #expect(await player.state?.isPlaying == false)

        await player.service.play(dracula.id)
        #expect(player.audio.speed == 2)
    }

    @Test func keepsTheSpeedWhenSettingsCannotBeReadAnymore() async throws {
        let player = try await TestPlayer(dracula)
        await player.change(Settings(playbackSpeed: 2, skipInterval: 30, bookOrder: .recent))
        // Nothing comes after a failure, so nobody asks for the next one.
        Task { await player.loseSettings() }
        await player.service.play(dracula.id)
        #expect(player.audio.speed == 2)
        #expect(await player.takeFailures().isEmpty)
    }

    // MARK: - Failures

    @Test func saysSoWhenTheBookCannotBeRead() async throws {
        let player = try await TestPlayer(dracula) { $0.fetch = { _ in throw Failure() } }
        await player.service.play(dracula.id)
        #expect(await player.takeFailures() == [.cannotPlay(title: nil)])
        #expect(await player.state == nil)
        #expect(!player.audio.isPlaying)
    }

    @Test func saysOnceWhenTheFileCannotBeOpened() async throws {
        let player = try await TestPlayer(dracula)
        player.audio.loadError = Failure()
        await player.service.play(dracula.id)
        #expect(await player.takeFailures() == [.cannotPlay(title: "Dracula")])
        #expect(await player.state == nil)
        #expect(!player.audio.isPlaying)
        #expect(try await player.stored(dracula)?.position == 120)
    }

    @Test func canTryAgainAfterAFileFailedToOpen() async throws {
        let player = try await TestPlayer(dracula)
        player.audio.loadError = Failure()
        await player.service.play(dracula.id)
        player.audio.loadError = nil
        await player.service.play(dracula.id)
        #expect(await player.state == PlayerState(bookId: dracula.id, isPlaying: true, position: 120))
        #expect(await player.takeFailures() == [.cannotPlay(title: "Dracula")])
    }

    @Test func aBookThatFailsToOpenLeavesTheOneBeforePausedInItsPlace() async throws {
        let player = try await TestPlayer(dracula, emma)
        await player.service.play(dracula.id)
        await player.listen(for: 2)
        player.audio.loadError = Failure()
        await player.service.play(emma.id)
        #expect(await player.takeFailures() == [.cannotPlay(title: "Emma")])
        #expect(!player.audio.isPlaying)
        #expect(try await player.stored(dracula)?.position == 122)
        #expect(try await player.stored(emma)?.position == 40)
    }

    /// During a phone call, for example.
    @Test func staysPausedInItsPlaceWhenTheSpeakerIsTaken() async throws {
        let player = try await TestPlayer(dracula)
        player.sessionError.value = Failure()
        await player.service.play(dracula.id)
        #expect(await player.takeFailures() == [.cannotPlay(title: "Dracula")])
        #expect(await player.state == PlayerState(bookId: dracula.id, isPlaying: false, position: 120))
        #expect(!player.audio.isPlaying)

        player.sessionError.value = nil
        await player.service.play(dracula.id)
        #expect(await player.state == PlayerState(bookId: dracula.id, isPlaying: true, position: 120))
    }

    @Test func pausesInItsPlaceWhenPlayingFailsHalfway() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        await player.listen(for: 2)
        await player.audio.send(.failed)
        #expect(await player.takeFailures() == [.cannotPlay(title: "Dracula")])
        #expect(await player.state == PlayerState(bookId: dracula.id, isPlaying: false, position: 122))
        #expect(try await player.stored(dracula)?.position == 122)
    }

    @Test func playsWithoutACoverWhenThatCannotBeRead() async throws {
        let player = try await TestPlayer(dracula) { $0.cover = { _, _ in throw Failure() } }
        await player.service.play(dracula.id)
        #expect(await player.state?.isPlaying == true)
        #expect(await player.takeFailures().isEmpty)
    }

    // MARK: - Deleting

    @Test func deletingTheOpenBookClosesIt() async throws {
        let player = try await TestPlayer(dracula, emma)
        await player.service.play(dracula.id)
        try await player.library.delete(dracula.id)
        await wait(for: "the book to close") { await player.state == nil }
        #expect(player.audio.file == nil)
        #expect(!player.audio.isPlaying)
        #expect(player.lockScreen.showing == nil)
        #expect(await player.takeFailures().isEmpty)

        await player.service.play(emma.id)
        #expect(await player.state == PlayerState(bookId: emma.id, isPlaying: true, position: 40))
    }

    @Test func deletingAnotherBookDoesNotDisturbTheOpenOne() async throws {
        let player = try await TestPlayer(dracula, emma)
        await player.service.play(dracula.id)
        await player.service.play(emma.id)
        let deletion = await player.library.bookStream(dracula.id)
        try await player.library.delete(dracula.id)
        for try await _ in deletion {}
        await player.listen(for: 1)
        #expect(await player.state == PlayerState(bookId: emma.id, isPlaying: true, position: 41))
        #expect(player.audio.file == TestPlayer.url(of: emma.id))
    }

    @Test func playsOnWhenTheLibraryCannotBeFollowed() async throws {
        let player = try await TestPlayer(dracula) { books in
            books.bookStream = { _ in AsyncThrowingStream { $0.finish(throwing: Failure()) } }
        }
        await player.service.play(dracula.id)
        await player.listen(for: 10)
        #expect(await player.state == PlayerState(bookId: dracula.id, isPlaying: true, position: 130))
        #expect(await player.takeFailures().isEmpty)
    }

    // MARK: - In order

    @Test func pausingWhileABookOpensLeavesItPaused() async throws {
        let player = try await TestPlayer(dracula)
        var pausing: Task<Void, Never>?
        player.audio.whileLoading = {
            pausing = Task { await player.service.pause() }
            await Task.yield()
        }
        await player.service.play(dracula.id)
        await pausing?.value
        #expect(await player.state == PlayerState(bookId: dracula.id, isPlaying: false, position: 120))
        #expect(!player.audio.isPlaying)
    }

    @Test func pickingAnotherBookWhileOneOpensPlaysOnlyThatOne() async throws {
        let player = try await TestPlayer(dracula, emma)
        var switching: Task<Void, Never>?
        player.audio.whileLoading = {
            player.audio.whileLoading = {}
            switching = Task { await player.service.play(emma.id) }
            await Task.yield()
        }
        await player.service.play(dracula.id)
        await switching?.value
        #expect(await player.state == PlayerState(bookId: emma.id, isPlaying: true, position: 40))
        #expect(player.audio.file == TestPlayer.url(of: emma.id))
    }

    @Test func everyoneWhoFollowsThePlayerHearsAboutAChange() async throws {
        let player = try await TestPlayer(dracula)
        var first = await player.service.stateStream().makeAsyncIterator()
        var second = await player.service.stateStream().makeAsyncIterator()
        #expect(await first.next() == .some(nil))
        #expect(await second.next() == .some(nil))
        await player.service.play(dracula.id)
        #expect(await first.next()??.bookId == dracula.id)
        #expect(await second.next()??.bookId == dracula.id)
    }

    @Test func aLateFollowerStartsWithTheCurrentState() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        var late = await player.service.stateStream().makeAsyncIterator()
        #expect(await late.next() == PlayerState(bookId: dracula.id, isPlaying: true, position: 120))
    }
}
