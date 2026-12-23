import CoreData
import Foundation

@objc(CDChapter)
final class CDChapter: NSManagedObject {
    @NSManaged var number: Int32
    @NSManaged var title: String
    @NSManaged var start: Double
    @NSManaged var end: Double
    @NSManaged var book: CDBook?
}
