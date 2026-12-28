@testable import Acousmatic
import CoreGraphics
import Foundation
import ImageIO
import Testing

@MainActor @Suite(.timeLimit(.minutes(1)))
struct CoverViewModelTests {
    private let id = UUID()

    @Test func loadsTheCoverOfItsBookAtItsSize() async throws {
        let library = try TestLibrary()
        let audio = try TemporaryFolder()
        try await library.books.add(
            .sample(id: id), audio.write(Data(), to: "audio.m4b"), picture(width: 400, height: 200)
        )
        let viewModel = CoverViewModel(bookId: id, maxPixelSize: 100, repository: library.books)
        #expect(viewModel.image == nil)
        await viewModel.setup()
        #expect(viewModel.image?.width == 100)
        #expect(viewModel.image?.height == 50)
    }

    @Test func aBookWithoutACoverShowsNone() async throws {
        let viewModel = try CoverViewModel(bookId: id, maxPixelSize: 100, repository: TestLibrary().books)
        await viewModel.setup()
        #expect(viewModel.image == nil)
    }

    @Test func aLoadedCoverIsNotReadAgain() async throws {
        let timesRead = Locked(0)
        let data = try picture(width: 2, height: 2)
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let cover = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        var books = BookRepository.unused
        books.cover = { _, _ in timesRead.change { $0 += 1 }; return cover }
        let viewModel = CoverViewModel(bookId: id, maxPixelSize: 100, repository: books)
        await viewModel.setup()
        await viewModel.setup()
        #expect(timesRead.value == 1)
    }

    /// The placeholder already shows that there's no picture.
    @Test func aCoverThatCannotBeReadIsLeftOut() async {
        var books = BookRepository.unused
        books.cover = { _, _ in throw Failure() }
        let viewModel = CoverViewModel(bookId: id, maxPixelSize: 100, repository: books)
        await viewModel.setup()
        #expect(viewModel.image == nil)
    }
}
