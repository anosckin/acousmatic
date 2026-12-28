@testable import Acousmatic
import Foundation
import Testing

@MainActor @Suite(.timeLimit(.minutes(1)))
struct PlayerViewModelTests {
    private let library: TestLibrary
    private let settings: SettingsRepository
    private let player = FakePlayer()
    private let book = Book.sample(position: 120)

    init() throws {
        library = try TestLibrary()
        settings = .live(local: library.local)
    }

    private func makeViewModel(
        books: BookRepository? = nil,
        settings: SettingsRepository? = nil
    ) -> PlayerViewModel {
        PlayerViewModel(
            bookId: book.id,
            bookRepository: books ?? library.books,
            settingsRepository: settings ?? self.settings,
            player: player.service
        )
    }

    private func loaded() async throws -> PlayerViewModel {
        try await library.local.upsert(book)
        let viewModel = makeViewModel()
        await viewModel.setup()
        return viewModel
    }

    // MARK: - Loading

    @Test func showsTheBookWhereItWasLeft() async throws {
        let data = try #require(try await loaded().viewState.data)
        #expect(data.book == book)
        #expect(data.settings == .default)
        #expect(data.position == 120)
        #expect(data.chapter?.number == 2)
        #expect(data.scrubRange == 100 ... 200)
        #expect(!data.isPlaying)
        #expect(data.timer == nil)
        #expect(data.timerLeft == nil)
    }

    /// The screen calls it each time it appears.
    @Test func loadsOnlyOnce() async throws {
        let timesRead = Locked(0)
        var books = library.books
        books.fetch = { [book] _ in timesRead.change { $0 += 1 }; return book }
        let viewModel = makeViewModel(books: books)
        await viewModel.setup()
        await viewModel.setup()
        #expect(timesRead.value == 1)
    }

    @Test func aBookThatIsGoneIsNotFound() async {
        let viewModel = makeViewModel()
        await viewModel.setup()
        #expect(viewModel.viewState.isNotFound)
    }

    @Test func saysSoWhenTheBookCannotBeRead() async {
        var books = library.books
        books.fetch = { _ in throw Failure() }
        let viewModel = makeViewModel(books: books)
        await viewModel.setup()
        #expect(viewModel.viewState.error?.title == "Couldn't Open This Book")
    }

    @Test func saysSoWhenTheSettingsCannotBeRead() async throws {
        try await library.local.upsert(book)
        var settings = settings
        settings.get = { throw Failure() }
        let viewModel = makeViewModel(settings: settings)
        await viewModel.setup()
        #expect(viewModel.viewState.error?.title == "Couldn't Load Your Speed and Skip Length")
    }

    @Test func saysSoWhenTheBookCannotBeFollowedAnymore() async throws {
        try await library.local.upsert(book)
        var books = library.books
        books.bookStream = { _ in AsyncThrowingStream { $0.finish(throwing: Failure()) } }
        let viewModel = makeViewModel(books: books)
        await viewModel.setup()
        await wait(for: "the error") { viewModel.viewState.error != nil }
        #expect(viewModel.viewState.error?.title == "Couldn't Open This Book")
    }

    @Test func saysSoWhenTheSettingsCannotBeFollowedAnymore() async throws {
        try await library.local.upsert(book)
        var settings = settings
        settings.settingsStream = { AsyncThrowingStream { $0.finish(throwing: Failure()) } }
        let viewModel = makeViewModel(settings: settings)
        await viewModel.setup()
        await wait(for: "the error") { viewModel.viewState.error != nil }
        #expect(viewModel.viewState.error?.title == "Couldn't Load Your Speed and Skip Length")
    }

    @Test func aBookDeletedWhileItIsOpenIsNotFound() async throws {
        let viewModel = try await loaded()
        try await library.local.delete(Book.self, id: book.id)
        await wait(for: "the book to go") { viewModel.viewState.isNotFound }
    }

    @Test func isGoneOnceItsScreenIs() async throws {
        var viewModel: PlayerViewModel? = try await loaded()
        weak let remaining = viewModel
        viewModel = nil
        #expect(remaining == nil)
    }

    // MARK: - Following

    @Test func followsThePlayer() async throws {
        let viewModel = try await loaded()
        player.show(PlayerState(bookId: book.id, isPlaying: true, position: 210))
        await wait(for: "the book to play") { viewModel.viewState.data?.isPlaying == true }
        #expect(viewModel.viewState.data?.position == 210)
        #expect(viewModel.viewState.data?.chapter?.number == 3)
        #expect(viewModel.viewState.data?.scrubRange == 200 ... 300)
    }

    @Test func anotherBookPlayingIsNotThisOne() async throws {
        let viewModel = try await loaded()
        player.show(PlayerState(bookId: book.id, isPlaying: true, position: 210))
        await wait(for: "the book to play") { viewModel.viewState.data?.isPlaying == true }
        player.show(PlayerState(bookId: UUID(), isPlaying: true, position: 5))
        await wait(for: "the other book") { viewModel.viewState.data?.playback == nil }
        #expect(viewModel.viewState.data?.isPlaying == false)
        #expect(viewModel.viewState.data?.position == 120)
    }

    @Test func followsASavedPlaceAndTheSettings() async throws {
        let viewModel = try await loaded()
        try await library.books.savePosition(30, nil, book.id)
        await wait(for: "the new place") { viewModel.viewState.data?.position == 30 }
        try await settings.setSkipInterval(10)
        await wait(for: "the new skip length") { viewModel.viewState.data?.settings.skipInterval == 10 }
        #expect(viewModel.viewState.data?.position == 30)
    }

    @Test func followsTheTimer() async throws {
        let viewModel = try await loaded()
        player.show(.minutes(15, left: 899))
        await wait(for: "the timer") { viewModel.viewState.data?.timer != nil }
        #expect(viewModel.viewState.data?.timerLeft == 899)
        player.show(nil as SleepTimer?)
        await wait(for: "the timer to stop") { viewModel.viewState.data?.timer == nil }
        #expect(viewModel.viewState.data?.timerLeft == nil)
    }

    // MARK: - Buttons

    @Test func theButtonsAreAboutThisBook() async throws {
        let viewModel = try await loaded()
        await viewModel.togglePlayback(wasPlaying: false)
        await viewModel.togglePlayback(wasPlaying: true)
        await viewModel.move(to: book.chapters[2])
        await viewModel.seek(to: 42)
        await viewModel.skip(.forward)
        await viewModel.skipChapter(.back)
        await viewModel.setTimer(.lasting(15))
        await viewModel.setTimer(nil)
        #expect(player.calls.value == [
            .play(book.id), .pause, .seek(book.id, 200), .seek(book.id, 42), .skip(book.id, .forward),
            .skipChapter(book.id, .back), .setTimer(.minutes(15, left: 900)), .setTimer(nil),
        ])
    }

    @Test func aNewSpeedIsStoredAndShown() async throws {
        let viewModel = try await loaded()
        await viewModel.setPlaybackSpeed(1.5)
        await wait(for: "the new speed") { viewModel.viewState.data?.settings.playbackSpeed == 1.5 }
        #expect(try await settings.get().playbackSpeed == 1.5)
        #expect(viewModel.alertError == nil)
    }

    @Test func saysSoWhenTheSpeedIsNotStored() async throws {
        try await library.local.upsert(book)
        var settings = settings
        settings.setPlaybackSpeed = { _ in throw Failure() }
        let viewModel = makeViewModel(settings: settings)
        await viewModel.setup()
        await viewModel.setPlaybackSpeed(1.5)
        #expect(viewModel.alertError?.title == "Couldn't Change the Speed")
        #expect(viewModel.viewState.data?.settings.playbackSpeed == 1)
    }

    // MARK: - Time left on the timer

    private func timeLeft(
        _ timer: SleepTimer,
        in book: Book = .sample(),
        at position: TimeInterval = 20,
        speed: Double = 1
    ) -> TimeInterval? {
        var data = PlayerData(book: book, settings: Settings(playbackSpeed: speed, skipInterval: 30, bookOrder: .recent))
        data.playback = PlayerState(bookId: book.id, isPlaying: true, position: position)
        data.timer = timer
        return data.timerLeft
    }

    @Test func chaptersLastUntilTheEndOfTheLastOne() {
        #expect(timeLeft(.chapters(1)) == 80)
        #expect(timeLeft(.chapters(2)) == 180)
        #expect(timeLeft(.chapters(3)) == 280)
        #expect(timeLeft(.chapters(9)) == 280)
    }

    @Test func chaptersGoByFasterAtAHigherSpeedButMinutesDoNot() {
        #expect(timeLeft(.chapters(1), speed: 2) == 40)
        #expect(timeLeft(.minutes(15, left: 600), speed: 2) == 600)
    }

    @Test func aBookWithoutChaptersLastsUntilItsEnd() {
        #expect(timeLeft(.chapters(1), in: .sample(chapterStarts: [])) == 280)
    }

    @Test func nothingIsLeftAtTheEnd() {
        #expect(timeLeft(.chapters(1), at: 300) == 0)
        #expect(timeLeft(.chapters(1), at: 300.1) == 0)
    }
}

private extension PlayerViewModel.ViewState {
    var data: PlayerData? {
        if case let .loaded(data) = self { data } else { nil }
    }

    var error: UserFacingError? {
        if case let .error(error) = self { error } else { nil }
    }

    var isNotFound: Bool {
        if case .notFound = self { true } else { false }
    }
}
