import Foundation
import Observation

@MainActor @Observable
final class SettingsViewModel {
    enum ViewState {
        case idle
        case loading
        case loaded(Settings)
        case error(UserFacingError)
    }

    private(set) var viewState: ViewState = .idle
    var alertError: UserFacingError?

    private static let loadError = UserFacingError(
        title: "Couldn't Load Your Settings",
        message: "Acousmatic couldn't read what you saved. Close Settings and open it again."
    )

    private let repository: SettingsRepositoryProtocol
    private var watcherTask: Task<Void, Never>?

    init(repository: SettingsRepositoryProtocol = SettingsRepository()) {
        self.repository = repository
    }

    func setup() async {
        guard case .idle = viewState else { return }
        viewState = .loading
        do {
            viewState = try await .loaded(repository.get())
            startWatching()
        } catch {
            viewState = .error(Self.loadError)
        }
    }

    func setSkipInterval(_ seconds: Int) async {
        do {
            try await repository.setSkipInterval(seconds)
        } catch {
            alertError = UserFacingError(
                title: "Your Skip Length Wasn't Saved",
                message: "The buttons still jump as far as before. Try changing it again."
            )
        }
    }

    func setBookOrder(_ order: BookOrder) async {
        do {
            try await repository.setBookOrder(order)
        } catch {
            alertError = UserFacingError(
                title: "Your Book Order Wasn't Saved",
                message: "Your library is still in the order it was. Try changing it again."
            )
        }
    }

    private func startWatching() {
        watcherTask?.cancel()
        watcherTask = Task { [weak self, repository] in
            do {
                for try await settings in await repository.settingsStream() {
                    self?.viewState = .loaded(settings)
                }
            } catch {
                self?.viewState = .error(Self.loadError)
            }
        }
    }

    isolated deinit {
        watcherTask?.cancel()
    }
}
