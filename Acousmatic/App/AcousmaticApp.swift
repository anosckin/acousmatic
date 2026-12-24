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
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var viewModel = RootViewModel()

    var body: some View {
        @Bindable var viewModel = viewModel

        NavigationSplitView {
            // With two columns the book's own controls are already on screen.
            LibraryView(showsContinueBar: horizontalSizeClass == .compact)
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
