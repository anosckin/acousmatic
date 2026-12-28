import Foundation

struct SettingsRepository: Sendable {
    var get: @Sendable () async throws -> Settings
    var setPlaybackSpeed: @Sendable (_ speed: Double) async throws -> Void
    var setSkipInterval: @Sendable (_ seconds: Int) async throws -> Void
    var setBookOrder: @Sendable (_ order: BookOrder) async throws -> Void
    var settingsStream: @Sendable () async -> AsyncThrowingStream<Settings, Error>
}

extension SettingsRepository {
    static func live(local: LocalDataSource = DataSourceContainer.shared.local) -> Self {
        Self(
            get: { try await local.getSingleton(Settings.self) },
            setPlaybackSpeed: { speed in try await local.updateSingleton(Settings.self) { $0.playbackSpeed = speed } },
            setSkipInterval: { seconds in try await local.updateSingleton(Settings.self) { $0.skipInterval = seconds } },
            setBookOrder: { order in try await local.updateSingleton(Settings.self) { $0.bookOrder = order } },
            settingsStream: { local.observeSingleton(Settings.self) }
        )
    }
}
