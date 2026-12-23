import SwiftUI

@main
struct AcousmaticApp: App {
    init() {
        DependencyContainer.shared.player.start()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .defaultSize(width: 900, height: 640)
    }
}

/// Two columns on iPad and Mac. On iPhone the same view folds into a list that
/// opens a book on top of itself.
struct RootView: View {
    @State private var viewModel = RootViewModel()

    var body: some View {
        @Bindable var viewModel = viewModel

        NavigationSplitView {
            LibraryView()
                .navigationSplitViewColumnWidth(min: 280, ideal: 320)
        } detail: {
            switch viewModel.router.destination {
            case let .book(id):
                // The id gives each book its own screen state.
                PlayerView(bookId: id)
                    .id(id)
            case nil:
                ContentUnavailableView(
                    "No Book Open",
                    systemImage: "headphones",
                    description: Text("Pick one from your library.")
                )
            }
        }
        .navigationSplitViewStyle(.balanced)
        .environment(viewModel.router)
        .errorAlert($viewModel.playbackError)
        .task { await viewModel.followPlaybackFailures() }
    }
}
