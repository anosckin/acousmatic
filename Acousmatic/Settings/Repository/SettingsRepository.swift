import Foundation

protocol SettingsRepositoryProtocol: Sendable {
    func get() async throws -> Settings
    func setPlaybackSpeed(_ speed: Double) async throws
    func setSkipInterval(_ seconds: Int) async throws
    func setBookOrder(_ order: BookOrder) async throws
    func settingsStream() async -> AsyncThrowingStream<Settings, Error>
}

struct SettingsRepository: SettingsRepositoryProtocol {
    private let local: LocalDataSourceProtocol

    init(local: LocalDataSourceProtocol = DataSourceContainer.shared.local) {
        self.local = local
    }

    func get() async throws -> Settings {
        try await local.getSingleton(Settings.self)
    }

    func setPlaybackSpeed(_ speed: Double) async throws {
        try await local.updateSingleton(Settings.self) { $0.playbackSpeed = speed }
    }

    func setSkipInterval(_ seconds: Int) async throws {
        try await local.updateSingleton(Settings.self) { $0.skipInterval = seconds }
    }

    func setBookOrder(_ order: BookOrder) async throws {
        try await local.updateSingleton(Settings.self) { $0.bookOrder = order }
    }

    func settingsStream() async -> AsyncThrowingStream<Settings, Error> {
        await local.observeSingleton(Settings.self)
    }
}
