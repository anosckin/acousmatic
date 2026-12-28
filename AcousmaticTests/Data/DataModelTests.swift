@testable import Acousmatic
import CoreData
import Foundation
import Testing

/// The app can't open anyone's library when these go wrong.
@Suite(.timeLimit(.minutes(1)))
struct DataModelTests {
    /// What each version looks like. A new one gets a line of its own, and the
    /// others never change: people's libraries were made with them.
    private static let checksums = [
        "Acousmatic": "bBXmGyJOYuiRl7zUN0BCxlTVJRTjrA+Gdi/3pY2IiLg=",
        "Acousmatic 2": "nOFyDdki/vVrPWpDiH6BS2+KQMEm/wzNYCJjBeca9bk=",
    ]

    private let folder: URL

    init() throws {
        folder = try #require(Bundle.main.url(forResource: "Acousmatic", withExtension: "momd"))
    }

    /// Oldest first. The first one has no number.
    private var versions: [String] {
        get throws {
            try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == "mom" }
                .map { $0.deletingPathExtension().lastPathComponent }
                .sorted { number(of: $0) < number(of: $1) }
        }
    }

    private func number(of version: String) -> Int {
        version.split(separator: " ").last.flatMap { Int($0) } ?? 1
    }

    private func model(_ version: String) throws -> NSManagedObjectModel {
        try #require(NSManagedObjectModel(contentsOf: folder.appending(path: "\(version).mom")))
    }

    /// Xcode has switched this back to an older one by itself before.
    @Test func theAppUsesTheNewestVersion() throws {
        let newest = try #require(try versions.last)
        let info = try #require(NSDictionary(contentsOf: folder.appending(path: "VersionInfo.plist")))
        #expect(info["NSManagedObjectModel_CurrentVersionName"] as? String == newest)
        let used = CoreDataStack(inMemory: true).container.managedObjectModel
        #expect(try used.versionChecksum == model(newest).versionChecksum)
    }

    @Test func noVersionHasChangedSinceItWasMade() throws {
        #expect(try versions.sorted() == Self.checksums.keys.sorted())
        for (version, checksum) in Self.checksums {
            #expect(try model(version).versionChecksum == checksum, "\(version)")
        }
    }

    @Test func aLibraryFromTheFirstVersionOpensWithItsBooksAndPlaces() async throws {
        let temporary = try TemporaryFolder()
        let file = temporary.url.appending(path: "library.sqlite")
        let (dracula, emma) = (UUID(), UUID())
        try makeFirstLibrary(at: file, dracula: dracula, emma: emma)

        let local = try LocalDataSource(stack: .keeping(file))
        let books = BookRepository.live(local: local, files: .unused, time: FakeTime().client)
        let stored = try await books.fetchAll()
        #expect(stored.map(\.id) == [dracula, emma])
        #expect(stored.map(\.title) == ["Dracula", "Emma"])
        #expect(stored.map(\.author) == ["Bram Stoker", nil])
        #expect(stored.map(\.duration) == [300, 600])
        #expect(stored.map(\.position) == [120.5, 0])
        #expect(stored.map(\.lastPlayedAt) == [date("2026-01-02T10:00:00Z"), nil])
        #expect(stored.first?.chapters == [
            Chapter(number: 1, title: "Part 1", start: 0, end: 100),
            Chapter(number: 2, title: "Part 2", start: 100, end: 300),
        ])
        #expect(stored.last?.chapters == [])
        // New since then. A book nobody knows the date of was added long ago.
        #expect(stored.allSatisfy { !$0.isFinished && $0.addedAt < date("2010-01-01T00:00:00Z") })
        #expect(try await SettingsRepository.live(local: local).get() == Settings(
            playbackSpeed: 1.5, skipInterval: 15, bookOrder: .recent
        ))

        try await books.savePosition(200, nil, dracula)
        #expect(try await books.fetch(dracula)?.position == 200)
    }

    /// The way the first version of the app stored it.
    private func makeFirstLibrary(at file: URL, dracula: UUID, emma: UUID) throws {
        let model = try model("Acousmatic")
        // The classes belong to the app's own copy of the model.
        model.entities.forEach { $0.managedObjectClassName = "NSManagedObject" }
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        let store = try coordinator.addPersistentStore(type: .sqlite, at: file)
        let context = NSManagedObjectContext(.privateQueue)
        context.persistentStoreCoordinator = coordinator

        try context.performAndWait {
            func insert(_ entity: String, _ values: [String: Any]) -> NSManagedObject {
                let row = NSEntityDescription.insertNewObject(forEntityName: entity, into: context)
                row.setValuesForKeys(values)
                return row
            }
            let book = insert("CDBook", [
                "id": dracula, "title": "Dracula", "author": "Bram Stoker", "duration": 300.0, "position": 120.5,
                "lastPlayedAt": date("2026-01-02T10:00:00Z"),
            ])
            _ = insert("CDChapter", ["number": 1, "title": "Part 1", "start": 0.0, "end": 100.0, "book": book])
            _ = insert("CDChapter", ["number": 2, "title": "Part 2", "start": 100.0, "end": 300.0, "book": book])
            _ = insert("CDBook", ["id": emma, "title": "Emma", "duration": 600.0])
            _ = insert("CDSettings", ["id": Settings.singletonId, "playbackSpeed": 1.5, "skipInterval": 15])
            try context.save()
        }
        try coordinator.remove(store)
    }
}
