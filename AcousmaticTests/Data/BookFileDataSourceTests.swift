@testable import Acousmatic
import CoreGraphics
import Foundation
import Testing

@Suite(.timeLimit(.minutes(1)))
struct BookFileDataSourceTests {
    private let folder: TemporaryFolder
    private let downloads: TemporaryFolder
    private let files: BookFileDataSource
    private let id = UUID()
    private let audio = Data("some audio".utf8)

    init() throws {
        folder = try TemporaryFolder()
        downloads = try TemporaryFolder()
        // The app's own folder doesn't exist before the first book either.
        files = .live(root: folder.url.appending(path: "Books", directoryHint: .isDirectory))
    }

    private func add(cover: Data? = nil, for id: UUID) async throws {
        try await files.add(downloads.write(audio, to: "download.m4b"), cover, id)
    }

    @Test func movesTheAudioIntoAFolderOfItsOwn() async throws {
        try await add(cover: Data("a cover".utf8), for: id)
        #expect(try Data(contentsOf: files.audioURL(id)) == audio)
        #expect(files.audioURL(id).path.hasPrefix(folder.url.path))
        #expect(try downloads.contents.isEmpty)
        #expect(try folder.contents == ["Books", "Books/\(id)", "Books/\(id)/audio.m4b", "Books/\(id)/cover"])
    }

    @Test func aBookWithoutACoverHasNone() async throws {
        try await add(for: id)
        #expect(try await files.cover(id, 100) == nil)
        #expect(try await files.cover(UUID(), 100) == nil)
    }

    @Test(arguments: [(800, 400, 100, 100, 50), (400, 800, 100, 50, 100), (60, 40, 100, 60, 40)])
    func coversAreScaledDownToFit(width: Int, height: Int, limit: Int, newWidth: Int, newHeight: Int) async throws {
        try await add(cover: picture(width: width, height: height), for: id)
        let cover = try #require(try await files.cover(id, limit))
        #expect(cover.width == newWidth)
        #expect(cover.height == newHeight)
    }

    @Test func aDamagedCoverIsAnErrorAndNotMissing() async throws {
        try await add(cover: Data("not a picture".utf8), for: id)
        await #expect(throws: (any Error).self) { try await files.cover(id, 100) }
    }

    @Test func deletesOnlyThatBook() async throws {
        let other = UUID()
        try await add(cover: Data("a cover".utf8), for: id)
        try await add(for: other)
        try await files.delete(id)
        #expect(try folder.contents == ["Books", "Books/\(other)", "Books/\(other)/audio.m4b"])
    }

    @Test func saysSoWhenThereIsNothingToAddOrDelete() async throws {
        await #expect(throws: (any Error).self) {
            try await files.add(downloads.url.appending(path: "gone.m4b"), nil, id)
        }
        await #expect(throws: (any Error).self) { try await files.delete(UUID()) }
    }
}
