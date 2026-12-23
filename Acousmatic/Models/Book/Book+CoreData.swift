import CoreData
import Foundation

extension Book: PersistableModel {
    static let entityName = "CDBook"

    static func sortDescriptor(for field: Field, ascending: Bool) -> NSSortDescriptor {
        switch field {
        case .title:
            // The way Files sorts names, so "Book 2" comes before "Book 10".
            NSSortDescriptor(
                key: #keyPath(CDBook.title),
                ascending: ascending,
                selector: #selector(NSString.localizedStandardCompare(_:))
            )
        }
    }

    static func map(_ cd: CDBook) -> Book {
        Book(
            id: cd.id,
            title: cd.title,
            author: cd.author,
            duration: cd.duration,
            chapters: cd.chapters.map(chapter).sorted { $0.number < $1.number },
            addedAt: cd.addedAt,
            position: cd.position,
            lastPlayedAt: cd.lastPlayedAt,
            finishedAt: cd.finishedAt
        )
    }

    static func apply(_ book: Book, to cd: CDBook) {
        cd.id = book.id
        cd.title = book.title
        cd.author = book.author
        cd.duration = book.duration
        cd.position = book.position
        cd.addedAt = book.addedAt
        cd.lastPlayedAt = book.lastPlayedAt
        cd.finishedAt = book.finishedAt
        applyChapters(book.chapters, to: cd)
    }

    private static func chapter(_ cd: CDChapter) -> Chapter {
        Chapter(number: Int(cd.number), title: cd.title, start: cd.start, end: cd.end)
    }

    private static func applyChapters(_ chapters: [Chapter], to cd: CDBook) {
        // The position is saved every few seconds, and that never changes the chapters.
        guard let context = cd.managedObjectContext, Set(chapters) != Set(cd.chapters.map(chapter)) else { return }
        cd.chapters.forEach(context.delete)
        cd.chapters = Set(chapters.map { chapter in
            let row = CDChapter(context: context)
            row.number = Int32(chapter.number)
            row.title = chapter.title
            row.start = chapter.start
            row.end = chapter.end
            return row
        })
    }
}
