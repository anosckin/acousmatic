import SwiftUI

struct ErrorAlertModifier<Actions: View>: ViewModifier {
    @Binding var error: UserFacingError?
    @ViewBuilder let actions: () -> Actions

    func body(content: Content) -> some View {
        content.alert(
            error?.title ?? "",
            isPresented: Binding(
                get: { error != nil },
                set: { isPresented in
                    if !isPresented { error = nil }
                }
            ),
            presenting: error
        ) { _ in
            actions()
        } message: { error in
            Text(error.message)
        }
    }
}

extension View {
    /// For an action that failed while the screen itself is still usable.
    func errorAlert(_ error: Binding<UserFacingError?>) -> some View {
        errorAlert(error) {
            Button("OK", role: .cancel) {}
        }
    }

    /// For a failure the user can do something about right away.
    func errorAlert(
        _ error: Binding<UserFacingError?>,
        @ViewBuilder actions: @escaping () -> some View
    ) -> some View {
        modifier(ErrorAlertModifier(error: error, actions: actions))
    }
}
