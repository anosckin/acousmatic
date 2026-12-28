@testable import Acousmatic
import CoreGraphics
import Foundation
import Testing

/// The Lock Screen, Control Center, headphone buttons and media keys.
@MainActor @Suite(.timeLimit(.minutes(1)))
struct LockScreenTests {
    private let book = Book.sample(position: 120)
    private let withoutChapters = Book.sample(chapterStarts: [], position: 120)

    // MARK: - Buttons

    @Test func playsAndPauses() async throws {
        let player = try await TestPlayer(book)
        await player.service.play(book.id)
        await player.lockScreen.press(.pause)
        #expect(await player.state == PlayerState(bookId: book.id, isPlaying: false, position: 120))
        await player.lockScreen.press(.play)
        #expect(await player.state == PlayerState(bookId: book.id, isPlaying: true, position: 120))
    }

    @Test func oneButtonDoesBoth() async throws {
        let player = try await TestPlayer(book)
        await player.service.play(book.id)
        await player.lockScreen.press(.togglePlayback)
        #expect(await player.state?.isPlaying == false)
        await player.lockScreen.press(.togglePlayback)
        #expect(await player.state?.isPlaying == true)
    }

    @Test func skipsByTheChosenLength() async throws {
        let player = try await TestPlayer(book)
        await player.change(Settings(playbackSpeed: 1, skipInterval: 15, bookOrder: .recent))
        await player.service.play(book.id)
        await player.lockScreen.press(.skip(.forward))
        #expect(await player.state?.position == 135)
        await player.lockScreen.press(.skip(.back))
        #expect(await player.state?.position == 120)
    }

    /// The Lock Screen shows only the chapter, which starts at 100.
    @Test func itsSliderMovesInsideTheChapter() async throws {
        let player = try await TestPlayer(book)
        await player.service.play(book.id)
        await player.lockScreen.press(.seek(70))
        #expect(await player.state?.position == 170)
        #expect(try await player.stored(book)?.position == 170)
    }

    @Test func itsSliderCoversTheWholeBookWithoutChapters() async throws {
        let player = try await TestPlayer(withoutChapters)
        await player.service.play(withoutChapters.id)
        await player.lockScreen.press(.seek(70))
        #expect(await player.state?.position == 70)
    }

    @Test(arguments: [
        NowPlayingCenter.Command.play, .pause, .togglePlayback, .skip(.forward), .seek(10),
    ])
    func buttonsDoNothingWithNoBookOpen(command: NowPlayingCenter.Command) async throws {
        let player = try await TestPlayer(book)
        await player.lockScreen.press(command)
        #expect(await player.state == nil)
        #expect(player.lockScreen.showing == nil)
        #expect(player.audio.timesOpened == 0)
        #expect(try await player.stored(book)?.position == 120)
    }

    // MARK: - What it shows

    @Test func showsTheChapter() async throws {
        let player = try await TestPlayer(book)
        await player.service.play(book.id)
        let showing = try #require(player.lockScreen.showing)
        #expect(showing.title == "Part 2")
        #expect(showing.bookTitle == "Dracula")
        #expect(showing.author == "Bram Stoker")
        #expect(showing.elapsed == 20)
        #expect(showing.duration == 100)
        #expect(showing.isPlaying)
        #expect(showing.speed == 1)
        #expect(showing.cover == nil)
    }

    @Test func showsTheBookWhenItHasNoChapters() async throws {
        let book = Book.sample(author: nil, chapterStarts: [], position: 120)
        let player = try await TestPlayer(book)
        await player.service.play(book.id)
        let showing = try #require(player.lockScreen.showing)
        #expect(showing.title == "Dracula")
        #expect(showing.author == nil)
        #expect(showing.elapsed == 120)
        #expect(showing.duration == 300)
    }

    @Test func startsAtZeroBeforeTheFirstChapter() async throws {
        let book = Book.sample(chapterStarts: [10, 100])
        let player = try await TestPlayer(book)
        await player.service.play(book.id)
        #expect(player.lockScreen.showing?.title == "Part 1")
        #expect(player.lockScreen.showing?.elapsed == 0)
    }

    @Test func showsTheCover() async throws {
        let cover = try #require(CGContext(
            data: nil, width: 2, height: 3, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )?.makeImage())
        let player = try await TestPlayer(book) { $0.cover = { _, _ in cover } }
        await player.service.play(book.id)
        #expect(player.lockScreen.showing?.cover === cover)
    }

    @Test func showsThatItIsPaused() async throws {
        let player = try await TestPlayer(book)
        await player.service.play(book.id)
        await player.listen(for: 5)
        await player.service.pause()
        #expect(player.lockScreen.showing?.isPlaying == false)
        #expect(player.lockScreen.showing?.elapsed == 25)
    }

    @Test func movesOnToTheNextChapter() async throws {
        let player = try await TestPlayer(book)
        await player.service.play(book.id)
        await player.listen(for: 80)
        let showing = try #require(player.lockScreen.showing)
        #expect(showing.title == "Part 3")
        #expect(showing.elapsed == 0)
        #expect(showing.isPlaying)
    }

    /// It counts by itself, so telling it all the time would only cost battery.
    @Test func isNotUpdatedAsTimePasses() async throws {
        let player = try await TestPlayer(book)
        await player.service.play(book.id)
        let updates = player.lockScreen.timesUpdated
        await player.listen(for: 60)
        #expect(player.lockScreen.timesUpdated == updates)
    }

    @Test func followsAJump() async throws {
        let player = try await TestPlayer(book)
        await player.service.play(book.id)
        await player.service.seek(book.id, 210)
        #expect(player.lockScreen.showing?.title == "Part 3")
        #expect(player.lockScreen.showing?.elapsed == 10)
    }

    @Test func followsTheSettings() async throws {
        let player = try await TestPlayer(book)
        await player.service.play(book.id)
        await player.change(Settings(playbackSpeed: 1.5, skipInterval: 45, bookOrder: .recent))
        #expect(player.lockScreen.showing?.speed == 1.5)
        #expect(player.lockScreen.showing?.elapsed == 20)
        #expect(player.lockScreen.skipInterval == 45)
    }

    @Test func staysEmptyUntilABookIsPlayed() async throws {
        let player = try await TestPlayer(book)
        await player.change(Settings(playbackSpeed: 1.5, skipInterval: 45, bookOrder: .recent))
        #expect(player.lockScreen.showing == nil)
        #expect(player.lockScreen.skipInterval == 45)
    }

    @Test func isClearedWhenTheNextBookCannotBeOpened() async throws {
        let other = Book.sample()
        let player = try await TestPlayer(book, other)
        await player.service.play(book.id)
        player.audio.loadError = Failure()
        await player.service.play(other.id)
        #expect(player.lockScreen.showing == nil)
    }
}
