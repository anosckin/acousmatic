import Foundation

/// Reads chapters stored the Nero way, in a `chpl` box. Many tools that make
/// m4b files write only these, and AVFoundation doesn't see them.
///
/// An MP4 file is a tree of boxes, each a 4-byte size, a 4-byte name and its
/// contents. The chapters are at moov > udta > chpl.
struct NeroChapterReader: Sendable {
    /// Empty when the file has no such chapters, or they don't make sense.
    func read(_ url: URL) throws -> [ChapterMark] {
        let file = try FileHandle(forReadingFrom: url)
        defer {
            // Only reading, so there is nothing to lose if closing fails.
            try? file.close()
        }

        var contents = try 0 ..< file.seekToEnd()
        for name in ["moov", "udta", "chpl"] {
            guard let box = try find(name, in: contents, of: file) else { return [] }
            contents = box
        }
        // 255 chapters with the longest titles fit in 68 KB.
        guard contents.count <= 100_000 else { return [] }
        try file.seek(toOffset: contents.lowerBound)
        return try parse(file.read(upToCount: contents.count) ?? Data())
    }

    private func find(_ name: String, in range: Range<UInt64>, of file: FileHandle) throws -> Range<UInt64>? {
        var offset = range.lowerBound
        while offset + 8 <= range.upperBound {
            try file.seek(toOffset: offset)
            var header = ByteReader(try file.read(upToCount: 16) ?? Data())
            guard let shortSize = header.integer(bytes: 4), let boxName = header.text(bytes: 4) else { return nil }

            var headerSize: UInt64 = 8
            var size = shortSize
            if shortSize == 1 {
                // Too big for 4 bytes, so the real size follows the name.
                guard let longSize = header.integer(bytes: 8) else { return nil }
                size = longSize
                headerSize = 16
            } else if shortSize == 0 {
                // Runs to the end.
                size = range.upperBound - offset
            }
            guard size >= headerSize, size <= range.upperBound - offset else { return nil }

            if boxName == name {
                return offset + headerSize ..< offset + size
            }
            offset += size
        }
        return nil
    }

    private func parse(_ data: Data) -> [ChapterMark] {
        var reader = ByteReader(data)
        guard let version = reader.integer(bytes: 1), reader.integer(bytes: 3) != nil else { return [] }
        if version > 0 {
            guard reader.integer(bytes: 4) != nil else { return [] }
        }
        guard let count = reader.integer(bytes: 1) else { return [] }

        var marks: [ChapterMark] = []
        for _ in 0 ..< count {
            guard
                let start = reader.integer(bytes: 8),
                let length = reader.integer(bytes: 1),
                let title = reader.text(bytes: Int(length))
            else { return [] }
            // Counted in units of 100 nanoseconds.
            marks.append(ChapterMark(start: TimeInterval(start) / 10_000_000, title: title))
        }
        return marks
    }
}

/// Reads from the front, and returns `nil` instead of running past the end.
private struct ByteReader {
    private var bytes: ArraySlice<UInt8>

    init(_ data: Data) {
        bytes = ArraySlice(data)
    }

    mutating func integer(bytes count: Int) -> UInt64? {
        take(count)?.reduce(0) { $0 << 8 | UInt64($1) }
    }

    mutating func text(bytes count: Int) -> String? {
        take(count).map { String(decoding: $0, as: UTF8.self) }
    }

    private mutating func take(_ count: Int) -> ArraySlice<UInt8>? {
        guard bytes.count >= count else { return nil }
        defer { bytes = bytes.dropFirst(count) }
        return bytes.prefix(count)
    }
}
