@testable import Acousmatic
import Foundation
import Testing

@Suite(.timeLimit(.minutes(1)))
struct ImportServiceTests {
    private let library: TestLibrary
    private let downloads: TemporaryFolder
    private let dracula = Book.sample(title: "Dracula")
    private let cover = Data("a cover".utf8)
    /// Where the reader was sent, which is the copy the import works on.
    private let readFiles = Locked<[URL]>([])
    private let readNames = Locked<[String]>([])

    init() throws {
        library = try TestLibrary()
        downloads = try TemporaryFolder()
    }

    private func reader(
        finds book: Book? = nil,
        fails error: ImportError? = nil
    ) -> AudiobookReader {
        let book = book ?? dracula
        return AudiobookReader { [cover, readFiles, readNames] url, name async throws(ImportError) in
            readFiles.change { $0.append(url) }
            readNames.change { $0.append(name) }
            if let error { throw error }
            return AudiobookReader.File(book: book, cover: cover)
        }
    }

    private func download(named name: String = "Dracula.m4b") throws -> URL {
        try downloads.write(Data("some audio".utf8), to: name)
    }

    /// Nothing in the library, its folder or the temporary one, and the original still there.
    private func expectNothingHappened(to file: URL, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        #expect(try await library.books.fetchAll().isEmpty, sourceLocation: sourceLocation)
        #expect(try library.folder.contents.isEmpty, sourceLocation: sourceLocation)
        #expect(readFiles.value.allSatisfy { !$0.exists }, sourceLocation: sourceLocation)
        #expect(try Data(contentsOf: file) == Data("some audio".utf8), sourceLocation: sourceLocation)
    }

    // MARK: - A new book

    @Test func addsTheBookWithItsAudioAndCover() async throws {
        let file = try download()
        try await ImportService.live(repository: library.books, reader: reader()).importBook(file)
        #expect(try await library.books.fetchAll() == [dracula])
        #expect(try Data(contentsOf: library.books.audioURL(dracula.id)) == Data("some audio".utf8))
        #expect(try library.folder.contents == TestLibrary.paths(of: dracula.id, "audio.m4b", "cover"))
    }

    @Test func leavesTheOriginalWhereItWas() async throws {
        let file = try download()
        try await ImportService.live(repository: library.books, reader: reader()).importBook(file)
        #expect(try Data(contentsOf: file) == Data("some audio".utf8))
        #expect(try downloads.contents == ["Dracula.m4b"])
    }

    @Test func worksOnACopyAndCleansItUp() async throws {
        let file = try download()
        try await ImportService.live(repository: library.books, reader: reader()).importBook(file)
        let copy = try #require(readFiles.value.first)
        #expect(copy != file)
        #expect(copy.pathExtension == "m4b")
        #expect(!copy.exists)
    }

    /// It becomes the title when the file has none.
    @Test(arguments: [
        ("Dracula.m4b", "Dracula"),
        ("Dracula.M4B", "Dracula"),
        ("Dracula.mp4", "Dracula"),
        ("Dracula.m4b.mp4", "Dracula"),
        ("Dracula Vol. 1.m4b", "Dracula Vol. 1"),
    ])
    func namesTheBookAfterTheFile(fileName: String, name: String) async throws {
        let file = try download(named: fileName)
        try await ImportService.live(repository: library.books, reader: reader()).importBook(file)
        #expect(readNames.value == [name])
    }

    // MARK: - A book that's already there

    @Test func doesNotAddTheSameRecordingTwice() async throws {
        try await ImportService.live(repository: library.books, reader: reader()).importBook(download())
        try await library.books.savePosition(120, nil, dracula.id)

        // Another copy, so it has another name and gets another id.
        let copy = try download(named: "Dracula copy.m4b")
        let again = ImportService.live(repository: library.books, reader: reader(finds: .sample(title: "Dracula")))
        await #expect(throws: ImportError.alreadyInLibrary(title: "Dracula")) { try await again.importBook(copy) }

        let books = try await library.books.fetchAll()
        #expect(books.map(\.id) == [dracula.id])
        #expect(books.first?.position == 120)
        #expect(try library.folder.contents == TestLibrary.paths(of: dracula.id, "audio.m4b", "cover"))
        #expect(readFiles.value.allSatisfy { !$0.exists })
        #expect(copy.exists)
    }

    @Test func addsAnotherBookNextToTheFirst() async throws {
        let emma = Book.sample(title: "Emma")
        try await ImportService.live(repository: library.books, reader: reader()).importBook(download())
        try await ImportService.live(repository: library.books, reader: reader(finds: emma)).importBook(download())
        #expect(try await library.books.fetchAll() == [dracula, emma])
    }

    @Test func addsADeletedBookAgain() async throws {
        let importer = ImportService.live(repository: library.books, reader: reader())
        try await importer.importBook(download())
        try await library.books.delete(dracula.id)
        try await importer.importBook(download())
        #expect(try await library.books.fetchAll() == [dracula])
        #expect(library.books.audioURL(dracula.id).exists)
    }

    // MARK: - Failures

    @Test func aFileThatIsGoneIsUnreadable() async throws {
        let importer = ImportService.live(repository: library.books, reader: reader())
        await #expect(throws: ImportError.unreadable) {
            try await importer.importBook(downloads.url.appending(path: "Gone.m4b"))
        }
        #expect(readFiles.value.isEmpty)
        #expect(try await library.books.fetchAll().isEmpty)
    }

    @Test(arguments: [ImportError.unreadable, .copyProtected])
    func passesOnWhatTheReaderFinds(error: ImportError) async throws {
        let file = try download()
        let importer = ImportService.live(repository: library.books, reader: reader(fails: error))
        await #expect(throws: error) { try await importer.importBook(file) }
        #expect(readFiles.value.count == 1)
        try await expectNothingHappened(to: file)
    }

    @Test func doesNotAddABookWhenTheLibraryCannotBeRead() async throws {
        let file = try download()
        var books = library.books
        books.fetchAll = { throw Failure() }
        let importer = ImportService.live(repository: books, reader: reader())
        await #expect(throws: ImportError.notSaved) { try await importer.importBook(file) }
        try await expectNothingHappened(to: file)
    }

    @Test(arguments: [
        (Failure() as Error, ImportError.notSaved),
        (CocoaError(.fileWriteNoPermission), .notSaved),
        (CocoaError(.fileWriteOutOfSpace), .notEnoughSpace),
    ])
    func leavesNothingBehindWhenTheFilesCannotBeStored(cause: Error, error: ImportError) async throws {
        let file = try download()
        let books = library.books(replacingFiles: { $0.add = { _, _, _ in throw cause } })
        let importer = ImportService.live(repository: books, reader: reader())
        await #expect(throws: error) { try await importer.importBook(file) }
        try await expectNothingHappened(to: file)
    }

    @Test func canTryAgainAfterAFailure() async throws {
        let file = try download()
        let failing = library.books(replacingFiles: { $0.add = { _, _, _ in throw Failure() } })
        await #expect(throws: ImportError.notSaved) {
            try await ImportService.live(repository: failing, reader: reader()).importBook(file)
        }
        try await ImportService.live(repository: library.books, reader: reader()).importBook(file)
        #expect(try await library.books.fetchAll() == [dracula])
    }
}

extension ImportError: @retroactive Equatable {
    public static func == (first: ImportError, second: ImportError) -> Bool {
        switch (first, second) {
        case let (.alreadyInLibrary(first), .alreadyInLibrary(second)): first == second
        case (.unreadable, .unreadable), (.copyProtected, .copyProtected): true
        case (.notEnoughSpace, .notEnoughSpace), (.notSaved, .notSaved): true
        default: false
        }
    }
}
