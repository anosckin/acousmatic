@testable import Acousmatic
import Foundation

/// Stands in for the player on a screen: the test says what it's doing, and sees
/// what the screen asked for.
final class FakePlayer: Sendable {
    enum Call: Equatable {
        case play(UUID)
        case pause
        case seek(UUID, TimeInterval)
        case skip(UUID, SkipDirection)
        case skipChapter(UUID, SkipDirection)
        case setTimer(SleepTimer?)
    }

    let calls = Locked<[Call]>([])
    private let states = AsyncStream.makeStream(of: PlayerState?.self)
    private let timers = AsyncStream.makeStream(of: SleepTimer?.self)

    var service: PlayerService {
        var service = PlayerService.unused
        service.stateStream = { [states] in states.stream }
        service.timerStream = { [timers] in timers.stream }
        service.play = { [calls] id in calls.change { $0.append(.play(id)) } }
        service.pause = { [calls] in calls.change { $0.append(.pause) } }
        service.seek = { [calls] id, position in calls.change { $0.append(.seek(id, position)) } }
        service.skip = { [calls] id, direction in calls.change { $0.append(.skip(id, direction)) } }
        service.skipChapter = { [calls] id, direction in calls.change { $0.append(.skipChapter(id, direction)) } }
        service.setTimer = { [calls] timer in calls.change { $0.append(.setTimer(timer)) } }
        return service
    }

    func show(_ state: PlayerState?) {
        states.continuation.yield(state)
    }

    func show(_ timer: SleepTimer?) {
        timers.continuation.yield(timer)
    }
}
