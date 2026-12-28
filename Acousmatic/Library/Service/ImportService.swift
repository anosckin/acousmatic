import Foundation

enum ImportError: Error {
    case alreadyInLibrary(title: String)
    case unreadable
    case copyProtected
    case notEnoughSpace
    case notSaved
}

/// Turns an m4b file into a book in the library.
struct ImportService: Sendable {
    /// Copies the file into the library. The original isn't touched.
    var importBook: @Sendable (_ source: URL) async throws(ImportError) -> Void
}

extension ImportService {
    static func live(repository: BookRepository = .live(), reader: AudiobookReader = .live()) -> Self {
        let service = LiveImportService(repository: repository, reader: reader)
        return Self(
            importBook: { source async throws(ImportError) in try await service.importBook(from: source) }
        )
    }
}

/// The work happens on a temporary copy, so nothing is left behind when it
/// fails halfway.
private actor LiveImportService {
    private let repository: BookRepository
    private let reader: AudiobookReader
    private let copyQueue = OperationQueue()

    init(repository: BookRepository, reader: AudiobookReader) {
        self.repository = repository
        self.reader = reader
    }

    func importBook(from source: URL) async throws(ImportError) {
        let copy = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).m4b")
        defer {
            // Already moved away when the import worked, and the system empties
            // this folder anyway.
            try? FileManager.default.removeItem(at: copy)
        }

        try await copyFile(from: source, to: copy)
        let file = try await reader.read(copy, source.bookName)
        do {
            // Two copies look the same but play separately, so the library says
            // one is playing while the other one's screen says it isn't.
            if try await repository.fetchAll().contains(where: file.book.isSameRecording) {
                throw ImportError.alreadyInLibrary(title: file.book.title)
            }
            try await repository.add(file.book, copy, file.cover)
        } catch let error as ImportError {
            throw error
        } catch {
            throw error.isOutOfSpace ? .notEnoughSpace : .notSaved
        }
    }

    /// Goes through the file coordinator, which downloads the file first when
    /// it is still in iCloud.
    private func copyFile(from source: URL, to copy: URL) async throws(ImportError) {
        let hasAccess = source.startAccessingSecurityScopedResource()
        defer {
            if hasAccess { source.stopAccessingSecurityScopedResource() }
        }

        let intent = NSFileAccessIntent.readingIntent(with: source, options: .withoutChanges)
        let result: Result<Void, Error> = await withCheckedContinuation { continuation in
            NSFileCoordinator().coordinate(with: [intent], queue: copyQueue) { error in
                continuation.resume(returning: Result {
                    if let error { throw error }
                    try FileManager.default.copyItem(at: intent.url, to: copy)
                })
            }
        }
        if case let .failure(error) = result {
            throw error.isOutOfSpace ? .notEnoughSpace : .unreadable
        }
    }
}

private extension URL {
    /// The file's name without .m4b, or .m4b.mp4 as some downloads end up.
    var bookName: String {
        let name = deletingPathExtension()
        return (name.pathExtension.lowercased() == "m4b" ? name.deletingPathExtension() : name).lastPathComponent
    }
}

private extension Error {
    var isOutOfSpace: Bool {
        (self as? CocoaError)?.code == .fileWriteOutOfSpace
    }
}
