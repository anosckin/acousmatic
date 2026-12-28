@testable import Acousmatic
import Testing

@Suite(.timeLimit(.minutes(1)))
struct SettingsRepositoryTests {
    private let settings = SettingsRepository.live(local: LocalDataSource(stack: CoreDataStack(inMemory: true)))

    @Test func startsWithTheDefaults() async throws {
        #expect(try await settings.get() == .default)
    }

    @Test func eachChangeLeavesTheOthersAlone() async throws {
        try await settings.setPlaybackSpeed(1.35)
        #expect(try await settings.get() == Settings(playbackSpeed: 1.35, skipInterval: 30, bookOrder: .recent))
        try await settings.setSkipInterval(45)
        #expect(try await settings.get() == Settings(playbackSpeed: 1.35, skipInterval: 45, bookOrder: .recent))
        try await settings.setBookOrder(.title)
        #expect(try await settings.get() == Settings(playbackSpeed: 1.35, skipInterval: 45, bookOrder: .title))
    }

    @Test func theFirstChangesAtTheSameTimeAreAllKept() async throws {
        async let speed: Void = settings.setPlaybackSpeed(2)
        async let skip: Void = settings.setSkipInterval(10)
        async let order: Void = settings.setBookOrder(.title)
        _ = try await (speed, skip, order)
        #expect(try await settings.get() == Settings(playbackSpeed: 2, skipInterval: 10, bookOrder: .title))
    }

    @Test func everyChangeIsFollowed() async throws {
        var stream = await settings.settingsStream().makeAsyncIterator()
        #expect(try await stream.next() == .default)
        try await settings.setPlaybackSpeed(2)
        #expect(try await stream.next()?.playbackSpeed == 2)
        try await settings.setBookOrder(.title)
        #expect(try await stream.next()?.bookOrder == .title)
    }
}
