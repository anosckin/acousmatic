import Foundation

/// Holds services: work that belongs to the app rather than to one screen.
/// Playback carries on while screens come and go, and so does a long import.
///
/// Services are actors (not @MainActor) so their work stays off the main thread.
/// State flows back to view models via AsyncStream.
final class DependencyContainer: Sendable {
    static let shared = DependencyContainer()

    let player: PlayerServiceProtocol
    let importer: ImportServiceProtocol

    init(
        player: PlayerServiceProtocol = PlayerService(),
        importer: ImportServiceProtocol = ImportService()
    ) {
        self.player = player
        self.importer = importer
    }
}
