@testable import Acousmatic
import Foundation
import Testing

/// Phone calls, other apps and headphones.
@MainActor @Suite(.timeLimit(.minutes(1)))
struct InterruptionTests {
    private let book = Book.sample(position: 20)

    /// AVPlayer pauses itself when a call comes in, and only says that something changed.
    private func startCall(on player: TestPlayer) async {
        player.audio.isPlaying = false
        await player.audio.send(.changed)
    }

    @Test func aCallPausesTheBookAndItPlaysOnAfterwards() async throws {
        let player = try await TestPlayer(book)
        await player.service.play(book.id)
        await player.listen(for: 2)
        await startCall(on: player)
        #expect(await player.state == PlayerState(bookId: book.id, isPlaying: false, position: 22))

        await player.audio.send(.interruptionEnded(shouldResume: true))
        #expect(await player.state == PlayerState(bookId: book.id, isPlaying: true, position: 22))
        #expect(player.audio.isPlaying)
    }

    /// The system asks not to, for example when another app plays now.
    @Test func staysPausedWhenItShouldNotResume() async throws {
        let player = try await TestPlayer(book)
        await player.service.play(book.id)
        await startCall(on: player)
        await player.audio.send(.interruptionEnded(shouldResume: false))
        #expect(await player.state?.isPlaying == false)
        #expect(!player.audio.isPlaying)
    }

    @Test func aBookPausedBeforeTheCallStaysPaused() async throws {
        let player = try await TestPlayer(book)
        await player.service.play(book.id)
        await player.service.pause()
        await player.audio.send(.interruptionEnded(shouldResume: true))
        #expect(await player.state?.isPlaying == false)
        #expect(!player.audio.isPlaying)
    }

    @Test func aBookPausedDuringTheCallStaysPaused() async throws {
        let player = try await TestPlayer(book)
        await player.service.play(book.id)
        await startCall(on: player)
        await player.lockScreen.press(.pause)
        await player.audio.send(.interruptionEnded(shouldResume: true))
        #expect(!player.audio.isPlaying)
    }

    @Test func aBookThatEndedStaysAtItsEndAfterACall() async throws {
        let book = Book.sample(position: 298)
        let player = try await TestPlayer(book)
        await player.service.play(book.id)
        await player.listen(for: 5)
        await player.audio.send(.interruptionEnded(shouldResume: true))
        #expect(await player.state == PlayerState(bookId: book.id, isPlaying: false, position: 300))
    }

    @Test func aBookPausedByTheTimerStaysPausedAfterACall() async throws {
        let player = try await TestPlayer(book)
        await player.service.play(book.id)
        await player.service.setTimer(.chapters(1))
        await player.listen(for: 100)
        await player.audio.send(.interruptionEnded(shouldResume: true))
        #expect(await player.state == PlayerState(bookId: book.id, isPlaying: false, position: 100))
    }

    @Test func nothingStartsAfterACallWithNoBookOpen() async throws {
        let player = try await TestPlayer(book)
        await player.audio.send(.interruptionEnded(shouldResume: true))
        #expect(await player.state == nil)
        #expect(player.audio.timesOpened == 0)
    }

    @Test func aBookDeletedDuringTheCallDoesNotComeBack() async throws {
        let player = try await TestPlayer(book)
        await player.service.play(book.id)
        await startCall(on: player)
        try await player.library.delete(book.id)
        await wait(for: "the book to close") { await player.state == nil }
        await player.audio.send(.interruptionEnded(shouldResume: true))
        #expect(await player.state == nil)
        #expect(!player.audio.isPlaying)
    }

    @Test func saysSoWhenItCannotPlayOnAfterACall() async throws {
        let player = try await TestPlayer(book)
        await player.service.play(book.id)
        await startCall(on: player)
        player.sessionError.value = Failure()
        await player.audio.send(.interruptionEnded(shouldResume: true))
        #expect(await player.takeFailures() == [.cannotPlay(title: "Dracula")])
        #expect(await player.state == PlayerState(bookId: book.id, isPlaying: false, position: 20))
    }

    // MARK: - Headphones

    @Test func unpluggingTheHeadphonesPausesAndSavesThePlace() async throws {
        let player = try await TestPlayer(book)
        await player.service.play(book.id)
        await player.listen(for: 2)
        await player.audio.send(.outputLost)
        #expect(await player.state == PlayerState(bookId: book.id, isPlaying: false, position: 22))
        #expect(!player.audio.isPlaying)
        #expect(try await player.stored(book)?.position == 22)
    }

    /// Otherwise it would play out loud once the call is over.
    @Test func headphonesUnpluggedDuringACallKeepItPaused() async throws {
        let player = try await TestPlayer(book)
        await player.service.play(book.id)
        await startCall(on: player)
        await player.audio.send(.outputLost)
        await player.audio.send(.interruptionEnded(shouldResume: true))
        #expect(!player.audio.isPlaying)
    }
}
