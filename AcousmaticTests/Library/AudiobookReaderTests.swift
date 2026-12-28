@testable import Acousmatic
import Foundation
import Testing

/// Copy-protected files aren't in here, because nobody can make one.
@Suite(.timeLimit(.minutes(1)))
struct AudiobookReaderTests {
    private let folder: TemporaryFolder
    private let time = FakeTime()

    init() throws {
        folder = try TemporaryFolder()
    }

    private func read(_ silence: SilentBook) async throws -> AudiobookReader.File {
        let file = folder.url.appending(path: "\(UUID().uuidString).m4b")
        try await silence.write(to: file)
        return try await AudiobookReader.live(time: time.client).read(file, "File Name")
    }

    /// Short, so a test can list them: "1 Intro 0-4".
    private func chapters(_ silence: SilentBook) async throws -> [String] {
        try await read(silence).book.chapters.map { chapter in
            "\(chapter.number) \(chapter.title) \(Int(chapter.start.rounded()))-\(Int(chapter.end.rounded()))"
        }
    }

    // MARK: - Title, author and cover

    @Test func readsWhatTheFileSaysAboutItself() async throws {
        let cover = try picture(width: 4, height: 4)
        let file = try await read(SilentBook(seconds: 12, title: "Dracula", artist: "Bram Stoker", cover: cover))
        #expect(file.book.title == "Dracula")
        #expect(file.book.author == "Bram Stoker")
        #expect(abs(file.book.duration - 12) < 0.2)
        #expect(file.cover == cover)
    }

    @Test func aNewBookStartsAtTheBeginningAndWasNeverPlayed() async throws {
        let book = try await read(SilentBook(title: "Dracula")).book
        #expect(book.position == 0)
        #expect(book.lastPlayedAt == nil)
        #expect(!book.isFinished)
        #expect(book.addedAt == time.now)
    }

    @Test func aFileWithNothingToSayGetsItsOwnName() async throws {
        let file = try await read(SilentBook())
        #expect(file.book.title == "File Name")
        #expect(file.book.author == nil)
        #expect(file.book.chapters.isEmpty)
        #expect(file.cover == nil)
    }

    @Test func theAlbumStandsInForAMissingTitle() async throws {
        #expect(try await read(SilentBook(album: "Dracula")).book.title == "Dracula")
        #expect(try await read(SilentBook(title: "  ", album: "Dracula")).book.title == "Dracula")
        #expect(try await read(SilentBook(title: "Dracula", album: "Classics")).book.title == "Dracula")
    }

    @Test func spacesAroundTextAreLeftOut() async throws {
        let book = try await read(SilentBook(title: " Dracula\n", artist: " Bram Stoker ")).book
        #expect(book.title == "Dracula")
        #expect(book.author == "Bram Stoker")
    }

    @Test func anEmptyTextCountsAsMissing() async throws {
        let book = try await read(SilentBook(title: " ", album: " ", artist: " ")).book
        #expect(book.title == "File Name")
        #expect(book.author == nil)
    }

    // MARK: - Chapters

    @Test func readsChaptersTheAppleWay() async throws {
        let silence = SilentBook(appleChapters: [(0, "Intro"), (4, "Déjà vu"), (7, "Fin")])
        #expect(try await chapters(silence) == ["1 Intro 0-4", "2 Déjà vu 4-7", "3 Fin 7-10"])
    }

    @Test func readsChaptersTheNeroWay() async throws {
        let silence = SilentBook(neroChapters: [(0, "Intro"), (4, "Déjà vu"), (7, "Fin")])
        #expect(try await chapters(silence) == ["1 Intro 0-4", "2 Déjà vu 4-7", "3 Fin 7-10"])
    }

    /// Like most downloads, so they can play while they come in.
    @Test func aFileCanStartWithItsDetails() async throws {
        let silence = SilentBook(
            title: "Dracula", appleChapters: [(0, "Intro"), (4, "Fin")], startsWithDetails: true
        )
        #expect(try await read(silence).book.title == "Dracula")
        #expect(try await chapters(silence) == ["1 Intro 0-4", "2 Fin 4-10"])
    }

    @Test func aFileWithBothKindsHasItsChaptersOnce() async throws {
        let silence = SilentBook(appleChapters: [(0, "Intro"), (4, "Fin")], neroChapters: [(0, "Intro"), (4, "Fin")])
        #expect(try await chapters(silence) == ["1 Intro 0-4", "2 Fin 4-10"])
    }

    /// Or there would be a gap to land in, or a place in two chapters at once.
    @Test func everyChapterRunsUntilTheNextOne() async throws {
        let silence = SilentBook(neroChapters: [(0, "A"), (2.5, "B"), (9.5, "C")])
        let book = try await read(silence).book
        #expect(book.chapters.map(\.start) == [0, 2.5, 9.5])
        #expect(book.chapters.map(\.end) == [2.5, 9.5, book.duration])
    }

    @Test func chaptersAreSortedByWhereTheyStart() async throws {
        let silence = SilentBook(neroChapters: [(7, "C"), (0, "A"), (4, "B")])
        #expect(try await chapters(silence) == ["1 A 0-4", "2 B 4-7", "3 C 7-10"])
    }

    @Test func aChapterWithoutALengthIsLeftOut() async throws {
        let silence = SilentBook(neroChapters: [(0, "A"), (4, "Empty"), (4, "B")])
        #expect(try await chapters(silence) == ["1 A 0-4", "2 B 4-10"])
    }

    @Test func aChapterAfterTheEndIsLeftOut() async throws {
        let silence = SilentBook(neroChapters: [(0, "A"), (4, "B"), (11, "Too Late")])
        #expect(try await chapters(silence) == ["1 A 0-4", "2 B 4-10"])
    }

    @Test func aFirstChapterCanStartLater() async throws {
        let silence = SilentBook(neroChapters: [(3, "A"), (6, "B")])
        #expect(try await chapters(silence) == ["1 A 3-6", "2 B 6-10"])
    }

    @Test func aChapterWithoutATitleGetsItsNumber() async throws {
        let silence = SilentBook(neroChapters: [(0, " Intro "), (4, ""), (7, "  ")])
        #expect(try await chapters(silence) == ["1 Intro 0-4", "2 Chapter 2 4-7", "3 Chapter 3 7-10"])
    }

    @Test func damagedChaptersDoNotKeepABookOut() async throws {
        let file = folder.url.appending(path: "damaged.m4b")
        try await SilentBook(title: "Dracula").write(to: file)
        let chapters = neroBox([(0, "Intro"), (4, "Fin")], count: 9)
        try Data(contentsOf: file).addingToUserData(chapters).write(to: file)
        let book = try await AudiobookReader.live(time: time.client).read(file, "File Name").book
        #expect(book.title == "Dracula")
        #expect(book.chapters.isEmpty)
    }

    // MARK: - Not an audiobook

    @Test(arguments: [Data(), Data("Chapter 1. It was a dark and stormy night.".utf8), Data(repeating: 255, count: 5000)])
    func aFileThatIsSomethingElseIsUnreadable(contents: Data) async throws {
        let file = try folder.write(contents, to: "fake.m4b")
        await #expect(throws: ImportError.unreadable) {
            try await AudiobookReader.live(time: time.client).read(file, "File Name")
        }
    }

    @Test func aFileThatIsGoneIsUnreadable() async throws {
        await #expect(throws: ImportError.unreadable) {
            try await AudiobookReader.live(time: time.client).read(folder.url.appending(path: "gone.m4b"), "File Name")
        }
    }

    @Test(arguments: [0.1, 0.5, 0.95])
    func aFileCutOffBeforeItsDetailsIsUnreadable(part: Double) async throws {
        let file = folder.url.appending(path: "whole.m4b")
        try await SilentBook(title: "Dracula").write(to: file)
        let whole = try Data(contentsOf: file)
        let half = try folder.write(whole.prefix(Int(Double(whole.count) * part)), to: "half.m4b")
        await #expect(throws: ImportError.unreadable) {
            try await AudiobookReader.live(time: time.client).read(half, "File Name")
        }
    }

    @Test func aFileWithoutAnyAudioIsUnreadable() async throws {
        let empty = box("ftyp", Data("M4B \0\0\0\0M4B isom".utf8)) + box("moov", box("udta", neroBox([(0, "Intro")])))
        let file = try folder.write(empty, to: "empty.m4b")
        await #expect(throws: ImportError.unreadable) {
            try await AudiobookReader.live(time: time.client).read(file, "File Name")
        }
    }
}
