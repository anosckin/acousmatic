import Foundation
import Observation

@MainActor @Observable
final class Router {
    /// What the detail column shows. On iPhone it's the screen on top of the library.
    var destination: Destination?

    enum Destination: Hashable {
        case book(id: UUID)
    }

    func close() {
        destination = nil
    }
}
