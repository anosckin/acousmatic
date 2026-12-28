import Foundation

final class DataSourceContainer: Sendable {
    static let shared = DataSourceContainer()

    let local: LocalDataSource
    let files: BookFileDataSource

    init(
        local: LocalDataSource = LocalDataSource(stack: .shared),
        files: BookFileDataSource = .live()
    ) {
        self.local = local
        self.files = files
    }
}
