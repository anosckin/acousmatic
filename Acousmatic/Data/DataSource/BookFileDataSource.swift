import CoreGraphics
import Foundation
import ImageIO

/// The audio and cover of each book, in a folder named after its id. They are
/// files because a book can be hundreds of megabytes. The database holds the rest.
struct BookFileDataSource: Sendable {
    var audioURL: @Sendable (_ id: UUID) -> URL
    /// `nil` when the book came without a cover.
    var cover: @Sendable (_ id: UUID, _ maxPixelSize: Int) async throws -> CGImage?
    /// Takes over the audio file: it is moved, not copied.
    var add: @Sendable (_ audio: URL, _ cover: Data?, _ id: UUID) async throws -> Void
    var delete: @Sendable (_ id: UUID) async throws -> Void
}

extension BookFileDataSource {
    static func live(
        root: URL = .applicationSupportDirectory.appending(path: "Books", directoryHint: .isDirectory)
    ) -> Self {
        let files = LiveBookFileDataSource(root: root)
        return Self(
            audioURL: { id in files.audioURL(for: id) },
            cover: { id, maxPixelSize in try await files.cover(for: id, maxPixelSize: maxPixelSize) },
            add: { audio, cover, id in try await files.add(audio: audio, cover: cover, for: id) },
            delete: { id in try await files.delete(id: id) }
        )
    }
}

private actor LiveBookFileDataSource {
    private let root: URL

    init(root: URL) {
        self.root = root
    }

    nonisolated func audioURL(for id: UUID) -> URL {
        folder(for: id).appending(path: "audio.m4b")
    }

    /// Scaled down while it is read, so a list of large covers stays light.
    func cover(for id: UUID, maxPixelSize: Int) throws -> CGImage? {
        let url = coverURL(for: id)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard
            let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { throw CocoaError(.fileReadCorruptFile) }
        return image
    }

    func add(audio: URL, cover: Data?, for id: UUID) throws {
        let folder = folder(for: id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try cover?.write(to: coverURL(for: id))
        try FileManager.default.moveItem(at: audio, to: audioURL(for: id))
    }

    func delete(id: UUID) throws {
        try FileManager.default.removeItem(at: folder(for: id))
    }

    private nonisolated func folder(for id: UUID) -> URL {
        root.appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    private nonisolated func coverURL(for id: UUID) -> URL {
        folder(for: id).appending(path: "cover")
    }
}
