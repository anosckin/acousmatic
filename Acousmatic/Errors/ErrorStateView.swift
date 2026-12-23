import SwiftUI

/// Takes the place of a screen's content when it couldn't be loaded.
struct ErrorStateView: View {
    let error: UserFacingError

    var body: some View {
        ContentUnavailableView(
            error.title,
            systemImage: "exclamationmark.triangle",
            description: Text(error.message)
        )
    }
}
