@testable import Acousmatic
import Foundation
import Testing

// Dependencies that fail the test when they're used. A test starts from one of
// these and replaces only what it needs.

/// What a dependency throws when a test wants it to fail.
struct Failure: Error {}

private func fail(_ call: String) {
    Issue.record("\(call) wasn't expected to be used")
}

extension BookRepository {
    static let unused = Self(
        fetchAll: { fail("fetchAll"); throw Failure() },
        fetch: { _ in fail("fetch"); throw Failure() },
        add: { _, _, _ in fail("add"); throw Failure() },
        savePosition: { _, _, _ in fail("savePosition"); throw Failure() },
        setFinished: { _, _ in fail("setFinished"); throw Failure() },
        delete: { _ in fail("delete"); throw Failure() },
        booksStream: { fail("booksStream"); return AsyncThrowingStream { $0.finish(throwing: Failure()) } },
        bookStream: { _ in fail("bookStream"); return AsyncThrowingStream { $0.finish(throwing: Failure()) } },
        audioURL: { _ in fail("audioURL"); return URL(filePath: "/unused") },
        cover: { _, _ in fail("cover"); throw Failure() }
    )
}

extension BookFileDataSource {
    static let unused = Self(
        audioURL: { _ in fail("audioURL"); return URL(filePath: "/unused") },
        cover: { _, _ in fail("cover"); throw Failure() },
        add: { _, _, _ in fail("add"); throw Failure() },
        delete: { _ in fail("delete"); throw Failure() }
    )
}

extension SettingsRepository {
    static let unused = Self(
        get: { fail("get"); throw Failure() },
        setPlaybackSpeed: { _ in fail("setPlaybackSpeed"); throw Failure() },
        setSkipInterval: { _ in fail("setSkipInterval"); throw Failure() },
        setBookOrder: { _ in fail("setBookOrder"); throw Failure() },
        settingsStream: { fail("settingsStream"); return AsyncThrowingStream { $0.finish(throwing: Failure()) } }
    )
}

extension ImportService {
    static let unused = Self { _ async throws(ImportError) in
        fail("importBook")
        throw .notSaved
    }
}

extension PlayerService {
    static let unused = Self(
        start: { fail("start") },
        stateStream: { fail("stateStream"); return AsyncStream { $0.finish() } },
        failureStream: { fail("failureStream"); return AsyncStream { $0.finish() } },
        play: { _ in fail("play") },
        pause: { fail("pause") },
        seek: { _, _ in fail("seek") },
        skip: { _, _ in fail("skip") },
        skipChapter: { _, _ in fail("skipChapter") },
        timerStream: { fail("timerStream"); return AsyncStream { $0.finish() } },
        setTimer: { _ in fail("setTimer") }
    )
}
