@testable import Acousmatic
import Foundation
import Testing

@MainActor @Suite(.timeLimit(.minutes(1)))
struct LibraryViewModelTests {
    private let library: TestLibrary
    private let settings: SettingsRepository
    private let player = FakePlayer()
    private let dracula = Book.sample(title: "Dracula", addedAt: date("2026-01-01T10:00:00Z"))
    private let emma = Book.sample(title: "Emma", addedAt: date("2026-01-02T10:00:00Z"))
    private let ulysses = Book.sample(title: "Ulysses", addedAt: date("2026-01-03T10:00:00Z"))
    private let file = URL(filePath: "/downloads/Dracula.m4b")

    init() throws {
        library = try TestLibrary()
        settings = .live(local: library.local)
    }

    private func makeViewModel(
        books: BookRepository? = nil,
        settings: SettingsRepository? = nil,
        importer: ImportService = .unused
    ) -> LibraryViewModel {
        LibraryViewModel(
            repository: books ?? library.books,
            settingsRepository: settings ?? self.settings,
            importer: importer,
            player: player.service
        )
    }

    private func loaded(_ books: Book...) async throws -> LibraryViewModel {
        for book in books {
            try await library.local.upsert(book)
        }
        let viewModel = makeViewModel()
        await viewModel.setup()
        return viewModel
    }

    // MARK: - Loading

    @Test func showsTheLibrary() async throws {
        let viewModel = try await loaded(dracula, emma)
        #expect(viewModel.viewState.isLoaded)
        #expect(!viewModel.isEmpty)
        #expect(viewModel.unfinishedBooks.map(\.title) == ["Emma", "Dracula"])
        #expect(viewModel.finishedBooks.isEmpty)
        #expect(viewModel.alertError == nil)
    }

    @Test func anEmptyLibraryIsLoadedToo() async throws {
        let viewModel = try await loaded()
        #expect(viewModel.viewState.isLoaded)
        #expect(viewModel.isEmpty)
        #expect(viewModel.bookToContinue == nil)
    }

    /// The screen calls it each time it appears.
    @Test func loadsOnlyOnce() async throws {
        let timesRead = Locked(0)
        var books = library.books
        books.fetchAll = { timesRead.change { $0 += 1 }; return [] }
        let viewModel = makeViewModel(books: books)
        await viewModel.setup()
        await viewModel.setup()
        #expect(timesRead.value == 1)
    }

    @Test func saysSoWhenTheBooksCannotBeRead() async {
        var books = library.books
        books.fetchAll = { throw Failure() }
        let viewModel = makeViewModel(books: books)
        await viewModel.setup()
        #expect(viewModel.viewState.error?.title == "Couldn't Load Your Library")
    }

    @Test func saysSoWhenTheSettingsCannotBeRead() async {
        var settings = settings
        settings.get = { throw Failure() }
        let viewModel = makeViewModel(settings: settings)
        await viewModel.setup()
        #expect(viewModel.viewState.error?.title == "Couldn't Load Your Settings")
    }

    @Test func saysSoWhenTheBooksCannotBeFollowedAnymore() async {
        var books = library.books
        books.booksStream = { AsyncThrowingStream { $0.finish(throwing: Failure()) } }
        let viewModel = makeViewModel(books: books)
        await viewModel.setup()
        await wait(for: "the error") { viewModel.viewState.error != nil }
        #expect(viewModel.viewState.error?.title == "Couldn't Load Your Library")
    }

    @Test func saysSoWhenTheSettingsCannotBeFollowedAnymore() async {
        var settings = settings
        settings.settingsStream = { AsyncThrowingStream { $0.finish(throwing: Failure()) } }
        let viewModel = makeViewModel(settings: settings)
        await viewModel.setup()
        await wait(for: "the error") { viewModel.viewState.error != nil }
        #expect(viewModel.viewState.error?.title == "Couldn't Load Your Settings")
    }

    @Test func followsBooksThatComeAndGo() async throws {
        let viewModel = try await loaded(dracula)
        try await library.local.upsert(emma)
        await wait(for: "the new book") { viewModel.unfinishedBooks.count == 2 }
        #expect(viewModel.unfinishedBooks.map(\.title) == ["Emma", "Dracula"])
        try await library.local.delete(Book.self, id: dracula.id)
        await wait(for: "the book to go") { viewModel.unfinishedBooks.count == 1 }
        #expect(viewModel.unfinishedBooks == [emma])
    }

    @Test func isGoneOnceItsScreenIs() async throws {
        var viewModel: LibraryViewModel? = try await loaded(dracula)
        weak let remaining = viewModel
        viewModel = nil
        #expect(remaining == nil)
    }

    // MARK: - Order

    @Test func theBookLastPlayedOrAddedComesFirst() async throws {
        let played = Book.sample(
            title: "Dracula", addedAt: dracula.addedAt, position: 10, lastPlayedAt: date("2026-01-02T20:00:00Z")
        )
        let viewModel = try await loaded(played, emma, ulysses)
        #expect(viewModel.unfinishedBooks.map(\.title) == ["Ulysses", "Dracula", "Emma"])
    }

    @Test func sortsByTitleWhenThatIsChosen() async throws {
        let viewModel = try await loaded(ulysses, dracula, emma)
        #expect(viewModel.unfinishedBooks.map(\.title) == ["Ulysses", "Emma", "Dracula"])
        try await settings.setBookOrder(.title)
        await wait(for: "the new order") { viewModel.unfinishedBooks.first?.title == "Dracula" }
        #expect(viewModel.unfinishedBooks.map(\.title) == ["Dracula", "Emma", "Ulysses"])
    }

    @Test func finishedBooksHaveTheirOwnListInTheSameOrder() async throws {
        let finishedAt = date("2026-02-01T10:00:00Z")
        let viewModel = try await loaded(
            .sample(title: "Dracula", addedAt: dracula.addedAt, finishedAt: finishedAt),
            emma,
            .sample(title: "Ulysses", addedAt: ulysses.addedAt, finishedAt: finishedAt)
        )
        #expect(viewModel.unfinishedBooks.map(\.title) == ["Emma"])
        #expect(viewModel.finishedBooks.map(\.title) == ["Ulysses", "Dracula"])
    }

    // MARK: - Continue

    @Test func continuesWithTheLastBookPlayed() async throws {
        let viewModel = try await loaded(
            .sample(title: "Dracula", position: 10, lastPlayedAt: date("2026-02-01T10:00:00Z")),
            .sample(title: "Emma", position: 10, lastPlayedAt: date("2026-02-02T10:00:00Z")),
            ulysses
        )
        #expect(viewModel.bookToContinue?.title == "Emma")
    }

    @Test func aBookNobodyPlayedYetIsNotContinued() async throws {
        let viewModel = try await loaded(dracula, emma)
        #expect(viewModel.bookToContinue == nil)
    }

    @Test func aBookAtItsEndIsNotContinued() async throws {
        let viewModel = try await loaded(
            .sample(title: "Dracula", position: 10, lastPlayedAt: date("2026-02-01T10:00:00Z")),
            .sample(title: "Emma", position: 299.5, lastPlayedAt: date("2026-02-02T10:00:00Z"))
        )
        #expect(viewModel.bookToContinue?.title == "Dracula")
    }

    @Test func aFinishedBookIsNotContinuedUntilItIsPlayedAgain() async throws {
        let id = UUID()
        let viewModel = try await loaded(.sample(
            id: id, position: 10, lastPlayedAt: date("2026-02-01T10:00:00Z"), finishedAt: date("2026-02-01T11:00:00Z")
        ))
        #expect(viewModel.bookToContinue == nil)
        try await library.books.savePosition(20, date("2026-02-01T12:00:00Z"), id)
        await wait(for: "the book to come back") { viewModel.bookToContinue != nil }
        #expect(viewModel.bookToContinue?.id == id)
    }

    @Test func aBookFinishedWhileItPlaysStaysUntilItIsPaused() async throws {
        let book = Book.sample(
            position: 10, lastPlayedAt: date("2026-02-01T10:00:00Z"), finishedAt: date("2026-02-01T10:00:02Z")
        )
        let viewModel = try await loaded(book)
        player.show(PlayerState(bookId: book.id, isPlaying: true, position: 12))
        await wait(for: "the book to play") { viewModel.isPlaying(book) }
        #expect(viewModel.bookToContinue == book)
        player.show(PlayerState(bookId: book.id, isPlaying: false, position: 12))
        await wait(for: "the book to pause") { !viewModel.isPlaying(book) }
        #expect(viewModel.bookToContinue == nil)
    }

    // MARK: - Playing

    @Test func theOpenBookFollowsThePlayer() async throws {
        let viewModel = try await loaded(.sample(id: dracula.id, position: 10), emma)
        let book = try #require(viewModel.unfinishedBooks.first { $0.id == dracula.id })
        #expect(viewModel.position(in: book) == 10)
        #expect(!viewModel.isPlaying(book))

        player.show(PlayerState(bookId: dracula.id, isPlaying: true, position: 12.5))
        await wait(for: "the book to play") { viewModel.isPlaying(book) }
        #expect(viewModel.position(in: book) == 12.5)
        #expect(!viewModel.isPlaying(emma))
        #expect(viewModel.position(in: emma) == 0)

        player.show(nil as PlayerState?)
        await wait(for: "the book to close") { !viewModel.isPlaying(book) }
        #expect(viewModel.position(in: book) == 10)
    }

    @Test func timesFollowTheSpeed() async throws {
        let viewModel = try await loaded()
        #expect(viewModel.listeningTime(for: 600) == 600)
        try await settings.setPlaybackSpeed(2)
        await wait(for: "the new speed") { viewModel.listeningTime(for: 600) == 300 }
    }

    @Test func theButtonPlaysOrPausesWhatItShowed() async throws {
        let viewModel = try await loaded(dracula)
        await viewModel.togglePlayback(of: dracula, wasPlaying: false)
        await viewModel.togglePlayback(of: dracula, wasPlaying: true)
        #expect(player.calls.value == [.play(dracula.id), .pause])
    }

    // MARK: - Adding

    @Test func isBusyFromThePickUntilTheBookIsAdded() async {
        let imported = Locked<[URL]>([])
        let (untilDone, done) = AsyncStream.makeStream(of: Void.self)
        let viewModel = makeViewModel(importer: ImportService { url async throws(ImportError) in
            imported.change { $0.append(url) }
            for await _ in untilDone {}
        })
        #expect(!viewModel.isImporting)
        #expect(viewModel.startImport(.success(file)) == file)
        #expect(viewModel.isImporting)

        let importing = Task { await viewModel.importBook(file) }
        await wait(for: "the import to start") { imported.value == [file] }
        #expect(viewModel.isImporting)
        done.finish()
        await importing.value
        #expect(!viewModel.isImporting)
        #expect(viewModel.alertError == nil)
    }

    @Test func saysSoWhenThePickFails() {
        let viewModel = makeViewModel()
        #expect(viewModel.startImport(.failure(Failure())) == nil)
        #expect(viewModel.alertError?.title == "Couldn't Open That File")
        #expect(!viewModel.isImporting)
    }

    @Test(arguments: [
        (ImportError.alreadyInLibrary(title: "Dracula"), "Dracula Is Already in Your Library"),
        (.unreadable, "Couldn't Read Dracula.m4b"),
        (.copyProtected, "Dracula.m4b Is Copy-Protected"),
        (.notEnoughSpace, "No Room for Dracula.m4b"),
        (.notSaved, "Couldn't Add Dracula.m4b"),
    ])
    func saysWhyABookWasNotAdded(error: ImportError, title: String) async throws {
        let viewModel = makeViewModel(importer: ImportService { _ async throws(ImportError) in throw error })
        await viewModel.setup()
        _ = viewModel.startImport(.success(file))
        await viewModel.importBook(file)
        #expect(viewModel.alertError?.title == title)
        #expect(viewModel.alertError?.message.isEmpty == false)
        #expect(!viewModel.isImporting)
        #expect(viewModel.viewState.isLoaded)
    }

    // MARK: - Finishing and deleting

    @Test func marksABookAsFinishedAndBack() async throws {
        let viewModel = try await loaded(dracula)
        await viewModel.setFinished(true, dracula)
        await wait(for: "the book to move") { viewModel.finishedBooks.count == 1 }
        #expect(viewModel.unfinishedBooks.isEmpty)
        await viewModel.setFinished(false, dracula)
        await wait(for: "the book to move back") { viewModel.unfinishedBooks.count == 1 }
        #expect(viewModel.finishedBooks.isEmpty)
        #expect(viewModel.alertError == nil)
    }

    @Test(arguments: [
        (true, "Couldn't Mark Dracula as Finished"),
        (false, "Couldn't Mark Dracula as Unfinished"),
    ])
    func saysSoWhenABookCannotBeMarked(isFinished: Bool, title: String) async {
        var books = library.books
        books.setFinished = { _, _ in throw Failure() }
        let viewModel = makeViewModel(books: books)
        await viewModel.setup()
        await viewModel.setFinished(isFinished, dracula)
        #expect(viewModel.alertError?.title == title)
        #expect(viewModel.viewState.isLoaded)
    }

    @Test func deletesABook() async throws {
        let viewModel = try await loaded(dracula, emma)
        await viewModel.delete(dracula)
        await wait(for: "the book to go") { viewModel.unfinishedBooks.count == 1 }
        #expect(viewModel.unfinishedBooks == [emma])
        #expect(viewModel.alertError == nil)
    }

    @Test func saysSoWhenABookCannotBeDeleted() async {
        var books = library.books
        books.delete = { _ in throw Failure() }
        let viewModel = makeViewModel(books: books)
        await viewModel.setup()
        await viewModel.delete(dracula)
        #expect(viewModel.alertError?.title == "Couldn't Delete Dracula")
        #expect(viewModel.viewState.isLoaded)
    }
}

private extension LibraryViewModel.ViewState {
    var isLoaded: Bool {
        if case .loaded = self { true } else { false }
    }

    var error: UserFacingError? {
        if case let .error(error) = self { error } else { nil }
    }
}
