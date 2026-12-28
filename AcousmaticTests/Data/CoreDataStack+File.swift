@testable import Acousmatic
import CoreData
import Foundation

extension CoreDataStack {
    /// Keeps its data in that file, opened with the same settings as the app's own.
    static func keeping(
        _ file: URL,
        changing change: (NSPersistentStoreDescription) -> Void = { _ in }
    ) throws -> CoreDataStack {
        let stack = CoreDataStack(inMemory: true)
        let coordinator = stack.container.persistentStoreCoordinator
        try coordinator.persistentStores.forEach(coordinator.remove)
        let description = NSPersistentStoreDescription(url: file)
        change(description)
        var failure: Error?
        coordinator.addPersistentStore(with: description) { _, error in failure = error }
        if let failure { throw failure }
        return stack
    }

    /// Can be read, but nothing can be saved, like on a full device.
    static func readOnly(_ file: URL) throws -> CoreDataStack {
        try keeping(file) { $0.isReadOnly = true }
    }

    /// Its file was overwritten after it was opened, so nothing can be read either.
    static func damaged(in folder: TemporaryFolder) throws -> CoreDataStack {
        let file = folder.url.appending(path: "damaged.sqlite")
        let stack = try keeping(file) { description in
            // Everything in one file, or it would find its data in the others.
            description.setValue("DELETE" as NSString, forPragmaNamed: "journal_mode")
        }
        try Data(repeating: 7, count: 40000).write(to: file)
        return stack
    }
}
