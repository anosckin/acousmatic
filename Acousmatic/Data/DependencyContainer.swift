import Foundation

/// Holds services: work that belongs to the app rather than to one screen.
/// Playback carries on while screens come and go, and so does a long import.
///
/// The live services are actors (not @MainActor) so their work stays off the main
/// thread. State flows back to view models via AsyncStream. This is the only place
/// that creates them, because two players would talk over each other.
final class DependencyContainer: Sendable {
    static let shared = DependencyContainer()

    let player: PlayerService
    let importer: ImportService

    init(player: PlayerService = .live(), importer: ImportService = .live()) {
        self.player = player
        self.importer = importer
    }
}
