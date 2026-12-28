@testable import Acousmatic
import Foundation

/// Behaves like AVPlayer with a file open, without a sound.
@MainActor
final class FakeAudio {
    private let events = Handoff<AudioPlayer.Event>()
    private(set) var file: URL?
    private(set) var speed: Double?
    private(set) var stop: TimeInterval?
    /// Every place it was sent to, in order.
    private(set) var seeks: [TimeInterval] = []
    private(set) var timesOpened = 0
    var position: TimeInterval = 0
    var isPlaying = false
    /// How long each file really is.
    var lengths: [URL: TimeInterval] = [:]
    var loadError: Error?
    /// Runs while a file is being opened, before it's ready.
    var whileLoading: () async -> Void = {}

    nonisolated init() {}

    nonisolated var client: AudioPlayer {
        AudioPlayer(
            events: { self.events.stream },
            progress: { (self.position, self.isPlaying) },
            load: { url, position in try await self.load(url, at: position) },
            unload: { self.unload() },
            play: { speed in
                self.speed = speed
                self.isPlaying = self.file != nil
            },
            pause: { self.isPlaying = false },
            seek: { position in
                self.position = position
                self.seeks.append(position)
            },
            setStop: { self.stop = $0 },
            setSpeed: { self.speed = $0 }
        )
    }

    /// Returns once the player has handled it.
    func send(_ event: AudioPlayer.Event) async {
        await events.send(event)
    }

    /// Plays that much further, and stops where the real one would.
    func advance(by seconds: TimeInterval) async {
        let end = file.flatMap { lengths[$0] } ?? .infinity
        let old = position
        position = min(old + seconds, end)
        if let stop, old < stop, stop <= position {
            // It never stops right on time.
            position = stop + 0.02
            isPlaying = false
            await send(.changed)
            await send(.reachedStop)
        } else if position == end {
            isPlaying = false
            await send(.changed)
            await send(.reachedEnd)
        } else {
            await send(.changed)
        }
    }

    private func load(_ url: URL, at position: TimeInterval) async throws {
        await whileLoading()
        if let loadError { throw loadError }
        file = url
        timesOpened += 1
        self.position = position
    }

    private func unload() {
        file = nil
        isPlaying = false
        position = 0
    }
}
