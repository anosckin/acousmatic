import Foundation

// An MP4 file is a tree of boxes, each with its size, a name of four letters and
// its contents. These make them by hand, so a test can also get them wrong.

typealias Mark = (start: TimeInterval, title: String)

func box(_ name: String, _ contents: Data...) -> Data {
    let contents = contents.reduce(Data(), +)
    return bigEndian(UInt32(contents.count + 8)) + Data(name.utf8) + contents
}

/// Chapters the Nero way. Real files have version 1, and older ones 0.
func neroBox(_ marks: [Mark], version: UInt8 = 1, count: UInt8? = nil) -> Data {
    let entries = marks.map { mark in
        let title = Data(mark.title.utf8)
        return bigEndian(UInt64(mark.start * 10_000_000)) + [UInt8(title.count)] + title
    }
    let reserved = version > 0 ? Data(count: 4) : Data()
    return box("chpl", Data([version, 0, 0, 0]) + reserved + [count ?? UInt8(marks.count)], entries.reduce(Data(), +))
}

func bigEndian(_ number: some FixedWidthInteger) -> Data {
    withUnsafeBytes(of: number.bigEndian) { Data($0) }
}

extension Data {
    /// Adds a box to the file's `udta` box, where Nero chapters belong. The audio
    /// has to come first, or it would no longer be where the file says it is.
    func addingToUserData(_ addition: Data) throws -> Data {
        guard let moov = child("moov", in: startIndex ..< endIndex), moov.upperBound == endIndex else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let contents = moov.dropFirst(8)
        guard let udta = child("udta", in: contents) else {
            return self[..<moov.lowerBound] + box("moov", self[contents] + box("udta", addition))
        }
        let others = self[contents.lowerBound ..< udta.lowerBound] + self[udta.upperBound ..< contents.upperBound]
        return self[..<moov.lowerBound] + box("moov", others + box("udta", self[udta.dropFirst(8)] + addition))
    }

    private func child(_ name: String, in range: Range<Int>) -> Range<Int>? {
        var start = range.lowerBound
        while start + 8 <= range.upperBound {
            var size = self[start ..< start + 4].reduce(0) { $0 << 8 | Int($1) }
            // Too long for four bytes, so the real size comes after the name.
            if size == 1 { size = self[start + 8 ..< start + 16].reduce(0) { $0 << 8 | Int($1) } }
            if self[start + 4 ..< start + 8] == Data(name.utf8) { return start ..< start + size }
            guard size >= 8 else { return nil }
            start += size
        }
        return nil
    }
}
