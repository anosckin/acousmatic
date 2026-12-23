import CoreData
import Foundation

@objc(CDBook)
final class CDBook: NSManagedObject {
    @NSManaged var id: UUID
    @NSManaged var title: String
    @NSManaged var author: String?
    @NSManaged var duration: Double
    @NSManaged var position: Double
    @NSManaged var lastPlayedAt: Date?
    @NSManaged var chapters: Set<CDChapter>
}
