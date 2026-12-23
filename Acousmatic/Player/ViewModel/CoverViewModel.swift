import CoreGraphics
import Foundation
import Observation

/// One per cover, not per screen: each loads its own picture at its own size.
@MainActor @Observable
final class CoverViewModel {
    /// `nil` until it has loaded, and for good when the book has no cover.
    private(set) var image: CGImage?

    private let bookId: UUID
    private let maxPixelSize: Int
    private let repository: BookRepositoryProtocol

    init(bookId: UUID, maxPixelSize: Int, repository: BookRepositoryProtocol = BookRepository()) {
        self.bookId = bookId
        self.maxPixelSize = maxPixelSize
        self.repository = repository
    }

    func setup() async {
        guard image == nil else { return }
        // Quiet on purpose: the book still plays, and the placeholder already
        // shows that there is no picture.
        image = try? await repository.cover(for: bookId, maxPixelSize: maxPixelSize)
    }
}
