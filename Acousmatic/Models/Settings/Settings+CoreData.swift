import CoreData
import Foundation

extension Settings: PersistableSingleton {
    static let entityName = "CDSettings"
    static let defaultValue = Settings.default

    static func map(_ cd: CDSettings) -> Settings {
        Settings(
            playbackSpeed: cd.playbackSpeed,
            skipInterval: Int(cd.skipInterval),
            bookOrder: BookOrder(rawValue: cd.bookOrder) ?? Settings.default.bookOrder
        )
    }

    static func apply(_ value: Settings, to cd: CDSettings) {
        cd.id = Settings.singletonId
        cd.playbackSpeed = value.playbackSpeed
        cd.skipInterval = Int32(value.skipInterval)
        cd.bookOrder = value.bookOrder.rawValue
    }
}
