import AVFoundation

protocol AudioSessionProtocol: Sendable {
    /// Lets the book play with the screen locked and the ringer off.
    func activate() throws
}

struct AudioSession: AudioSessionProtocol {
    /// The Mac has no audio sessions.
    func activate() throws {
        #if os(iOS)
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, policy: .longFormAudio)
            try session.setActive(true)
        #endif
    }
}
