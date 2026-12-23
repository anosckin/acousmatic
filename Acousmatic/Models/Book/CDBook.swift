import CoreData
import Foundation

@objc(CDBook)
final class CDBook: NSManagedObject {
    @NSManaged var id: UUID
    @NSManaged var title: String
    @NSManaged var author: String?
    @NSManaged var duration: Double
    @NSManaged var position: Double
    @NSManaged var addedAt: Date
    @NSManaged var lastPlayedAt: Date?
    @NSManaged var finishedAt: Date?
    @NSManaged var chapters: Set<CDChapter>
}
