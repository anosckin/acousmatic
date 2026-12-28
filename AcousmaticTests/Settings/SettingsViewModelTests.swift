@testable import Acousmatic
import Testing

@MainActor @Suite(.timeLimit(.minutes(1)))
struct SettingsViewModelTests {
    private let repository = SettingsRepository.live(local: LocalDataSource(stack: CoreDataStack(inMemory: true)))

    private func loaded(replacing change: (inout SettingsRepository) -> Void = { _ in }) async -> SettingsViewModel {
        var repository = repository
        change(&repository)
        let viewModel = SettingsViewModel(repository: repository)
        await viewModel.setup()
        return viewModel
    }

    @Test func showsWhatIsStored() async throws {
        try await repository.setSkipInterval(45)
        let viewModel = await loaded()
        #expect(viewModel.viewState.settings == Settings(playbackSpeed: 1, skipInterval: 45, bookOrder: .recent))
    }

    @Test func loadsOnlyOnce() async {
        let timesRead = Locked(0)
        let viewModel = await loaded { $0.get = { timesRead.change { $0 += 1 }; return .default } }
        await viewModel.setup()
        #expect(timesRead.value == 1)
    }

    @Test func saysSoWhenTheyCannotBeRead() async {
        let viewModel = await loaded { $0.get = { throw Failure() } }
        #expect(viewModel.viewState.error?.title == "Couldn't Load Your Settings")
    }

    @Test func saysSoWhenTheyCannotBeFollowedAnymore() async {
        let viewModel = await loaded { $0.settingsStream = { AsyncThrowingStream { $0.finish(throwing: Failure()) } } }
        await wait(for: "the error") { viewModel.viewState.error != nil }
        #expect(viewModel.viewState.error?.title == "Couldn't Load Your Settings")
    }

    @Test func changesAreStoredAndShown() async throws {
        let viewModel = await loaded()
        await viewModel.setSkipInterval(15)
        await viewModel.setBookOrder(.title)
        let expected = Settings(playbackSpeed: 1, skipInterval: 15, bookOrder: .title)
        await wait(for: "the changes") { viewModel.viewState.settings == expected }
        #expect(try await repository.get() == expected)
        #expect(viewModel.alertError == nil)
    }

    /// The speed is on another screen.
    @Test func followsAChangeFromElsewhere() async throws {
        let viewModel = await loaded()
        try await repository.setPlaybackSpeed(2)
        await wait(for: "the new speed") { viewModel.viewState.settings?.playbackSpeed == 2 }
    }

    @Test func saysSoWhenTheSkipLengthIsNotStored() async {
        let viewModel = await loaded { $0.setSkipInterval = { _ in throw Failure() } }
        await viewModel.setSkipInterval(15)
        #expect(viewModel.alertError?.title == "Your Skip Length Wasn't Saved")
        #expect(viewModel.viewState.settings == .default)
    }

    @Test func saysSoWhenTheBookOrderIsNotStored() async {
        let viewModel = await loaded { $0.setBookOrder = { _ in throw Failure() } }
        await viewModel.setBookOrder(.title)
        #expect(viewModel.alertError?.title == "Your Book Order Wasn't Saved")
        #expect(viewModel.viewState.settings == .default)
    }

    @Test func isGoneOnceItsScreenIs() async {
        var viewModel: SettingsViewModel? = await loaded()
        weak let remaining = viewModel
        viewModel = nil
        #expect(remaining == nil)
    }
}

private extension SettingsViewModel.ViewState {
    var settings: Settings? {
        if case let .loaded(settings) = self { settings } else { nil }
    }

    var error: UserFacingError? {
        if case let .error(error) = self { error } else { nil }
    }
}
