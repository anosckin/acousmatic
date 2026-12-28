@testable import Acousmatic
import Foundation

/// The app's player and library, with audio, a Lock Screen and a clock that the
/// test controls.
@MainActor
final class TestPlayer {
    let audio = FakeAudio()
    let lockScreen = FakeLockScreen()
    let time = FakeTime()
    let service: PlayerService
    let library: BookRepository
    /// Every place that was stored, in order.
    let saves = Locked<[TimeInterval]>([])
    let saveError = Locked<Error?>(nil)
    let sessionError = Locked<Error?>(nil)
    private let settings = Handoff<Result<Settings, Error>>()
    private var failures: AsyncStream<PlayerFailure>

    init(_ books: Book..., replacing change: (inout BookRepository) -> Void = { _ in }) async throws {
        var files = BookFileDataSource.unused
        files.audioURL = Self.url
        files.cover = { _, _ in nil }
        files.delete = { _ in }
        let local = LocalDataSource(stack: CoreDataStack(inMemory: true))
        for book in books {
            try await local.upsert(book)
            audio.lengths[Self.url(of: book.id)] = book.duration
        }
        library = .live(local: local, files: files, time: time.client)

        var repository = library
        repository.savePosition = { [library, saves, saveError] position, playedAt, id in
            if let error = saveError.value { throw error }
            try await library.savePosition(position, playedAt, id)
            saves.change { $0.append(position) }
        }
        change(&repository)
        var settingsRepository = SettingsRepository.unused
        settingsRepository.settingsStream = { [settings] in AsyncThrowingStream { try await settings.next()?.get() } }

        service = .live(
            bookRepository: repository,
            settingsRepository: settingsRepository,
            audio: audio.client,
            audioSession: AudioSession { [sessionError] in
                if let error = sessionError.value { throw error }
            },
            nowPlaying: lockScreen.client,
            time: time.client
        )
        failures = await service.failureStream()
        service.start()
    }

    nonisolated static func url(of bookId: UUID) -> URL {
        URL(filePath: "/books/\(bookId.uuidString).m4b")
    }

    /// Time passes and the book plays on, reported every half second of the book
    /// like AVPlayer does.
    func listen(for seconds: TimeInterval, reportingEvery step: TimeInterval = 0.5) async {
        let speed = audio.speed ?? 1
        for _ in 0 ..< Int((seconds * speed / step).rounded()) where audio.isPlaying {
            time.advance(by: step / speed)
            await audio.advance(by: step)
        }
    }

    func change(_ settings: Settings) async {
        await self.settings.send(.success(settings))
    }

    func loseSettings() async {
        await settings.send(.failure(Failure()))
    }

    var state: PlayerState? {
        get async {
            for await state in await service.stateStream() {
                return state
            }
            return nil
        }
    }

    var timer: SleepTimer? {
        get async {
            for await timer in await service.timerStream() {
                return timer
            }
            return nil
        }
    }

    func stored(_ book: Book) async throws -> Book? {
        try await library.fetch(book.id)
    }

    /// What the user was told since the last time this was asked.
    func takeFailures() async -> [PlayerFailure] {
        let reported = failures
        failures = await service.failureStream()
        // A cancelled task still gets what is already there, but doesn't wait for more.
        let task = Task {
            var failures: [PlayerFailure] = []
            for await failure in reported { failures.append(failure) }
            return failures
        }
        task.cancel()
        return await task.value
    }
}

extension PlayerFailure: @retroactive Equatable {
    public static func == (first: PlayerFailure, second: PlayerFailure) -> Bool {
        switch (first, second) {
        case let (.cannotPlay(first), .cannotPlay(second)): first == second
        case let (.placeNotSaved(first), .placeNotSaved(second)): first == second
        default: false
        }
    }
}
