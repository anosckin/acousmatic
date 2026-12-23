import CoreData
import Foundation

@objc(CDSettings)
final class CDSettings: NSManagedObject {
    @NSManaged var id: UUID
    @NSManaged var playbackSpeed: Double
    @NSManaged var skipInterval: Int32
    @NSManaged var bookOrder: String
}
