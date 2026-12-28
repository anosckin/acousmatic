import Foundation

/// A new, empty folder that is gone once the test is done with it.
final class TemporaryFolder: Sendable {
    let url = URL.temporaryDirectory.appending(path: "test-\(UUID().uuidString)", directoryHint: .isDirectory)

    init() throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    /// Everything in it, with what's in its folders.
    var contents: [String] {
        get throws { try FileManager.default.subpathsOfDirectory(atPath: url.path).sorted() }
    }

    func write(_ data: Data, to name: String) throws -> URL {
        let file = url.appending(path: name)
        try data.write(to: file)
        return file
    }
}

extension URL {
    var exists: Bool {
        FileManager.default.fileExists(atPath: path)
    }
}
