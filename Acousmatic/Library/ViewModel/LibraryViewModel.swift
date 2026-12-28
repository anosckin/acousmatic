import Foundation
import Observation

@MainActor @Observable
final class LibraryViewModel {
    enum ViewState {
        case idle
        case loading
        case loaded
        case error(UserFacingError)
    }

    private(set) var viewState: ViewState = .idle
    /// By title.
    private var books: [Book] = []
    private(set) var isImporting = false
    var alertError: UserFacingError?

    var isEmpty: Bool {
        books.isEmpty
    }

    var unfinishedBooks: [Book] {
        inOrder(books.filter { !$0.isFinished })
    }

    var finishedBooks: [Book] {
        inOrder(books.filter(\.isFinished))
    }

    /// The last book listened to, unless there's nothing left of it. Marking it
    /// as finished takes it away too, until it's played again.
    var bookToContinue: Book? {
        books
            .filter { book in
                guard let playedAt = book.lastPlayedAt, !book.isEnd(book.position) else { return false }
                return playedAt > book.finishedAt ?? .distantPast || isPlaying(book)
            }
            .max { ($0.lastPlayedAt ?? .distantPast) < ($1.lastPlayedAt ?? .distantPast) }
    }

    private static let loadError = UserFacingError(
        title: "Couldn't Load Your Library",
        message: "Acousmatic couldn't read your saved books. Close the app and open it again."
    )

    private static let settingsError = UserFacingError(
        title: "Couldn't Load Your Settings",
        message: "Acousmatic couldn't read your playback speed and book order. Close the app and open it again."
    )

    private let repository: BookRepository
    private let settingsRepository: SettingsRepository
    private let importer: ImportService
    private let player: PlayerService
    private var playback: PlayerState?
    private var settings = Settings.default
    private var booksWatcher: Task<Void, Never>?
    private var settingsWatcher: Task<Void, Never>?
    private var playerWatcher: Task<Void, Never>?

    init(
        repository: BookRepository = .live(),
        settingsRepository: SettingsRepository = .live(),
        importer: ImportService = DependencyContainer.shared.importer,
        player: PlayerService = DependencyContainer.shared.player
    ) {
        self.repository = repository
        self.settingsRepository = settingsRepository
        self.importer = importer
        self.player = player
    }

    func setup() async {
        guard case .idle = viewState else { return }
        viewState = .loading
        do {
            books = try await repository.fetchAll()
        } catch {
            viewState = .error(Self.loadError)
            return
        }
        do {
            settings = try await settingsRepository.get()
        } catch {
            viewState = .error(Self.settingsError)
            return
        }
        viewState = .loaded
        startWatchingBooks()
        startWatchingSettings()
        startWatchingPlayer()
    }

    func isPlaying(_ book: Book) -> Bool {
        playback?.bookId == book.id && playback?.isPlaying == true
    }

    /// Live while the book is open in the player, and the saved place otherwise.
    func position(in book: Book) -> TimeInterval {
        guard let playback, playback.bookId == book.id else { return book.position }
        return playback.position
    }

    func listeningTime(for length: TimeInterval) -> TimeInterval {
        settings.listeningTime(for: length)
    }

    /// Told what the book was doing at the tap, because that can change before
    /// this runs.
    func togglePlayback(of book: Book, wasPlaying: Bool) async {
        if wasPlaying {
            await player.pause()
        } else {
            await player.play(book.id)
        }
    }

    /// Call this as soon as the picker is done, and then `importBook`. The busy
    /// state and the error can't wait for a task to start. `nil` without a file.
    func startImport(_ selection: Result<URL, Error>) -> URL? {
        guard case let .success(url) = selection else {
            alertError = UserFacingError(
                title: "Couldn't Open That File",
                message: "Files didn't hand it over. Try picking it again."
            )
            return nil
        }
        isImporting = true
        return url
    }

    func importBook(_ url: URL) async {
        do throws(ImportError) {
            try await importer.importBook(url)
        } catch {
            alertError = Self.message(for: error, fileName: url.lastPathComponent)
        }
        isImporting = false
    }

    func setFinished(_ isFinished: Bool, _ book: Book) async {
        do {
            try await repository.setFinished(isFinished, book.id)
        } catch {
            alertError = UserFacingError(
                title: "Couldn't Mark \(book.title) as \(isFinished ? "Finished" : "Unfinished")",
                message: "It's still where it was in your library. Try marking it again."
            )
        }
    }

    func delete(_ book: Book) async {
        do {
            try await repository.delete(book.id)
        } catch {
            alertError = UserFacingError(
                title: "Couldn't Delete \(book.title)",
                message: "It's still in your library. Try deleting it again."
            )
        }
    }

    private func inOrder(_ books: [Book]) -> [Book] {
        switch settings.bookOrder {
        case .recent: books.sorted { $0.lastUsedAt > $1.lastUsedAt }
        case .title: books
        }
    }

    private static func message(for error: ImportError, fileName: String) -> UserFacingError {
        switch error {
        case let .alreadyInLibrary(title):
            UserFacingError(
                title: "\(title) Is Already in Your Library",
                message: "There's no need to add it again. Open it from the list to pick up where you left off."
            )
        case .unreadable:
            UserFacingError(
                title: "Couldn't Read \(fileName)",
                message: "It may be damaged, or not really an audiobook. Check that it plays in another app, then add it again."
            )
        case .copyProtected:
            UserFacingError(
                title: "\(fileName) Is Copy-Protected",
                message: "It only plays in the app it was bought for. Acousmatic can add audiobooks without protection."
            )
        case .notEnoughSpace:
            UserFacingError(
                title: "No Room for \(fileName)",
                message: "Acousmatic keeps its own copy of each book. Free up some space, then add it again."
            )
        case .notSaved:
            UserFacingError(
                title: "Couldn't Add \(fileName)",
                message: "The file is fine, but it couldn't be saved to your library. Try adding it again."
            )
        }
    }

    private func startWatchingBooks() {
        booksWatcher?.cancel()
        booksWatcher = Task { [weak self, repository] in
            do {
                for try await books in await repository.booksStream() {
                    self?.books = books
                }
            } catch {
                self?.viewState = .error(Self.loadError)
            }
        }
    }

    private func startWatchingSettings() {
        settingsWatcher?.cancel()
        settingsWatcher = Task { [weak self, settingsRepository] in
            do {
                for try await settings in await settingsRepository.settingsStream() {
                    self?.settings = settings
                }
            } catch {
                self?.viewState = .error(Self.settingsError)
            }
        }
    }

    private func startWatchingPlayer() {
        playerWatcher?.cancel()
        playerWatcher = Task { [weak self, player] in
            for await state in await player.stateStream() {
                self?.playback = state
            }
        }
    }

    isolated deinit {
        booksWatcher?.cancel()
        settingsWatcher?.cancel()
        playerWatcher?.cancel()
    }
}
