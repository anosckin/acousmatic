import Foundation

final class DataSourceContainer: Sendable {
    static let shared = DataSourceContainer()

    let local: LocalDataSourceProtocol
    let files: BookFileDataSourceProtocol

    init(
        local: LocalDataSourceProtocol = LocalDataSource(stack: .shared),
        files: BookFileDataSourceProtocol = BookFileDataSource()
    ) {
        self.local = local
        self.files = files
    }
}
