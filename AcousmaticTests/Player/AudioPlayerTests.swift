@testable import Acousmatic
import AVFoundation
import Testing

/// The real audio player, with files of silence. The system's notifications reach
/// every player in the process, so these run one at a time.
@MainActor @Suite(.serialized, .timeLimit(.minutes(1)))
struct AudioPlayerTests {
    private let player = AudioPlayer.live()
    private let folder: TemporaryFolder

    init() throws {
        folder = try TemporaryFolder()
        // It only starts to listen once it's used.
        _ = player.progress()
    }

    /// Ten seconds long.
    private func makeBook() async throws -> URL {
        let file = folder.url.appending(path: "silence.m4b")
        try await SilentBook().write(to: file)
        return file
    }

    /// The first event that isn't about time passing.
    private func nextEvent() async -> AudioPlayer.Event? {
        for await event in player.events() {
            if case .changed = event { continue }
            return event
        }
        return nil
    }

    // MARK: - Files

    /// A book that started at 0 instead would lose its place at the next save.
    @Test(arguments: [0, 7.25] as [TimeInterval])
    func aFileIsAtItsPlaceOnceItIsOpen(position: TimeInterval) async throws {
        try await player.load(makeBook(), position)
        #expect(abs(player.progress().position - position) < 0.001)
        #expect(!player.progress().isPlaying)
    }

    @Test func seekingIsExact() async throws {
        try await player.load(makeBook(), 0)
        await player.seek(3.456)
        #expect(abs(player.progress().position - 3.456) < 0.001)
    }

    @Test func aFileThatCannotBeOpenedIsAnError() async throws {
        await #expect(throws: (any Error).self) {
            try await player.load(folder.url.appending(path: "gone.m4b"), 0)
        }
        let damaged = try folder.write(Data(repeating: 255, count: 5000), to: "damaged.m4b")
        await #expect(throws: (any Error).self) { try await player.load(damaged, 0) }
        // The next one still opens.
        try await player.load(makeBook(), 5)
        #expect(abs(player.progress().position - 5) < 0.001)
    }

    @Test func aNewSpeedDoesNotStartAPausedFile() async throws {
        try await player.load(makeBook(), 5)
        player.setSpeed(2)
        #expect(!player.progress().isPlaying)
    }

    @Test func stopsWhereItWasTold() async throws {
        try await player.load(makeBook(), 5)
        player.setStop(5.2)
        player.play(1)
        #expect(player.progress().isPlaying)
        guard case .reachedStop = await nextEvent() else {
            Issue.record("Expected the stop")
            return
        }
        #expect(!player.progress().isPlaying)
        // A busy Mac can be late, but it doesn't play on to the end.
        #expect((5.19 ..< 7).contains(player.progress().position))
    }

    /// With AVPlayer's own way to stop early, it wouldn't.
    @Test func reachesTheEndAfterAStopWasTakenBack() async throws {
        try await player.load(makeBook(), 9.7)
        player.setStop(9.9)
        player.play(1)
        player.setStop(nil)
        guard case .reachedEnd = await nextEvent() else {
            Issue.record("Expected the end")
            return
        }
        #expect(player.progress().position > 9.9)
    }

    // MARK: - What the system says

    private func post(_ name: Notification.Name, _ info: [String: UInt] = [:]) {
        NotificationCenter.default.post(name: name, object: nil, userInfo: info)
    }

    /// What it makes of those. Another one always follows, so a missing event is
    /// noticed at once.
    private func event(after post: () -> Void) async -> AudioPlayer.Event? {
        post()
        self.post(AVPlayerItem.failedToPlayToEndTimeNotification)
        return await nextEvent()
    }

    @Test func aFileThatPlayedToItsEndReachedTheEnd() async {
        guard case .reachedEnd = await event(after: { post(AVPlayerItem.didPlayToEndTimeNotification) }) else {
            Issue.record("Expected the end")
            return
        }
    }

    @Test func aFileThatStopsHalfwayFailed() async {
        guard case .failed = await event(after: {}) else {
            Issue.record("Expected a failure")
            return
        }
    }

    // The Mac has no audio session, so nothing interrupts it.
    #if os(iOS)
        private func postInterruption(_ type: AVAudioSession.InterruptionType, options: AVAudioSession.InterruptionOptions?) {
            var info = [AVAudioSessionInterruptionTypeKey: type.rawValue]
            info[AVAudioSessionInterruptionOptionKey] = options?.rawValue
            post(AVAudioSession.interruptionNotification, info)
        }

        private func postRouteChange(_ reason: AVAudioSession.RouteChangeReason) {
            post(AVAudioSession.routeChangeNotification, [AVAudioSessionRouteChangeReasonKey: reason.rawValue])
        }

        @Test(arguments: [(.shouldResume, true), ([], false), (nil, false)] as [(AVAudioSession.InterruptionOptions?, Bool)])
        func aCallThatEndsSaysWhetherToPlayOn(options: AVAudioSession.InterruptionOptions?, resumes: Bool) async {
            guard case .interruptionEnded(resumes) = await event(after: { postInterruption(.ended, options: options) }) else {
                Issue.record("Expected the end of an interruption")
                return
            }
        }

        /// AVPlayer already pauses by itself then.
        @Test func aCallThatStartsIsNotReported() async {
            let event = await event(after: {
                postInterruption(.began, options: nil)
                post(AVAudioSession.interruptionNotification)
            })
            guard case .failed = event else {
                Issue.record("Expected only what was posted last")
                return
            }
        }

        @Test func unpluggedHeadphonesAreALostOutput() async {
            guard case .outputLost = await event(after: { postRouteChange(.oldDeviceUnavailable) }) else {
                Issue.record("Expected a lost output")
                return
            }
        }

        /// Plugging headphones in, for example, doesn't pause the book.
        @Test(arguments: [
            AVAudioSession.RouteChangeReason.newDeviceAvailable, .categoryChange, .override, .wakeFromSleep,
            .routeConfigurationChange, .unknown,
        ])
        func otherOutputChangesAreNotReported(reason: AVAudioSession.RouteChangeReason) async {
            let event = await event(after: {
                postRouteChange(reason)
                post(AVAudioSession.routeChangeNotification)
            })
            guard case .failed = event else {
                Issue.record("Expected only what was posted last")
                return
            }
        }
    #endif
}
