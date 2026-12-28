@testable import Acousmatic

@MainActor
final class FakeLockScreen {
    private let commands = Handoff<NowPlayingCenter.Command>()
    private(set) var showing: NowPlaying?
    private(set) var timesUpdated = 0
    private(set) var skipInterval: Int?

    nonisolated init() {}

    nonisolated var client: NowPlayingCenter {
        NowPlayingCenter(
            commands: { self.commands.stream },
            show: { nowPlaying in
                self.showing = nowPlaying
                self.timesUpdated += 1
            },
            clear: { self.showing = nil },
            setSkipInterval: { self.skipInterval = $0 }
        )
    }

    /// Returns once the player has handled it.
    func press(_ command: NowPlayingCenter.Command) async {
        await commands.send(command)
    }
}
