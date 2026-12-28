@testable import Acousmatic
import CoreData
import Foundation
import Testing

@Suite(.timeLimit(.minutes(1)))
struct LocalDataSourceTests {
    private let stack = CoreDataStack(inMemory: true)
    private let local: LocalDataSource
    private let dracula = Book.sample(
        title: "Dracula",
        addedAt: date("2026-01-01T10:00:00Z"),
        position: 120.5,
        lastPlayedAt: date("2026-01-02T10:00:00Z"),
        finishedAt: date("2026-01-03T10:00:00Z")
    )
    private let emma = Book.sample(title: "Emma", author: nil, chapterStarts: [])

    init() {
        local = LocalDataSource(stack: stack)
    }

    private func books(ascending: Bool = true) async throws -> [Book] {
        try await local.fetchAll(Book.self, sortedBy: .title, ascending: ascending)
    }

    private func count(of entity: String) async throws -> Int {
        let context = stack.newBackgroundContext()
        return try await context.perform { try context.count(for: NSFetchRequest<NSManagedObject>(entityName: entity)) }
    }

    // MARK: - Reading and writing

    @Test func startsEmpty() async throws {
        #expect(try await books().isEmpty)
        #expect(try await local.fetchOne(Book.self, id: dracula.id) == nil)
    }

    @Test func givesBackEverythingItWasGiven() async throws {
        try await local.upsert(dracula)
        try await local.upsert(emma)
        #expect(try await local.fetchOne(Book.self, id: dracula.id) == dracula)
        #expect(try await local.fetchOne(Book.self, id: emma.id) == emma)
    }

    @Test func keepsManyChaptersInOrder() async throws {
        let book = Book.sample(duration: 5000, chapterStarts: (0 ..< 120).map { TimeInterval($0 * 40) })
        try await local.upsert(book)
        #expect(try await local.fetchOne(Book.self, id: book.id)?.chapters == book.chapters)
    }

    @Test func storingABookAgainReplacesIt() async throws {
        try await local.upsert(dracula)
        let changed = Book.sample(id: dracula.id, title: "Dracula, Read Again", author: nil, chapterStarts: [0, 50])
        try await local.upsert(changed)
        #expect(try await books() == [changed])
        // None of the old chapters are left behind.
        #expect(try await count(of: "CDChapter") == 2)
    }

    /// The way Files does it.
    @Test func sortsByTitleWithNumbersInOrder() async throws {
        for title in ["Book 10", "emma", "Dracula", "Book 2"] {
            try await local.upsert(Book.sample(title: title))
        }
        #expect(try await books().map(\.title) == ["Book 2", "Book 10", "Dracula", "emma"])
        #expect(try await books(ascending: false).map(\.title) == ["emma", "Dracula", "Book 10", "Book 2"])
    }

    @Test func changesOnlyThatBook() async throws {
        try await local.upsert(dracula)
        try await local.upsert(emma)
        try await local.update(Book.self, id: dracula.id) { $0.position = 7 }
        var moved = dracula
        moved.position = 7
        #expect(try await books() == [moved, emma])
    }

    @Test func changingABookThatIsGoneDoesNotBringItBack() async throws {
        try await local.update(Book.self, id: dracula.id) { $0.position = 7 }
        #expect(try await books().isEmpty)
    }

    @Test func changesAtTheSameTimeAllCount() async throws {
        try await local.upsert(emma)
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0 ..< 50 {
                group.addTask { try await local.update(Book.self, id: emma.id) { $0.position += 1 } }
            }
            try await group.waitForAll()
        }
        #expect(try await books().first?.position == 50)
    }

    @Test func deletingABookTakesItsChaptersAlong() async throws {
        try await local.upsert(dracula)
        try await local.upsert(emma)
        try await local.delete(Book.self, id: dracula.id)
        #expect(try await books() == [emma])
        #expect(try await count(of: "CDChapter") == 0)
        try await local.delete(Book.self, id: dracula.id)
    }

    @Test func temporaryDatabasesShareNothing() async throws {
        try await local.upsert(dracula)
        let other = LocalDataSource(stack: CoreDataStack(inMemory: true))
        #expect(try await other.fetchAll(Book.self, sortedBy: .title, ascending: true).isEmpty)
    }

    // MARK: - Streams

    @Test func followsAllBooks() async throws {
        try await local.upsert(emma)
        var stream = local.observeAll(Book.self, sortedBy: .title, ascending: true).makeAsyncIterator()
        #expect(try await stream.next() == [emma])
        try await local.upsert(dracula)
        #expect(try await stream.next() == [dracula, emma])
        try await local.delete(Book.self, id: emma.id)
        #expect(try await stream.next() == [dracula])
        try await local.update(Book.self, id: dracula.id) { $0.position = 7 }
        #expect(try await stream.next()?.map(\.position) == [7])
    }

    @Test func followsOneBookUntilItIsDeleted() async throws {
        try await local.upsert(dracula)
        try await local.upsert(emma)
        var stream = local.observe(Book.self, id: dracula.id).makeAsyncIterator()
        #expect(try await stream.next() == dracula)
        try await local.delete(Book.self, id: emma.id)
        try await local.update(Book.self, id: dracula.id) { $0.position = 7 }
        #expect(try await stream.next()?.position == 7)
        try await local.delete(Book.self, id: dracula.id)
        #expect(try await stream.next() == nil)
    }

    @Test func followingABookThatIsGoneEndsRightAway() async throws {
        var stream = local.observe(Book.self, id: dracula.id).makeAsyncIterator()
        #expect(try await stream.next() == nil)
    }

    // MARK: - One of a kind

    @Test func settingsHaveDefaultsUntilTheyAreChanged() async throws {
        #expect(try await local.getSingleton(Settings.self) == .default)
        #expect(try await count(of: "CDSettings") == 0)
    }

    @Test func settingsAreStoredOnce() async throws {
        try await local.updateSingleton(Settings.self) { $0.playbackSpeed = 2 }
        try await local.updateSingleton(Settings.self) { $0.skipInterval = 10 }
        #expect(try await local.getSingleton(Settings.self) == Settings(playbackSpeed: 2, skipInterval: 10, bookOrder: .recent))
        #expect(try await count(of: "CDSettings") == 1)
    }

    @Test func followsTheSettings() async throws {
        var stream = local.observeSingleton(Settings.self).makeAsyncIterator()
        #expect(try await stream.next() == .default)
        try await local.updateSingleton(Settings.self) { $0.bookOrder = .title }
        #expect(try await stream.next()?.bookOrder == .title)
    }

    /// A newer version of the app could have stored one.
    @Test func anUnknownBookOrderIsTheUsualOne() async throws {
        let context = stack.newBackgroundContext()
        try await context.perform {
            let row = CDSettings(context: context)
            row.id = Settings.singletonId
            row.playbackSpeed = 1.5
            row.bookOrder = "by color"
            try context.save()
        }
        let settings = try await local.getSingleton(Settings.self)
        #expect(settings.bookOrder == .recent)
        #expect(settings.playbackSpeed == 1.5)
    }

    // MARK: - Failures

    /// Later saves would store what's left of it.
    @Test func aChangeThatCannotBeSavedIsUndone() async throws {
        let folder = try TemporaryFolder()
        let file = folder.url.appending(path: "library.sqlite")
        try await LocalDataSource(stack: .keeping(file)).upsert(dracula)

        let full = try LocalDataSource(stack: .readOnly(file))
        await #expect(throws: (any Error).self) { try await full.upsert(emma) }
        await #expect(throws: (any Error).self) { try await full.update(Book.self, id: dracula.id) { $0.position = 7 } }
        await #expect(throws: (any Error).self) { try await full.delete(Book.self, id: dracula.id) }
        #expect(try await full.fetchAll(Book.self, sortedBy: .title, ascending: true) == [dracula])
    }

    /// An empty library would look like every book was lost.
    @Test func aDatabaseThatCannotBeReadIsAnErrorAndNotEmpty() async throws {
        let folder = try TemporaryFolder()
        let damaged = try LocalDataSource(stack: .damaged(in: folder))
        await #expect(throws: (any Error).self) {
            try await damaged.fetchAll(Book.self, sortedBy: .title, ascending: true)
        }
        await #expect(throws: (any Error).self) { try await damaged.fetchOne(Book.self, id: dracula.id) }
        await #expect(throws: (any Error).self) { try await damaged.getSingleton(Settings.self) }
        // Only the first value: after an empty list, nothing more would come.
        var all = damaged.observeAll(Book.self, sortedBy: .title, ascending: true).makeAsyncIterator()
        await #expect(throws: (any Error).self) { try await all.next() }
        var one = damaged.observe(Book.self, id: dracula.id).makeAsyncIterator()
        await #expect(throws: (any Error).self) { try await one.next() }
        var settings = damaged.observeSingleton(Settings.self).makeAsyncIterator()
        await #expect(throws: (any Error).self) { try await settings.next() }
    }
}
