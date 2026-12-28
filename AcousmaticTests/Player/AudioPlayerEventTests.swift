@testable import Acousmatic
import AVFoundation
import Testing

/// What the real audio player makes of the system's notifications. They reach
/// every player in the process, so these run one at a time.
@MainActor @Suite(.serialized, .timeLimit(.minutes(1)))
struct AudioPlayerEventTests {
    private let player = AudioPlayer.live()

    init() {
        // It only starts to listen once it's used.
        _ = player.progress()
    }

    /// The first event that isn't about time passing.
    private func nextEvent() async -> AudioPlayer.Event? {
        for await event in player.events() {
            if case .changed = event { continue }
            return event
        }
        return nil
    }

    private func post(_ name: Notification.Name, _ info: [String: UInt] = [:]) {
        NotificationCenter.default.post(name: name, object: nil, userInfo: info)
    }

    @Test func aFileThatPlayedToItsEndReachedTheEnd() async {
        post(AVPlayerItem.didPlayToEndTimeNotification)
        guard case .reachedEnd = await nextEvent() else {
            Issue.record("Expected the end")
            return
        }
    }

    @Test func aFileThatStopsHalfwayFailed() async {
        post(AVPlayerItem.failedToPlayToEndTimeNotification)
        guard case .failed = await nextEvent() else {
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

        @Test(arguments: [(.shouldResume, true), ([], false), (nil, false)] as [(AVAudioSession.InterruptionOptions?, Bool)])
        func aCallThatEndsSaysWhetherToPlayOn(options: AVAudioSession.InterruptionOptions?, resumes: Bool) async {
            postInterruption(.ended, options: options)
            guard case .interruptionEnded(resumes) = await nextEvent() else {
                Issue.record("Expected the end of an interruption")
                return
            }
        }

        /// AVPlayer already pauses by itself then.
        @Test func aCallThatStartsIsNotReported() async {
            postInterruption(.began, options: nil)
            post(AVAudioSession.interruptionNotification)
            postInterruption(.ended, options: .shouldResume)
            guard case .interruptionEnded(true) = await nextEvent() else {
                Issue.record("Expected only the end of the interruption")
                return
            }
        }

        @Test func unpluggedHeadphonesAreALostOutput() async {
            post(AVAudioSession.routeChangeNotification, [
                AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue,
            ])
            guard case .outputLost = await nextEvent() else {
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
            post(AVAudioSession.routeChangeNotification, [AVAudioSessionRouteChangeReasonKey: reason.rawValue])
            post(AVAudioSession.routeChangeNotification)
            post(AVPlayerItem.didPlayToEndTimeNotification)
            guard case .reachedEnd = await nextEvent() else {
                Issue.record("Expected only what was posted last")
                return
            }
        }
    #endif
}
