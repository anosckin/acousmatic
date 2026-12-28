@testable import Acousmatic
import Foundation
import Testing

struct NeroChapterReaderTests {
    private let folder: TemporaryFolder
    private let start = box("ftyp", Data("M4B ".utf8))
    private let marks: [Mark] = [(0, "Intro"), (61.5, "Déjà vu")]

    init() throws {
        folder = try TemporaryFolder()
    }

    private func read(_ data: Data) throws -> [String] {
        let file = try folder.write(data, to: "\(UUID().uuidString).m4b")
        return try NeroChapterReader().read(file).map { "\($0.title) \($0.start)" }
    }

    private func file(with chapters: Data) -> Data {
        start + box("moov", box("udta", chapters))
    }

    // MARK: - Reading

    @Test(arguments: [0, 1] as [UInt8])
    func readsBothVersions(version: UInt8) throws {
        #expect(try read(file(with: neroBox(marks, version: version))) == ["Intro 0.0", "Déjà vu 61.5"])
    }

    @Test func readsAPlaceFarIntoALongBook() throws {
        #expect(try read(file(with: neroBox([(180_000.25, "Fifty Hours In")]))) == ["Fifty Hours In 180000.25"])
    }

    @Test func readsChaptersWithoutATitle() throws {
        #expect(try read(file(with: neroBox([(0, ""), (5, "")]))) == [" 0.0", " 5.0"])
    }

    @Test func readsAsManyAsFit() throws {
        let marks = (0 ..< 255).map { (TimeInterval($0), String(repeating: "x", count: 255)) }
        #expect(try read(file(with: neroBox(marks))).count == 255)
    }

    @Test func findsThemBetweenOtherBoxes() throws {
        let userData = box("udta", box("meta", Data(count: 30)), neroBox(marks), box("free"))
        let data = start + box("mdat", Data(count: 1000)) + box("moov", box("mvhd", Data(count: 100)), userData) + box("free")
        #expect(try read(data).count == 2)
    }

    /// Hours of audio can be more than fits in the usual size.
    @Test func skipsABoxWithALongSize() throws {
        let audio = bigEndian(UInt32(1)) + Data("mdat".utf8) + bigEndian(UInt64(16 + 500)) + Data(count: 500)
        #expect(try read(start + audio + file(with: neroBox(marks))).count == 2)
    }

    @Test func readsABoxThatRunsToTheEndOfTheFile() throws {
        let userData = box("udta", neroBox(marks))
        #expect(try read(start + bigEndian(UInt32(0)) + Data("moov".utf8) + userData).count == 2)
    }

    // MARK: - No chapters

    @Test func aFileWithoutThemHasNone() throws {
        #expect(try read(start + box("mdat", Data(count: 100))).isEmpty)
        #expect(try read(start + box("moov", box("mvhd", Data(count: 100)))).isEmpty)
        #expect(try read(file(with: box("meta", Data(count: 30)))).isEmpty)
        #expect(try read(file(with: neroBox([]))).isEmpty)
        #expect(try read(Data()).isEmpty)
    }

    /// Only the ones in the right place count.
    @Test func ignoresThemAnywhereElse() throws {
        #expect(try read(start + neroBox(marks)).isEmpty)
        #expect(try read(start + box("moov", neroBox(marks))).isEmpty)
    }

    // MARK: - Damaged

    @Test func fewerChaptersThanPromisedAreNotTrusted() throws {
        #expect(try read(file(with: neroBox(marks, count: 3))).isEmpty)
    }

    @Test func aTitleThatRunsPastTheEndIsNotTrusted() throws {
        let tooLong = box("chpl", Data([1, 0, 0, 0, 0, 0, 0, 0, 1]), bigEndian(UInt64(0)), Data([200]), Data("Intro".utf8))
        #expect(try read(file(with: tooLong)).isEmpty)
    }

    @Test(arguments: 0 ..< 9)
    func anUnfinishedBoxHasNone(length: Int) throws {
        #expect(try read(file(with: box("chpl", Data([1, 0, 0, 0, 0, 0, 0, 0, 1].prefix(length))))).isEmpty)
    }

    /// Nothing may crash or go on forever, wherever the file stops.
    @Test func aFileCutOffAnywhereHasNone() throws {
        let whole = file(with: neroBox(marks))
        for length in 0 ..< whole.count {
            #expect(try read(whole.prefix(length)).isEmpty, "cut off after \(length) bytes")
        }
    }

    @Test(arguments: [2, 7, 1_000_000] as [UInt32])
    func aBoxWithAnImpossibleSizeEndsTheSearch(size: UInt32) throws {
        let broken = bigEndian(size) + Data("free".utf8)
        #expect(try read(start + broken + file(with: neroBox(marks))).isEmpty)
    }

    @Test(arguments: [0, 15, UInt64.max])
    func aLongSizeCanBeImpossibleToo(size: UInt64) throws {
        let broken = bigEndian(UInt32(1)) + Data("free".utf8) + bigEndian(size)
        #expect(try read(start + broken + file(with: neroBox(marks))).isEmpty)
    }

    @Test func aBoxFarTooBigForChaptersIsNotRead() throws {
        #expect(try read(file(with: neroBox(marks) + box("chpl"))).count == 2)
        let huge = box("chpl", neroBox(marks).dropFirst(8), Data(count: 100_000))
        #expect(try read(file(with: huge)).isEmpty)
    }

    @Test func aFileThatIsGoneIsAnError() throws {
        #expect(throws: (any Error).self) { try NeroChapterReader().read(folder.url.appending(path: "gone.m4b")) }
    }
}
