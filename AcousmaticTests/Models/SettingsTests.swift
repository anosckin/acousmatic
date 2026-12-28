@testable import Acousmatic
import Foundation
import Testing

struct SettingsTests {
    @Test(arguments: [(1, 3600), (2, 1800), (0.5, 7200), (1.5, 2400)])
    func listeningTakesLessTimeAtAHigherSpeed(speed: Double, seconds: TimeInterval) {
        var settings = Settings.default
        settings.playbackSpeed = speed
        #expect(settings.listeningTime(for: 3600) == seconds)
    }

    @Test func nothingLeftTakesNoTime() {
        #expect(Settings.default.listeningTime(for: 0) == 0)
    }

    /// The slider can't show anything else.
    @Test(arguments: Settings.quickSpeeds + [Settings.default.playbackSpeed])
    func everySpeedToPickIsOnTheSlider(speed: Double) {
        #expect(Settings.speedRange.contains(speed))
        let steps = (speed - Settings.speedRange.lowerBound) / Settings.speedStep
        #expect(abs(steps - steps.rounded()) < 0.0001)
    }

    @Test(arguments: Settings.quickSkips + [Double(Settings.default.skipInterval)])
    func everySkipLengthToPickIsOnTheSlider(seconds: Double) {
        #expect(Settings.skipRange.contains(seconds))
        #expect((seconds - Settings.skipRange.lowerBound).truncatingRemainder(dividingBy: Settings.skipStep) == 0)
    }
}
