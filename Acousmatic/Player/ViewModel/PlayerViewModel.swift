import Foundation
import Observation

@MainActor @Observable
final class PlayerViewModel {
    enum ViewState {
        case idle
        case loading
        case loaded(PlayerData)
        case error(UserFacingError)
        case notFound
    }

    private(set) var viewState: ViewState = .idle
    var alertError: UserFacingError?

    private static let bookError = UserFacingError(
        title: "Couldn't Open This Book",
        message: "Acousmatic couldn't read its saved details. Go back to your library and open it again."
    )
    private static let settingsError = UserFacingError(
        title: "Couldn't Load Your Speed and Skip Length",
        message: "Acousmatic couldn't read them, so this book can't be shown. Go back to your library and open it again."
    )

    private let bookId: UUID
    private let bookRepository: BookRepositoryProtocol
    private let settingsRepository: SettingsRepositoryProtocol
    private let player: PlayerServiceProtocol

    private var bookWatcher: Task<Void, Never>?
    private var settingsWatcher: Task<Void, Never>?
    private var playerWatcher: Task<Void, Never>?
    private var timerWatcher: Task<Void, Never>?

    init(
        bookId: UUID,
        bookRepository: BookRepositoryProtocol = BookRepository(),
        settingsRepository: SettingsRepositoryProtocol = SettingsRepository(),
        player: PlayerServiceProtocol = DependencyContainer.shared.player
    ) {
        self.bookId = bookId
        self.bookRepository = bookRepository
        self.settingsRepository = settingsRepository
        self.player = player
    }

    func setup() async {
        guard case .idle = viewState else { return }
        viewState = .loading

        let book: Book
        do {
            guard let found = try await bookRepository.fetch(id: bookId) else {
                viewState = .notFound
                return
            }
            book = found
        } catch {
            viewState = .error(Self.bookError)
            return
        }

        do {
            viewState = try await .loaded(PlayerData(book: book, settings: settingsRepository.get()))
        } catch {
            viewState = .error(Self.settingsError)
            return
        }
        startWatchingBook()
        startWatchingSettings()
        startWatchingPlayer()
        startWatchingTimer()
    }

    func togglePlayback() {
        guard case let .loaded(data) = viewState else { return }
        Task {
            if data.isPlaying {
                await player.pause()
            } else {
                await player.play(bookId)
            }
        }
    }

    /// Only moves. Playing or paused, it stays that way.
    func move(to chapter: Chapter) {
        Task { await seek(to: chapter.start) }
    }

    func skip(_ direction: SkipDirection) {
        Task { await player.skip(bookId, direction) }
    }

    func skipChapter(_ direction: SkipDirection) {
        Task { await player.skipChapter(bookId, direction) }
    }

    func seek(to position: TimeInterval) async {
        await player.seek(bookId, to: position)
    }

    func setTimer(_ timer: SleepTimer?) async {
        await player.setTimer(timer)
    }

    func setPlaybackSpeed(_ speed: Double) async {
        do {
            try await settingsRepository.setPlaybackSpeed(speed)
        } catch {
            alertError = UserFacingError(
                title: "Couldn't Change the Speed",
                message: "Your books still play at the speed you had. Try picking the new one again."
            )
        }
    }

    private func startWatchingBook() {
        bookWatcher?.cancel()
        bookWatcher = Task { [weak self, bookRepository, bookId] in
            do {
                for try await book in await bookRepository.bookStream(id: bookId) {
                    self?.update { $0.book = book }
                }
                self?.viewState = .notFound
            } catch {
                self?.viewState = .error(Self.bookError)
            }
        }
    }

    private func startWatchingSettings() {
        settingsWatcher?.cancel()
        settingsWatcher = Task { [weak self, settingsRepository] in
            do {
                for try await settings in await settingsRepository.settingsStream() {
                    self?.update { $0.settings = settings }
                }
            } catch {
                self?.viewState = .error(Self.settingsError)
            }
        }
    }

    private func startWatchingPlayer() {
        playerWatcher?.cancel()
        playerWatcher = Task { [weak self, player, bookId] in
            for await state in await player.stateStream() {
                self?.update { $0.playback = state?.bookId == bookId ? state : nil }
            }
        }
    }

    private func startWatchingTimer() {
        timerWatcher?.cancel()
        timerWatcher = Task { [weak self, player] in
            for await timer in await player.timerStream() {
                self?.update { $0.timer = timer }
            }
        }
    }

    private func update(_ change: (inout PlayerData) -> Void) {
        guard case var .loaded(data) = viewState else { return }
        change(&data)
        viewState = .loaded(data)
    }

    isolated deinit {
        bookWatcher?.cancel()
        settingsWatcher?.cancel()
        playerWatcher?.cancel()
        timerWatcher?.cancel()
    }
}

struct PlayerData {
    var book: Book
    var settings: Settings
    /// `nil` while the player has another book open, or none.
    var playback: PlayerState?
    var timer: SleepTimer?

    var isPlaying: Bool {
        playback?.isPlaying ?? false
    }

    var position: TimeInterval {
        playback?.position ?? book.position
    }

    var chapter: Chapter? {
        book.chapter(at: position)
    }

    /// Until the timer pauses the book. Minutes are minutes, but chapters go by
    /// faster at a higher speed.
    var timerLeft: TimeInterval? {
        switch timer {
        case nil: nil
        case let .minutes(_, left): left
        case let .chapters(count):
            settings.listeningTime(
                for: max((book.end(ofChapters: count, from: position) ?? book.duration) - position, 0)
            )
        }
    }

    var scrubRange: ClosedRange<TimeInterval> {
        book.scrubRange(at: position)
    }
}
