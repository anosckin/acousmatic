import AVFoundation

struct AudioSession: Sendable {
    /// Lets the book play with the screen locked and the ringer off.
    var activate: @Sendable () throws -> Void
}

extension AudioSession {
    /// Does nothing on the Mac, which has no audio sessions.
    static func live() -> Self {
        Self(
            activate: {
                #if os(iOS)
                    let session = AVAudioSession.sharedInstance()
                    try session.setCategory(.playback, mode: .spokenAudio, policy: .longFormAudio)
                    try session.setActive(true)
                #endif
            }
        )
    }
}
