import CoreGraphics
import Foundation

struct BookRepository: Sendable {
    var fetchAll: @Sendable () async throws -> [Book]
    var fetch: @Sendable (_ id: UUID) async throws -> Book?
    /// Takes over the audio file: it is moved into the library.
    var add: @Sendable (_ book: Book, _ audio: URL, _ cover: Data?) async throws -> Void
    /// Leave out `playedAt` when the place moved without the book being played.
    var savePosition: @Sendable (_ position: TimeInterval, _ playedAt: Date?, _ id: UUID) async throws -> Void
    var setFinished: @Sendable (_ isFinished: Bool, _ id: UUID) async throws -> Void
    var delete: @Sendable (_ id: UUID) async throws -> Void
    var booksStream: @Sendable () async -> AsyncThrowingStream<[Book], Error>
    var bookStream: @Sendable (_ id: UUID) async -> AsyncThrowingStream<Book, Error>
    var audioURL: @Sendable (_ id: UUID) -> URL
    /// `nil` when the book came without a cover.
    var cover: @Sendable (_ id: UUID, _ maxPixelSize: Int) async throws -> CGImage?
}

extension BookRepository {
    static func live(
        local: LocalDataSource = DataSourceContainer.shared.local,
        files: BookFileDataSource = DataSourceContainer.shared.files,
        time: TimeClient = .live()
    ) -> Self {
        Self(
            fetchAll: { try await local.fetchAll(Book.self, sortedBy: .title, ascending: true) },
            fetch: { id in try await local.fetchOne(Book.self, id: id) },
            add: { book, audio, cover in
                // The row goes in last, so a book in the list always has its audio.
                do {
                    try await files.add(audio, cover, book.id)
                    try await local.upsert(book)
                } catch {
                    // The import failed and that is the error to report, not the cleanup.
                    try? await files.delete(book.id)
                    throw error
                }
            },
            savePosition: { position, playedAt, id in
                try await local.update(Book.self, id: id) { book in
                    book.position = book.clamp(position)
                    if let playedAt {
                        book.lastPlayedAt = playedAt
                    }
                }
            },
            setFinished: { isFinished, id in
                try await local.update(Book.self, id: id) { $0.finishedAt = isFinished ? time.now() : nil }
            },
            delete: { id in
                try await local.delete(Book.self, id: id)
                // Quiet on purpose: the book is gone from the library, which is what was
                // asked for. All that can be left behind is a file nobody will open.
                try? await files.delete(id)
            },
            booksStream: { local.observeAll(Book.self, sortedBy: .title, ascending: true) },
            bookStream: { id in local.observe(Book.self, id: id) },
            audioURL: { id in files.audioURL(id) },
            cover: { id, maxPixelSize in try await files.cover(id, maxPixelSize) }
        )
    }
}
