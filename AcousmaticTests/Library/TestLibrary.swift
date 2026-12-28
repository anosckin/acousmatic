@testable import Acousmatic
import Foundation

/// The app's library, in a temporary database and folder.
final class TestLibrary: Sendable {
    let folder: TemporaryFolder
    let time = FakeTime()
    let local = LocalDataSource(stack: CoreDataStack(inMemory: true))
    let files: BookFileDataSource
    let books: BookRepository

    init() throws {
        folder = try TemporaryFolder()
        files = .live(root: folder.url)
        books = .live(local: local, files: files, time: time.client)
    }

    /// The same library, with files that fail or stand in for something else.
    func books(replacingFiles change: (inout BookFileDataSource) -> Void) -> BookRepository {
        var files = files
        change(&files)
        return .live(local: local, files: files, time: time.client)
    }

    /// The names of what a book has in the folder.
    static func paths(of id: UUID, _ names: String...) -> [String] {
        [id.uuidString] + names.map { "\(id.uuidString)/\($0)" }
    }
}
