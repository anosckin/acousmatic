import CoreGraphics
import Foundation

protocol BookRepositoryProtocol: Sendable {
    func fetchAll() async throws -> [Book]
    func fetch(id: UUID) async throws -> Book?
    /// Takes over the audio file: it is moved into the library.
    func add(_ book: Book, audio: URL, cover: Data?) async throws
    /// Leave out `playedAt` when the place moved without the book being played.
    func savePosition(_ position: TimeInterval, playedAt: Date?, for id: UUID) async throws
    func setFinished(_ isFinished: Bool, for id: UUID) async throws
    func delete(id: UUID) async throws
    func booksStream() async -> AsyncThrowingStream<[Book], Error>
    func bookStream(id: UUID) async -> AsyncThrowingStream<Book, Error>
    func audioURL(for id: UUID) -> URL
    /// `nil` when the book came without a cover.
    func cover(for id: UUID, maxPixelSize: Int) async throws -> CGImage?
}

struct BookRepository: BookRepositoryProtocol {
    private let local: LocalDataSourceProtocol
    private let files: BookFileDataSourceProtocol

    init(
        local: LocalDataSourceProtocol = DataSourceContainer.shared.local,
        files: BookFileDataSourceProtocol = DataSourceContainer.shared.files
    ) {
        self.local = local
        self.files = files
    }

    func fetchAll() async throws -> [Book] {
        try await local.fetchAll(Book.self, sortedBy: .title, ascending: true)
    }

    func fetch(id: UUID) async throws -> Book? {
        try await local.fetchOne(Book.self, id: id)
    }

    /// The row goes in last, so a book in the list always has its audio.
    func add(_ book: Book, audio: URL, cover: Data?) async throws {
        do {
            try await files.add(audio: audio, cover: cover, for: book.id)
            try await local.upsert(book)
        } catch {
            // The import failed and that is the error to report, not the cleanup.
            try? await files.delete(id: book.id)
            throw error
        }
    }

    func savePosition(_ position: TimeInterval, playedAt: Date?, for id: UUID) async throws {
        try await local.update(Book.self, id: id) { book in
            book.position = book.clamp(position)
            if let playedAt {
                book.lastPlayedAt = playedAt
            }
        }
    }

    func setFinished(_ isFinished: Bool, for id: UUID) async throws {
        try await local.update(Book.self, id: id) { $0.finishedAt = isFinished ? .now : nil }
    }

    func delete(id: UUID) async throws {
        try await local.delete(Book.self, id: id)
        // Quiet on purpose: the book is gone from the library, which is what was
        // asked for. All that can be left behind is a file nobody will open.
        try? await files.delete(id: id)
    }

    func booksStream() async -> AsyncThrowingStream<[Book], Error> {
        await local.observeAll(Book.self, sortedBy: .title, ascending: true)
    }

    func bookStream(id: UUID) async -> AsyncThrowingStream<Book, Error> {
        await local.observe(Book.self, id: id)
    }

    func audioURL(for id: UUID) -> URL {
        files.audioURL(for: id)
    }

    func cover(for id: UUID, maxPixelSize: Int) async throws -> CGImage? {
        try await files.cover(for: id, maxPixelSize: maxPixelSize)
    }
}
