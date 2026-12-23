import Foundation
import Observation

@MainActor @Observable
final class RootViewModel {
    let router = Router()
    var playbackError: UserFacingError?

    private let player: PlayerServiceProtocol

    init(player: PlayerServiceProtocol = DependencyContainer.shared.player) {
        self.player = player
    }

    /// Here and not on the screens, so a failure shows up once wherever
    /// playback was started from.
    func followPlaybackFailures() async {
        for await failure in await player.failureStream() {
            playbackError = Self.message(for: failure)
        }
    }

    private static func message(for failure: PlayerFailure) -> UserFacingError {
        switch failure {
        case let .cannotPlay(title):
            UserFacingError(
                title: "Couldn't Play \(title ?? "This Book")",
                message: "Your place is safe. Try playing it again. If that doesn't help, delete the book and add its file again."
            )
        case let .placeNotSaved(title):
            UserFacingError(
                title: "Couldn't Save Your Place in \(title ?? "This Book")",
                message: "Next time it may start from an earlier spot. Check that your device has free space."
            )
        }
    }
}
