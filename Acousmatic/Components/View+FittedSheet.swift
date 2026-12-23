import SwiftUI

extension View {
    /// A sheet just tall enough for what's in it, at any text size.
    func fittedSheet() -> some View {
        modifier(FittedSheet())
    }
}

private struct FittedSheet: ViewModifier {
    /// Only until the first layout, which measures the real one.
    @State private var height: CGFloat = 200

    func body(content: Content) -> some View {
        content
            .padding(.horizontal)
            .padding(.vertical, 24)
            .frame(minWidth: 320, idealWidth: 360)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
            .presentationDetents([.height(height)])
            .presentationDragIndicator(.visible)
            .flatPresentation()
    }
}
