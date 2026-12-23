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
    private(set) var books: [Book] = []
    private(set) var isImporting = false
    var alertError: UserFacingError?

    /// The last book listened to. A finished one has nothing left to continue.
    var bookToContinue: Book? {
        books
            .filter { $0.lastPlayedAt != nil && !$0.isFinished }
            .max { ($0.lastPlayedAt ?? .distantPast) < ($1.lastPlayedAt ?? .distantPast) }
    }

    private static let loadError = UserFacingError(
        title: "Couldn't Load Your Library",
        message: "Acousmatic couldn't read your saved books. Close the app and open it again."
    )

    private static let settingsError = UserFacingError(
        title: "Couldn't Load Your Playback Speed",
        message: "Acousmatic couldn't read it, so it can't tell how much time is left. Close the app and open it again."
    )

    private let repository: BookRepositoryProtocol
    private let settingsRepository: SettingsRepositoryProtocol
    private let importer: ImportServiceProtocol
    private let player: PlayerServiceProtocol
    private var playback: PlayerState?
    private var settings = Settings.default
    private var booksWatcher: Task<Void, Never>?
    private var settingsWatcher: Task<Void, Never>?
    private var playerWatcher: Task<Void, Never>?

    init(
        repository: BookRepositoryProtocol = BookRepository(),
        settingsRepository: SettingsRepositoryProtocol = SettingsRepository(),
        importer: ImportServiceProtocol = DependencyContainer.shared.importer,
        player: PlayerServiceProtocol = DependencyContainer.shared.player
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

    func togglePlayback(of book: Book) {
        let isPlaying = isPlaying(book)
        Task {
            if isPlaying {
                await player.pause()
            } else {
                await player.play(book.id)
            }
        }
    }

    func importBook(_ selection: Result<URL, Error>) {
        guard case let .success(url) = selection else {
            alertError = UserFacingError(
                title: "Couldn't Open That File",
                message: "Files didn't hand it over. Try picking it again."
            )
            return
        }
        isImporting = true
        Task {
            do throws(ImportError) {
                try await importer.importBook(from: url)
            } catch {
                alertError = Self.message(for: error, fileName: url.lastPathComponent)
            }
            isImporting = false
        }
    }

    func delete(_ book: Book) {
        Task {
            do {
                try await repository.delete(id: book.id)
            } catch {
                alertError = UserFacingError(
                    title: "Couldn't Delete \(book.title)",
                    message: "It's still in your library. Try deleting it again."
                )
            }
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
