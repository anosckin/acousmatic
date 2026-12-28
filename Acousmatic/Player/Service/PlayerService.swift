import CoreGraphics
import Foundation

/// Owns playback: which book is open, where it is, and storing that place so
/// every book can be picked up again.
struct PlayerService: Sendable {
    /// Call once, when the app starts.
    var start: @Sendable () -> Void

    /// `nil` when no book is open. Starts with the current state.
    var stateStream: @Sendable () async -> AsyncStream<PlayerState?>
    /// Playback can be started from any screen or the Lock Screen, so its
    /// failures come out in one place instead of being thrown.
    var failureStream: @Sendable () async -> AsyncStream<PlayerFailure>

    /// Picks up where the book was left, or starts over if it was finished.
    var play: @Sendable (_ bookId: UUID) async -> Void
    var pause: @Sendable () async -> Void
    /// Moves the place in a book. Works on a book that isn't open too, without
    /// disturbing the one that is.
    var seek: @Sendable (_ bookId: UUID, _ position: TimeInterval) async -> Void
    var skip: @Sendable (_ bookId: UUID, _ direction: SkipDirection) async -> Void
    var skipChapter: @Sendable (_ bookId: UUID, _ direction: SkipDirection) async -> Void

    /// `nil` when it's off. Starts with the current one.
    var timerStream: @Sendable () async -> AsyncStream<SleepTimer?>
    /// Can be set before anything plays. It waits for that.
    var setTimer: @Sendable (_ timer: SleepTimer?) async -> Void
}

extension PlayerService {
    static func live(
        bookRepository: BookRepository = .live(),
        settingsRepository: SettingsRepository = .live(),
        audio: AudioPlayer = .live(),
        audioSession: AudioSession = .live(),
        nowPlaying: NowPlayingCenter = .live(),
        time: TimeClient = .live()
    ) -> Self {
        let service = LivePlayerService(
            bookRepository: bookRepository,
            settingsRepository: settingsRepository,
            audio: audio,
            audioSession: audioSession,
            nowPlaying: nowPlaying,
            time: time
        )
        return Self(
            start: { service.start() },
            stateStream: { await service.stateStream() },
            failureStream: { await service.failureStream() },
            play: { bookId in await service.play(bookId) },
            pause: { await service.pause() },
            seek: { bookId, position in await service.seek(bookId, to: position) },
            skip: { bookId, direction in await service.skip(bookId, direction) },
            skipChapter: { bookId, direction in await service.skipChapter(bookId, direction) },
            timerStream: { await service.timerStream() },
            setTimer: { timer in await service.setTimer(timer) }
        )
    }
}

/// Taps, Lock Screen buttons, phone calls and the clock all end up here, and
/// most of them take a moment. `inOrder` handles them one at a time.
private actor LivePlayerService {
    /// The most that is lost if the app is killed while playing.
    private static let secondsBetweenSaves: TimeInterval = 5
    private static let coverPixelSize = 800

    private let bookRepository: BookRepository
    private let settingsRepository: SettingsRepository
    private let audio: AudioPlayer
    private let audioSession: AudioSession
    private let nowPlaying: NowPlayingCenter
    private let time: TimeClient

    private var book: Book?
    private var cover: CGImage?
    private var state: PlayerState?
    private var settings = Settings.default
    /// Stays true through a phone call, which pauses the audio but not the intent.
    private var wantsToPlay = false
    private var savedPosition: TimeInterval = 0
    private var hasReportedUnsavedPlace = false
    private var timer: SleepTimer?
    /// When the timer last counted down. `nil` while nothing plays.
    private var lastCountdown: ContinuousClock.Instant?

    private var states = Broadcast<PlayerState?>()
    private var failures = Broadcast<PlayerFailure>()
    private var timers = Broadcast<SleepTimer?>()
    private var lastStep: Task<Void, Never>?
    private var deletionWatcher: Task<Void, Never>?

    init(
        bookRepository: BookRepository,
        settingsRepository: SettingsRepository,
        audio: AudioPlayer,
        audioSession: AudioSession,
        nowPlaying: NowPlayingCenter,
        time: TimeClient
    ) {
        self.bookRepository = bookRepository
        self.settingsRepository = settingsRepository
        self.audio = audio
        self.audioSession = audioSession
        self.nowPlaying = nowPlaying
        self.time = time
    }

    nonisolated func start() {
        Task { await followAudio() }
        Task { await followRemoteCommands() }
        Task { await followSettings() }
    }

    func stateStream() -> AsyncStream<PlayerState?> {
        let stream = states.stream(buffering: .bufferingNewest(1))
        states.send(state)
        return stream
    }

    func failureStream() -> AsyncStream<PlayerFailure> {
        failures.stream(buffering: .unbounded)
    }

    func timerStream() -> AsyncStream<SleepTimer?> {
        let stream = timers.stream(buffering: .bufferingNewest(1))
        timers.send(timer)
        return stream
    }

    func setTimer(_ timer: SleepTimer?) async {
        await inOrder { await self.changeTimer(to: timer) }
    }

    func play(_ bookId: UUID) async {
        await inOrder { await self.startPlaying(bookId) }
    }

    func pause() async {
        await inOrder { await self.stopPlaying() }
    }

    func seek(_ bookId: UUID, to position: TimeInterval) async {
        await inOrder { await self.move(bookId) { _, _ in position } }
    }

    func skip(_ bookId: UUID, _ direction: SkipDirection) async {
        await inOrder { await self.jump(bookId, direction) }
    }

    func skipChapter(_ bookId: UUID, _ direction: SkipDirection) async {
        await inOrder {
            await self.move(bookId) { book, position in
                let chapter = direction == .back ? book.chapter(before: position) : book.chapter(after: position)
                return chapter?.start ?? position
            }
        }
    }

    // MARK: - Things to follow

    private func followAudio() async {
        for await event in audio.events() {
            await inOrder { await self.handle(event) }
        }
    }

    private func followRemoteCommands() async {
        for await command in nowPlaying.commands() {
            await inOrder { await self.handle(command) }
        }
    }

    private func followSettings() async {
        do {
            for try await settings in await settingsRepository.settingsStream() {
                await inOrder { await self.apply(settings) }
            }
        } catch {
            // Keeps the last ones it had. The screens that show them say so.
        }
    }

    private func followDeletion(of book: Book) {
        deletionWatcher?.cancel()
        deletionWatcher = Task { [weak self, bookRepository] in
            do {
                for try await _ in await bookRepository.bookStream(book.id) {}
                guard !Task.isCancelled else { return }
                await self?.bookWasDeleted(book.id)
            } catch {
                // The audio is already open and can carry on. The library says
                // that the books can't be read.
            }
        }
    }

    private func bookWasDeleted(_ bookId: UUID) async {
        await inOrder { await self.close(bookId) }
    }

    // MARK: - Steps
    // Only ever run through `inOrder`, and never call it: that would wait forever.

    private func startPlaying(_ bookId: UUID) async {
        do {
            if book?.id != bookId {
                try await open(bookId)
            }
            guard let book, let state else { return }
            if book.isEnd(state.position) {
                await moveOpenBook(to: 0)
            }
            try audioSession.activate()
            wantsToPlay = true
            await audio.play(settings.playbackSpeed)
            await refresh()
            // Even if nothing moved: this is what makes it the last book played.
            await savePlace()
        } catch {
            wantsToPlay = false
            failures.send(.cannotPlay(title: book?.title))
        }
    }

    private func stopPlaying() async {
        wantsToPlay = false
        await audio.pause()
        await refresh()
    }

    private func open(_ bookId: UUID) async throws {
        await stopPlaying()
        await close(book?.id)

        guard let opening = try await bookRepository.fetch(bookId) else { return }
        book = opening
        do {
            try await audio.load(bookRepository.audioURL(bookId), opening.position)
        } catch {
            failures.send(.cannotPlay(title: opening.title))
            await close(bookId)
            return
        }
        // The Lock Screen shows no picture, which doesn't need an error of its own.
        cover = try? await bookRepository.cover(bookId, Self.coverPixelSize)
        savedPosition = opening.position
        state = PlayerState(bookId: bookId, isPlaying: false, position: opening.position)
        await stopAtTimerEnd()
        followDeletion(of: opening)
    }

    private func close(_ bookId: UUID?) async {
        guard let bookId, book?.id == bookId else { return }
        deletionWatcher?.cancel()
        wantsToPlay = false
        // The timer waits for the next book.
        lastCountdown = nil
        book = nil
        cover = nil
        state = nil
        await audio.unload()
        await nowPlaying.clear()
        states.send(nil)
    }

    private func jump(_ bookId: UUID, _ direction: SkipDirection) async {
        let seconds = TimeInterval(settings.skipInterval)
        await move(bookId) { _, position in direction == .back ? position - seconds : position + seconds }
    }

    private func move(_ bookId: UUID, to target: @Sendable (Book, TimeInterval) -> TimeInterval) async {
        if let book, book.id == bookId, let state {
            await moveOpenBook(to: target(book, state.position))
            await savePlace(wasPlayed: state.isPlaying)
            return
        }
        var title: String?
        do {
            guard let closed = try await bookRepository.fetch(bookId) else { return }
            title = closed.title
            try await bookRepository.savePosition(target(closed, closed.position), nil, bookId)
        } catch {
            failures.send(.placeNotSaved(title: title))
        }
    }

    private func moveOpenBook(to position: TimeInterval) async {
        guard let book else { return }
        let target = book.clamp(position)
        await audio.seek(target)
        state?.position = target
        await stopAtTimerEnd()
        states.send(state)
        await updateNowPlaying()
    }

    private func handle(_ event: AudioPlayer.Event) async {
        switch event {
        case .changed:
            await refresh()
        case .reachedEnd:
            await stopPlaying()
            if case .chapters = timer { await changeTimer(to: nil) }
        case .reachedStop:
            await stopPlaying()
            await finishChapterTimer()
        case .outputLost:
            await stopPlaying()
        case .failed:
            await stopPlaying()
            failures.send(.cannotPlay(title: book?.title))
        case let .interruptionEnded(shouldResume):
            guard shouldResume, wantsToPlay, let book else { return }
            await startPlaying(book.id)
        }
    }

    private func handle(_ command: NowPlayingCenter.Command) async {
        guard let book, let state else { return }
        switch command {
        case .play:
            await startPlaying(book.id)
        case .pause:
            await stopPlaying()
        case .togglePlayback:
            if state.isPlaying {
                await stopPlaying()
            } else {
                await startPlaying(book.id)
            }
        case let .skip(direction):
            await jump(book.id, direction)
        case let .seek(elapsed):
            let start = book.scrubRange(at: state.position).lowerBound
            await move(book.id) { _, _ in start + elapsed }
        }
    }

    private func apply(_ settings: Settings) async {
        self.settings = settings
        await audio.setSpeed(settings.playbackSpeed)
        await nowPlaying.setSkipInterval(settings.skipInterval)
        await updateNowPlaying()
    }

    /// Catches up with what the audio is really doing.
    private func refresh() async {
        guard let book, let old = state else { return }
        let progress = await audio.progress()
        guard progress.position.isFinite else { return }
        let new = PlayerState(
            bookId: book.id,
            isPlaying: progress.isPlaying,
            position: book.clamp(progress.position)
        )
        guard new != old else { return }
        state = new
        states.send(new)

        // The Lock Screen keeps its own time, so it only needs to hear about jumps.
        if new.isPlaying != old.isPlaying || book.chapter(at: new.position) != book.chapter(at: old.position) {
            await updateNowPlaying()
        }
        let hasStopped = old.isPlaying && !new.isPlaying
        if hasStopped || abs(new.position - savedPosition) >= Self.secondsBetweenSaves {
            await savePlace()
        }
        await advanceTimer(from: old, to: new)
    }

    // MARK: - Timer

    private func changeTimer(to new: SleepTimer?) async {
        timer = new
        lastCountdown = state?.isPlaying == true ? time.instant() : nil
        timers.send(new)
        await stopAtTimerEnd()
    }

    /// The audio stops itself at the end of a chapter. `refresh` only looks twice
    /// a second, which would let the next one start.
    private func stopAtTimerEnd() async {
        guard let book, let state, case let .chapters(count) = timer else {
            await audio.setStop(nil)
            return
        }
        await audio.setStop(book.end(ofChapters: count, from: state.position))
    }

    private func advanceTimer(from old: PlayerState, to new: PlayerState) async {
        switch timer {
        case nil:
            return
        case let .minutes(minutes, left):
            guard new.isPlaying else {
                lastCountdown = nil
                return
            }
            let now = time.instant()
            let passed = lastCountdown.map { $0.duration(to: now) / .seconds(1) } ?? 0
            lastCountdown = now
            guard left > passed else {
                await changeTimer(to: nil)
                await stopPlaying()
                return
            }
            timer = .minutes(minutes, left: left - passed)
            timers.send(timer)
        case let .chapters(count):
            // Jumping around doesn't get here with a new chapter, only listening does.
            // By now it can be paused, if that was right after the chapter started.
            guard count > 1, old.isPlaying, let book,
                  book.chapter(at: new.position) == book.chapter(after: old.position)
            else { return }
            timer = .chapters(count - 1)
            timers.send(timer)
        }
    }

    /// Leaves the book at the start of the next chapter, ready for next time.
    private func finishChapterTimer() async {
        guard let book, let state, case .chapters = timer else { return }
        await changeTimer(to: nil)
        // It stops a moment late. Anywhere else, it was moved in the meantime.
        guard let next = book.chapter(at: state.position), abs(state.position - next.start) < 1 else { return }
        await moveOpenBook(to: next.start)
        await savePlace()
    }

    /// Moving a paused book isn't playing it, so that leaves the last time alone.
    private func savePlace(wasPlayed: Bool = true) async {
        guard let book, let state else { return }
        do {
            try await bookRepository.savePosition(state.position, wasPlayed ? time.now() : nil, book.id)
            savedPosition = state.position
            hasReportedUnsavedPlace = false
        } catch {
            // It tries again within seconds. Saying it once is enough.
            guard !hasReportedUnsavedPlace else { return }
            hasReportedUnsavedPlace = true
            failures.send(.placeNotSaved(title: book.title))
        }
    }

    private func updateNowPlaying() async {
        guard let book, let state else { return }
        let range = book.scrubRange(at: state.position)
        await nowPlaying.show(NowPlaying(
            title: book.chapter(at: state.position)?.title ?? book.title,
            bookTitle: book.title,
            author: book.author,
            cover: cover,
            elapsed: max(state.position - range.lowerBound, 0),
            duration: range.upperBound - range.lowerBound,
            speed: settings.playbackSpeed,
            isPlaying: state.isPlaying
        ))
    }

    private func inOrder(_ step: @escaping @Sendable () async -> Void) async {
        let previous = lastStep
        let current = Task {
            await previous?.value
            await step()
        }
        lastStep = current
        await current.value
    }
}
