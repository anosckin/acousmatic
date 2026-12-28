@testable import Acousmatic
import Foundation
import Testing

@MainActor @Suite(.timeLimit(.minutes(1)))
struct SavingPlaceTests {
    private let dracula = Book.sample(title: "Dracula", position: 20)
    private let emma = Book.sample(title: "Emma", position: 40)

    // MARK: - While playing

    @Test func savesEveryFiveSeconds() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        #expect(player.saves.value == [20])
        await player.listen(for: 4.5)
        #expect(player.saves.value == [20])
        await player.listen(for: 15.5)
        #expect(player.saves.value == [20, 25, 30, 35, 40])
    }

    @Test(arguments: [0.5, 1, 3.5])
    func neverLosesMoreThanFiveSeconds(speed: Double) async throws {
        let player = try await TestPlayer(dracula)
        await player.change(Settings(playbackSpeed: speed, skipInterval: 30, bookOrder: .recent))
        await player.service.play(dracula.id)
        for _ in 0 ..< 40 {
            await player.listen(for: 0.5 / speed)
            let stored = try #require(try await player.stored(dracula)).position
            #expect(player.audio.position - stored < 5)
        }
        #expect(player.audio.position == 40)
    }

    @Test func pausingSavesTheExactPlace() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        await player.listen(for: 1.5)
        await player.service.pause()
        #expect(try await player.stored(dracula)?.position == 21.5)
    }

    /// A phone call pauses the audio without asking the player.
    @Test func savesWhenTheSystemPausesTheBook() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        await player.listen(for: 1.5)
        player.audio.isPlaying = false
        await player.audio.send(.changed)
        #expect(try await player.stored(dracula)?.position == 21.5)
    }

    @Test func savesTheEndOfTheBook() async throws {
        let book = Book.sample(position: 298)
        let player = try await TestPlayer(book)
        await player.service.play(book.id)
        await player.listen(for: 5)
        #expect(try await player.stored(book)?.position == 300)
    }

    @Test func savesTheOldBookWhenAnotherOneIsPlayed() async throws {
        let player = try await TestPlayer(dracula, emma)
        await player.service.play(dracula.id)
        await player.listen(for: 1.5)
        await player.service.play(emma.id)
        #expect(try await player.stored(dracula)?.position == 21.5)
        #expect(try await player.stored(emma)?.position == 40)
    }

    @Test func savesAJumpAndCountsOnFromThere() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        await player.service.seek(dracula.id, 200)
        await player.service.skip(dracula.id, .back)
        #expect(player.saves.value == [20, 200, 170])
        await player.listen(for: 4.5)
        #expect(player.saves.value == [20, 200, 170])
        await player.listen(for: 0.5)
        #expect(player.saves.value == [20, 200, 170, 175])
    }

    /// AVPlayer has no time for a moment when something is wrong with the file.
    @Test func ignoresAPositionThatIsNotANumber() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        player.audio.position = .nan
        await player.audio.send(.changed)
        #expect(await player.state?.position == 20)
        #expect(try await player.stored(dracula)?.position == 20)
    }

    @Test func savingThePlaceDoesNotUndoMarkingAsFinished() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        try await player.library.setFinished(true, dracula.id)
        await player.listen(for: 10)
        let stored = try await player.stored(dracula)
        #expect(stored?.position == 30)
        #expect(stored?.isFinished == true)
    }

    // MARK: - Last played

    @Test func playingMakesItTheLastBookPlayed() async throws {
        let player = try await TestPlayer(dracula)
        #expect(try await player.stored(dracula)?.lastPlayedAt == nil)
        await player.service.play(dracula.id)
        #expect(try await player.stored(dracula)?.lastPlayedAt == date("2026-03-01T22:00:00Z"))
    }

    @Test func lastPlayedIsWhenItWasPaused() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        await player.listen(for: 3)
        await player.service.pause()
        #expect(try await player.stored(dracula)?.lastPlayedAt == date("2026-03-01T22:00:03Z"))
    }

    @Test func movingAClosedBookIsNotPlayingIt() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.skip(dracula.id, .forward)
        #expect(try await player.stored(dracula)?.position == 50)
        #expect(try await player.stored(dracula)?.lastPlayedAt == nil)
    }

    @Test func movingAPausedBookIsNotPlayingIt() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        await player.service.pause()
        player.time.advance(by: 3600)
        await player.service.skip(dracula.id, .forward)
        #expect(try await player.stored(dracula)?.position == 50)
        #expect(try await player.stored(dracula)?.lastPlayedAt == date("2026-03-01T22:00:00Z"))
    }

    @Test func movingAPlayingBookIsPlayingIt() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        player.time.advance(by: 2)
        await player.service.skip(dracula.id, .forward)
        #expect(try await player.stored(dracula)?.lastPlayedAt == date("2026-03-01T22:00:02Z"))
    }

    // MARK: - When it can't be saved

    @Test func saysOnceThatThePlaceIsNotSavedAndPlaysOn() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        player.saveError.value = Failure()
        await player.listen(for: 30)
        #expect(await player.takeFailures() == [.placeNotSaved(title: "Dracula")])
        #expect(await player.state == PlayerState(bookId: dracula.id, isPlaying: true, position: 50))
        #expect(try await player.stored(dracula)?.position == 20)
    }

    @Test func triesAgainRightAway() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        player.saveError.value = Failure()
        await player.listen(for: 6)
        player.saveError.value = nil
        await player.listen(for: 0.5)
        #expect(try await player.stored(dracula)?.position == 26.5)
    }

    @Test func saysItAgainWhenSavingFailsAnotherTime() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        for _ in 0 ..< 2 {
            player.saveError.value = Failure()
            await player.listen(for: 10)
            #expect(await player.takeFailures() == [.placeNotSaved(title: "Dracula")])
            player.saveError.value = nil
            await player.listen(for: 10)
            #expect(await player.takeFailures().isEmpty)
        }
    }

    @Test func saysSoWhenPausingCannotSaveThePlace() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        await player.listen(for: 2)
        player.saveError.value = Failure()
        await player.service.pause()
        #expect(await player.takeFailures() == [.placeNotSaved(title: "Dracula")])
        #expect(await player.state == PlayerState(bookId: dracula.id, isPlaying: false, position: 22))

        // The player still knows it, so playing on stores it after all.
        player.saveError.value = nil
        await player.service.play(dracula.id)
        #expect(try await player.stored(dracula)?.position == 22)
    }

    @Test func saysSoWhenAJumpIsNotSaved() async throws {
        let player = try await TestPlayer(dracula)
        await player.service.play(dracula.id)
        player.saveError.value = Failure()
        await player.service.seek(dracula.id, 200)
        #expect(await player.takeFailures() == [.placeNotSaved(title: "Dracula")])
        #expect(await player.state?.position == 200)
    }
}
