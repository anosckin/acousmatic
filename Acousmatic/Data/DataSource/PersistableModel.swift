import CoreData
import Foundation

/// Core Data mapping for a model. Conform in a `Model+CoreData.swift` file so
/// the model itself stays free of storage.
protocol PersistableModel: Sendable {
    associatedtype CDEntity: NSManagedObject
    /// The fields the model can be sorted by, so a typo is a compile error
    /// instead of a crash when the fetch runs.
    associatedtype Field: Sendable
    static var entityName: String { get }
    static func sortDescriptor(for field: Field, ascending: Bool) -> NSSortDescriptor
    static func map(_ cd: CDEntity) -> Self
    static func apply(_ value: Self, to cd: CDEntity)
    var id: UUID { get }
}
