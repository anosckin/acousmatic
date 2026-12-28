import CoreData
import Foundation

final class CoreDataStack: @unchecked Sendable {
    static let shared = CoreDataStack()

    /// Loaded once, because two copies would both claim `CDBook` and the others,
    /// and Core Data couldn't tell which one a new row belongs to. Sharing it is
    /// safe: it can't be changed anymore once a database is open.
    private nonisolated(unsafe) static let model = loadModel()

    let container: NSPersistentContainer

    /// One in memory starts empty, shares nothing with any other and never
    /// touches the real database.
    init(inMemory: Bool = false) {
        container = NSPersistentContainer(name: "Acousmatic", managedObjectModel: Self.model)
        if inMemory {
            // SQLite keeps what goes here in memory. Core Data's own in-memory
            // store would work differently from the real one.
            container.persistentStoreDescriptions = [
                NSPersistentStoreDescription(url: URL(fileURLWithPath: "/dev/null")),
            ]
        }
        container.loadPersistentStores { _, error in
            if let error {
                fatalError("CoreData failed to load persistent stores: \(error)")
            }
        }
    }

    func newBackgroundContext() -> NSManagedObjectContext {
        let ctx = container.newBackgroundContext()
        ctx.mergePolicy = NSMergePolicy(merge: .mergeByPropertyObjectTrumpMergePolicyType)
        return ctx
    }

    private static func loadModel() -> NSManagedObjectModel {
        guard let url = Bundle.main.url(forResource: "Acousmatic", withExtension: "momd"),
              let model = NSManagedObjectModel(contentsOf: url)
        else {
            fatalError("The Acousmatic data model is missing from the app")
        }
        return model
    }
}
