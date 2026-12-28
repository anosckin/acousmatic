import AVFoundation
import Foundation

/// Reads what an m4b file says about itself.
struct AudiobookReader: Sendable {
    struct File: Sendable {
        let book: Book
        let cover: Data?
    }

    /// The name is used when the file doesn't carry a title.
    var read: @Sendable (_ url: URL, _ name: String) async throws(ImportError) -> File
}

extension AudiobookReader {
    static func live(time: TimeClient = .live()) -> Self {
        let reader = LiveAudiobookReader(time: time)
        return Self(
            read: { url, name async throws(ImportError) in try await reader.read(url, named: name) }
        )
    }
}

private struct LiveAudiobookReader {
    let time: TimeClient

    func read(_ url: URL, named name: String) async throws(ImportError) -> AudiobookReader.File {
        let asset = AVURLAsset(url: url)
        do {
            if try await asset.load(.hasProtectedContent) { throw ImportError.copyProtected }
            let (isPlayable, duration, metadata) = try await asset.load(.isPlayable, .duration, .commonMetadata)
            guard isPlayable, duration.seconds.isFinite, duration.seconds > 0 else { throw ImportError.unreadable }

            let book = try await Book(
                id: UUID(),
                title: text([.commonIdentifierTitle, .commonIdentifierAlbumName], in: metadata) ?? name,
                author: text([.commonIdentifierArtist, .commonIdentifierAuthor], in: metadata),
                duration: duration.seconds,
                chapters: chapters(of: asset, at: url, duration: duration.seconds),
                addedAt: time.now()
            )
            return try await AudiobookReader.File(book: book, cover: cover(in: metadata))
        } catch let error as ImportError {
            throw error
        } catch {
            throw .unreadable
        }
    }

    /// The first of these the file has filled in.
    private func text(_ identifiers: [AVMetadataIdentifier], in metadata: [AVMetadataItem]) async throws -> String? {
        for identifier in identifiers {
            let item = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: identifier).first
            let text = try await item?.load(.stringValue)?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let text, !text.isEmpty { return text }
        }
        return nil
    }

    private func cover(in metadata: [AVMetadataItem]) async throws -> Data? {
        try await AVMetadataItem
            .metadataItems(from: metadata, filteredByIdentifier: .commonIdentifierArtwork)
            .first?
            .load(.dataValue)
    }

    // MARK: - Chapters

    private func chapters(of asset: AVURLAsset, at url: URL, duration: TimeInterval) async throws -> [Chapter] {
        var marks = try await quickTimeMarks(of: asset)
        if marks.isEmpty {
            marks = try NeroChapterReader().read(url)
        }
        marks = marks.filter { $0.start < duration }.sorted { $0.start < $1.start }

        // Each chapter runs until the next one, so there are no gaps to land in.
        let ends = marks.dropFirst().map(\.start) + [duration]
        return zip(marks, ends)
            .filter { mark, end in end > mark.start }
            .enumerated()
            .map { index, chapter in
                let (mark, end) = chapter
                let title = mark.title.trimmingCharacters(in: .whitespacesAndNewlines)
                return Chapter(
                    number: index + 1,
                    title: title.isEmpty ? "Chapter \(index + 1)" : title,
                    start: mark.start,
                    end: end
                )
            }
    }

    private func quickTimeMarks(of asset: AVURLAsset) async throws -> [ChapterMark] {
        guard let locale = try await asset.load(.availableChapterLocales).first else { return [] }
        let groups = try await asset.loadChapterMetadataGroups(withTitleLocale: locale)
        var marks: [ChapterMark] = []
        for group in groups {
            let title = try await AVMetadataItem
                .metadataItems(from: group.items, filteredByIdentifier: .commonIdentifierTitle)
                .first?
                .load(.stringValue)
            marks.append(ChapterMark(start: group.timeRange.start.seconds, title: title ?? ""))
        }
        return marks
    }
}

/// Where a chapter starts. Files don't reliably say where one ends.
struct ChapterMark: Sendable {
    let start: TimeInterval
    let title: String
}
