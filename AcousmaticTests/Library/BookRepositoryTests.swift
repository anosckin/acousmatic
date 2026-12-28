@testable import Acousmatic
import CoreGraphics
import Foundation
import Testing

@Suite(.timeLimit(.minutes(1)))
struct BookRepositoryTests {
    private let library: TestLibrary
    private let downloads: TemporaryFolder
    private let dracula = Book.sample(title: "Dracula")
    private let emma = Book.sample(title: "Emma")

    init() throws {
        library = try TestLibrary()
        downloads = try TemporaryFolder()
    }

    private func download() throws -> URL {
        try downloads.write(Data("some audio".utf8), to: "download.m4b")
    }

    // MARK: - Adding

    @Test func addsABookWithItsFiles() async throws {
        try await library.books.add(dracula, download(), picture(width: 40, height: 40))
        #expect(try await library.books.fetchAll() == [dracula])
        #expect(try await library.books.fetch(dracula.id) == dracula)
        #expect(library.books.audioURL(dracula.id).exists)
        #expect(try await library.books.cover(dracula.id, 20)?.width == 20)
        #expect(try downloads.contents.isEmpty)
    }

    /// Someone who taps it at once must be able to play it.
    @Test func aBookIsOnlyInTheListOnceItsAudioIs() async throws {
        let library = library
        let inListTooEarly = Locked(false)
        let books = library.books(replacingFiles: { files in
            let add = files.add
            files.add = { audio, cover, id in
                try await add(audio, cover, id)
                inListTooEarly.value = try await !library.books.fetchAll().isEmpty
            }
        })
        try await books.add(dracula, download(), nil)
        #expect(!inListTooEarly.value)
        #expect(try await library.books.fetchAll() == [dracula])
    }

    @Test func leavesNothingBehindWhenTheAudioCannotBeMoved() async throws {
        await #expect(throws: (any Error).self) {
            try await library.books.add(dracula, downloads.url.appending(path: "gone.m4b"), Data("a cover".utf8))
        }
        #expect(try await library.books.fetchAll().isEmpty)
        #expect(try library.folder.contents.isEmpty)
    }

    @Test func leavesNothingBehindWhenTheBookCannotBeSaved() async throws {
        let database = downloads.url.appending(path: "library.sqlite")
        _ = try CoreDataStack.keeping(database)
        let full = try BookRepository.live(
            local: LocalDataSource(stack: .readOnly(database)), files: library.files, time: library.time.client
        )
        await #expect(throws: (any Error).self) { try await full.add(dracula, download(), Data("a cover".utf8)) }
        #expect(try library.folder.contents.isEmpty)
        #expect(try await full.fetchAll().isEmpty)
    }

    @Test func reportsWhyAddingFailedAndNotTheCleanup() async throws {
        let books = library.books(replacingFiles: { files in
            files.add = { _, _, _ in throw CocoaError(.fileWriteOutOfSpace) }
            files.delete = { _ in throw Failure() }
        })
        await #expect(throws: CocoaError(.fileWriteOutOfSpace)) { try await books.add(dracula, download(), nil) }
    }

    // MARK: - The place

    @Test func savesThePlaceAndWhenItWasPlayed() async throws {
        try await library.local.upsert(dracula)
        try await library.books.savePosition(120.5, date("2026-01-02T10:00:00Z"), dracula.id)
        let stored = try await library.books.fetch(dracula.id)
        #expect(stored?.position == 120.5)
        #expect(stored?.lastPlayedAt == date("2026-01-02T10:00:00Z"))
    }

    @Test func movingThePlaceKeepsWhenItWasPlayed() async throws {
        try await library.local.upsert(dracula)
        try await library.books.savePosition(120, date("2026-01-02T10:00:00Z"), dracula.id)
        try await library.books.savePosition(10, nil, dracula.id)
        let stored = try await library.books.fetch(dracula.id)
        #expect(stored?.position == 10)
        #expect(stored?.lastPlayedAt == date("2026-01-02T10:00:00Z"))
    }

    @Test(arguments: [(-5, 0), (1000, 300)] as [(TimeInterval, TimeInterval)])
    func thePlaceStaysInsideTheBook(position: TimeInterval, stored: TimeInterval) async throws {
        try await library.local.upsert(dracula)
        try await library.books.savePosition(position, nil, dracula.id)
        #expect(try await library.books.fetch(dracula.id)?.position == stored)
    }

    /// The player can still be saving when the book is deleted.
    @Test func savingThePlaceDoesNotBringADeletedBookBack() async throws {
        try await library.books.add(dracula, download(), nil)
        try await library.books.delete(dracula.id)
        try await library.books.savePosition(120, library.time.now, dracula.id)
        #expect(try await library.books.fetchAll().isEmpty)
    }

    @Test func saysSoWhenThePlaceCannotBeSaved() async throws {
        let database = downloads.url.appending(path: "library.sqlite")
        try await LocalDataSource(stack: .keeping(database)).upsert(dracula)
        let full = try BookRepository.live(
            local: LocalDataSource(stack: .readOnly(database)), files: library.files, time: library.time.client
        )
        await #expect(throws: (any Error).self) { try await full.savePosition(120, nil, dracula.id) }
        #expect(try await full.fetch(dracula.id)?.position == 0)
    }

    // MARK: - Finished

    @Test func marksABookAsFinishedAndBack() async throws {
        try await library.local.upsert(Book.sample(id: dracula.id, position: 120))
        try await library.books.setFinished(true, dracula.id)
        #expect(try await library.books.fetch(dracula.id)?.finishedAt == library.time.now)
        try await library.books.setFinished(false, dracula.id)
        #expect(try await library.books.fetch(dracula.id)?.finishedAt == nil)
        #expect(try await library.books.fetch(dracula.id)?.position == 120)
    }

    // MARK: - Deleting

    @Test func deletesABookWithItsFiles() async throws {
        try await library.books.add(dracula, download(), Data("a cover".utf8))
        try await library.books.add(emma, download(), nil)
        try await library.books.delete(dracula.id)
        #expect(try await library.books.fetchAll() == [emma])
        #expect(try library.folder.contents == TestLibrary.paths(of: emma.id, "audio.m4b"))
    }

    @Test func aBookIsGoneEvenWhenItsFilesCannotBeDeleted() async throws {
        let books = library.books(replacingFiles: { $0.delete = { _ in throw Failure() } })
        try await books.add(dracula, download(), nil)
        try await books.delete(dracula.id)
        #expect(try await books.fetchAll().isEmpty)
    }

    /// Still in the list, so it still has to play.
    @Test func keepsTheAudioWhenTheBookCannotBeDeleted() async throws {
        let database = downloads.url.appending(path: "library.sqlite")
        let working = try BookRepository.live(
            local: LocalDataSource(stack: .keeping(database)), files: library.files, time: library.time.client
        )
        try await working.add(dracula, download(), nil)
        let full = try BookRepository.live(
            local: LocalDataSource(stack: .readOnly(database)), files: library.files, time: library.time.client
        )
        await #expect(throws: (any Error).self) { try await full.delete(dracula.id) }
        #expect(try await full.fetchAll() == [dracula])
        #expect(full.audioURL(dracula.id).exists)
    }

    // MARK: - Streams

    @Test func followsTheLibraryByTitle() async throws {
        try await library.local.upsert(emma)
        var stream = await library.books.booksStream().makeAsyncIterator()
        #expect(try await stream.next() == [emma])
        try await library.books.add(dracula, download(), nil)
        #expect(try await stream.next() == [dracula, emma])
    }

    @Test func followsOneBook() async throws {
        try await library.local.upsert(dracula)
        var stream = await library.books.bookStream(dracula.id).makeAsyncIterator()
        #expect(try await stream.next() == dracula)
        try await library.books.savePosition(5, nil, dracula.id)
        #expect(try await stream.next()?.position == 5)
        try await library.books.delete(dracula.id)
        #expect(try await stream.next() == nil)
    }
}
