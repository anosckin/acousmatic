import CoreGraphics
import Foundation
import MediaPlayer
#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

/// What the Lock Screen and Control Center show. It follows the current chapter,
/// like the listening screen, because a scrubber over ten hours is no use.
struct NowPlaying: Sendable {
    let title: String
    let bookTitle: String
    let author: String?
    let cover: CGImage?
    let elapsed: TimeInterval
    let duration: TimeInterval
    let speed: Double
    let isPlaying: Bool
}

/// The Lock Screen, Control Center, headphone buttons and media keys.
struct NowPlayingCenter: Sendable {
    enum Command: Sendable {
        case play
        case pause
        case togglePlayback
        case skip(SkipDirection)
        /// Seconds into what is showing, so into the chapter.
        case seek(TimeInterval)
    }

    /// For one listener only.
    var commands: @Sendable () -> AsyncStream<Command>

    var show: @MainActor @Sendable (_ nowPlaying: NowPlaying) -> Void
    var clear: @MainActor @Sendable () -> Void
    var setSkipInterval: @MainActor @Sendable (_ seconds: Int) -> Void
}

extension NowPlayingCenter {
    static func live() -> Self {
        let center = LiveNowPlayingCenter()
        return Self(
            commands: { center.commands },
            show: { nowPlaying in center.show(nowPlaying) },
            clear: { center.clear() },
            setSkipInterval: { seconds in center.setSkipInterval(seconds) }
        )
    }
}

@MainActor
private final class LiveNowPlayingCenter {
    nonisolated let commands: AsyncStream<NowPlayingCenter.Command>
    private nonisolated let continuation: AsyncStream<NowPlayingCenter.Command>.Continuation
    private var isListening = false

    nonisolated init() {
        (commands, continuation) = AsyncStream.makeStream()
    }

    func show(_ nowPlaying: NowPlaying) {
        startListening()
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: nowPlaying.title,
            MPMediaItemPropertyAlbumTitle: nowPlaying.bookTitle,
            MPMediaItemPropertyPlaybackDuration: nowPlaying.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: nowPlaying.elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: nowPlaying.isPlaying ? nowPlaying.speed : 0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: nowPlaying.speed,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        info[MPMediaItemPropertyArtist] = nowPlaying.author
        info[MPMediaItemPropertyArtwork] = nowPlaying.cover.map(artwork)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        // The Mac can't tell from the rate alone.
        MPNowPlayingInfoCenter.default().playbackState = nowPlaying.isPlaying ? .playing : .paused
    }

    func clear() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }

    func setSkipInterval(_ seconds: Int) {
        let center = MPRemoteCommandCenter.shared()
        center.skipBackwardCommand.preferredIntervals = [NSNumber(value: seconds)]
        center.skipForwardCommand.preferredIntervals = [NSNumber(value: seconds)]
    }

    /// Waits for the first book, so opening the app doesn't take the media keys
    /// away from whatever else is playing.
    private func startListening() {
        guard !isListening else { return }
        isListening = true
        let center = MPRemoteCommandCenter.shared()
        listen(to: center.playCommand) { _ in .play }
        listen(to: center.pauseCommand) { _ in .pause }
        listen(to: center.togglePlayPauseCommand) { _ in .togglePlayback }
        listen(to: center.skipBackwardCommand) { _ in .skip(.back) }
        listen(to: center.skipForwardCommand) { _ in .skip(.forward) }
        listen(to: center.changePlaybackPositionCommand) { event in
            (event as? MPChangePlaybackPositionCommandEvent).map { .seek($0.positionTime) }
        }
    }

    private func listen(
        to remote: MPRemoteCommand,
        as command: @escaping @Sendable (MPRemoteCommandEvent) -> NowPlayingCenter.Command?
    ) {
        remote.addTarget { @Sendable [continuation] event in
            guard let command = command(event) else { return .commandFailed }
            continuation.yield(command)
            return .success
        }
    }

    private func artwork(_ cover: CGImage) -> MPMediaItemArtwork {
        let size = CGSize(width: cover.width, height: cover.height)
        // Called on a queue of the system's choosing, so it can't be @MainActor.
        return MPMediaItemArtwork(boundsSize: size) { @Sendable _ in
            #if os(macOS)
                NSImage(cgImage: cover, size: size)
            #else
                UIImage(cgImage: cover)
            #endif
        }
    }
}
