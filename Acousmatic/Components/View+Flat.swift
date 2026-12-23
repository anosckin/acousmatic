import SwiftUI

extension View {
    /// A solid background for sheets and popovers, instead of glass.
    func flatPresentation() -> some View {
        presentationBackground(.background)
    }
}

extension ToolbarContent {
    /// Plain buttons in the toolbar, instead of ones on a glass capsule.
    @ToolbarContentBuilder func flat() -> some ToolbarContent {
        if #available(iOS 26, macOS 26, *) {
            sharedBackgroundVisibility(.hidden)
        } else {
            self
        }
    }
}
