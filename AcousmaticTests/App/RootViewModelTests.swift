@testable import Acousmatic
import Foundation
import Testing

/// Playback can be started from anywhere, so its failures are shown over every screen.
@MainActor @Suite(.timeLimit(.minutes(1)))
struct RootViewModelTests {
    /// What's shown once the player has reported these.
    private func shown(after failures: PlayerFailure...) async -> UserFacingError? {
        var player = PlayerService.unused
        player.failureStream = {
            AsyncStream { continuation in
                failures.forEach { continuation.yield($0) }
                continuation.finish()
            }
        }
        let viewModel = RootViewModel(player: player)
        #expect(viewModel.playbackError == nil)
        await viewModel.followPlaybackFailures()
        return viewModel.playbackError
    }

    @Test(arguments: [
        (PlayerFailure.cannotPlay(title: "Dracula"), "Couldn't Play Dracula"),
        (.cannotPlay(title: nil), "Couldn't Play This Book"),
        (.placeNotSaved(title: "Dracula"), "Couldn't Save Your Place in Dracula"),
        (.placeNotSaved(title: nil), "Couldn't Save Your Place in This Book"),
    ])
    func saysWhatFailedAndForWhichBook(failure: PlayerFailure, title: String) async {
        #expect(await shown(after: failure)?.title == title)
    }

    @Test func showsTheLatestFailure() async {
        let error = await shown(after: .placeNotSaved(title: "Dracula"), .cannotPlay(title: "Emma"))
        #expect(error?.title == "Couldn't Play Emma")
    }

    @Test func showsNothingWhileAllIsWell() async {
        #expect(await shown() == nil)
    }

    /// All the way from a file that won't open.
    @Test func hearsAboutAFailureOfTheRealPlayer() async throws {
        let book = Book.sample(title: "Dracula")
        let player = try await TestPlayer(book)
        player.audio.loadError = Failure()
        let viewModel = RootViewModel(player: player.service)
        let following = Task { await viewModel.followPlaybackFailures() }
        // It may not listen yet the first time.
        await wait(for: "the error") {
            await player.service.play(book.id)
            return viewModel.playbackError != nil
        }
        #expect(viewModel.playbackError?.title == "Couldn't Play Dracula")
        following.cancel()
    }
}
