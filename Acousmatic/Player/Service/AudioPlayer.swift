import AVFoundation
import Foundation

/// Plays one file with AVPlayer and reports what happens to it. It makes no
/// decisions: those are PlayerService's.
struct AudioPlayer: Sendable {
    enum Event: Sendable {
        /// Time passed, or playback started or stopped. The system can do that too.
        case changed
        case reachedEnd
        /// It got to the place set with `setStop`.
        case reachedStop
        case failed
        /// A phone call or another app is done with the speaker.
        case interruptionEnded(shouldResume: Bool)
        /// The headphones were unplugged, for example.
        case outputLost
    }

    /// For one listener only.
    var events: @Sendable () -> AsyncStream<Event>
    var progress: @MainActor @Sendable () -> (position: TimeInterval, isPlaying: Bool)

    /// Returns once the file is open and at that position.
    var load: @MainActor @Sendable (_ url: URL, _ position: TimeInterval) async throws -> Void
    var unload: @MainActor @Sendable () -> Void
    var play: @MainActor @Sendable (_ speed: Double) -> Void
    var pause: @MainActor @Sendable () -> Void
    var seek: @MainActor @Sendable (_ position: TimeInterval) async -> Void
    /// Pauses there and reports `reachedStop`. `nil` plays on.
    var setStop: @MainActor @Sendable (_ position: TimeInterval?) -> Void
    var setSpeed: @MainActor @Sendable (_ speed: Double) -> Void
}

extension AudioPlayer {
    static func live() -> Self {
        let player = LiveAudioPlayer()
        return Self(
            events: { player.events },
            progress: { player.progress },
            load: { url, position in try await player.load(url, at: position) },
            unload: { player.unload() },
            play: { speed in player.play(speed: speed) },
            pause: { player.pause() },
            seek: { position in await player.seek(to: position) },
            setStop: { position in player.setStop(at: position) },
            setSpeed: { speed in player.setSpeed(speed) }
        )
    }
}

@MainActor
private final class LiveAudioPlayer {
    nonisolated let events: AsyncStream<AudioPlayer.Event>
    private nonisolated let continuation: AsyncStream<AudioPlayer.Event>.Continuation
    private lazy var player = makePlayer()
    private var playingObservation: NSKeyValueObservation?
    private var stopObserver: Any?

    nonisolated init() {
        (events, continuation) = AsyncStream.makeStream()
    }

    var progress: (position: TimeInterval, isPlaying: Bool) {
        (player.currentTime().seconds, player.timeControlStatus != .paused)
    }

    func load(_ url: URL, at position: TimeInterval) async throws {
        let item = AVPlayerItem(url: url)
        // Made for speech, and keeps voices at their normal pitch.
        item.audioTimePitchAlgorithm = .timeDomain
        player.replaceCurrentItem(with: item)
        try await waitUntilReady(item)
        await seek(to: position)
    }

    func unload() {
        player.replaceCurrentItem(with: nil)
    }

    func play(speed: Double) {
        player.defaultRate = Float(speed)
        player.play()
    }

    func pause() {
        player.pause()
    }

    func seek(to position: TimeInterval) async {
        let time = CMTime(seconds: position, preferredTimescale: 1_000_000)
        await player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    /// The item's own `forwardPlaybackEndTime` looks made for this, but once it's
    /// cleared while playing, the book never stops at the end of the file.
    func setStop(at position: TimeInterval?) {
        if let stopObserver {
            player.removeTimeObserver(stopObserver)
        }
        stopObserver = position.map { position in
            let time = CMTime(seconds: position, preferredTimescale: 1_000_000)
            // Without a queue it reports on the main one.
            return player.addBoundaryTimeObserver(forTimes: [NSValue(time: time)], queue: nil) { [weak self] in
                MainActor.assumeIsolated {
                    self?.player.pause()
                    self?.continuation.yield(.reachedStop)
                }
            }
        }
    }

    func setSpeed(_ speed: Double) {
        player.defaultRate = Float(speed)
        // Setting the rate of a paused player would start it.
        if player.rate != 0 {
            player.rate = Float(speed)
        }
    }

    /// AVPlayer can't seek in a file it hasn't opened yet.
    private func waitUntilReady(_ item: AVPlayerItem) async throws {
        let (changes, continuation) = AsyncStream.makeStream(of: Void.self)
        let observation = item.observe(\.status, options: .initial) { _, _ in continuation.yield() }
        defer { observation.invalidate() }

        for await _ in changes {
            switch item.status {
            case .readyToPlay: return
            case .failed: throw item.error ?? CocoaError(.fileReadCorruptFile)
            case .unknown: continue
            @unknown default: continue
            }
        }
    }

    private func makePlayer() -> AVPlayer {
        let player = AVPlayer()
        playingObservation = player.observe(\.timeControlStatus) { [continuation] _, _ in
            continuation.yield(.changed)
        }
        // Both last as long as the app does, so there is nothing to remove later.
        _ = player.addPeriodicTimeObserver(
            forInterval: CMTime(value: 1, timescale: 2),
            queue: nil
        ) { [continuation] _ in
            continuation.yield(.changed)
        }
        observe(AVPlayerItem.didPlayToEndTimeNotification) { _ in .reachedEnd }
        observe(AVPlayerItem.failedToPlayToEndTimeNotification) { _ in .failed }
        #if os(iOS)
            observe(AVAudioSession.interruptionNotification, as: Self.interruptionEvent)
            observe(AVAudioSession.routeChangeNotification, as: Self.routeEvent)
        #endif
        return player
    }

    private func observe(
        _ name: Notification.Name,
        as event: @escaping @Sendable (Notification) -> AudioPlayer.Event?
    ) {
        NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [continuation] notification in
            if let event = event(notification) {
                continuation.yield(event)
            }
        }
    }

    #if os(iOS)
        private nonisolated static func interruptionEvent(_ notification: Notification) -> AudioPlayer.Event? {
            // Only the end matters. AVPlayer pauses itself when one begins.
            guard
                let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                AVAudioSession.InterruptionType(rawValue: type) == .ended
            else { return nil }
            let options = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            return .interruptionEnded(
                shouldResume: AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume)
            )
        }

        private nonisolated static func routeEvent(_ notification: Notification) -> AudioPlayer.Event? {
            guard
                let reason = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                AVAudioSession.RouteChangeReason(rawValue: reason) == .oldDeviceUnavailable
            else { return nil }
            return .outputLost
        }
    #endif
}
