import SwiftUI

extension View {
    /// Slides up from the bottom on iPhone. Where there's more room, it opens
    /// next to the button.
    func sheetOrPopover(
        isPresented: Binding<Bool>,
        @ViewBuilder content: @escaping () -> some View
    ) -> some View {
        modifier(SheetOrPopover(isPresented: isPresented, presented: content))
    }
}

/// A popover alone also turns into a sheet on iPhone, but from the toolbar it
/// grows out of its icon.
private struct SheetOrPopover<Presented: View>: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @Binding var isPresented: Bool
    let presented: () -> Presented

    func body(content: Content) -> some View {
        let isCompact = horizontalSizeClass == .compact || verticalSizeClass == .compact

        content
            .sheet(isPresented: isPresented(when: isCompact), content: presented)
            .popover(isPresented: isPresented(when: !isCompact), content: presented)
    }

    /// Resizing the window swaps one for the other. The one that goes away must
    /// not close the one that takes over.
    private func isPresented(when isInUse: Bool) -> Binding<Bool> {
        Binding {
            isInUse && isPresented
        } set: { newValue in
            if isInUse { isPresented = newValue }
        }
    }
}
