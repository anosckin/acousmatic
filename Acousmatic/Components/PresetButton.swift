import SwiftUI

/// One of a few values to pick from. Red when it's the current one.
struct PresetButton: View {
    let text: String
    /// Read out loud, so it can say more than there's room for.
    let label: String
    let isSelected: Bool
    let action: () -> Void

    @ScaledMetric private var height: CGFloat = 40

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8)

        Button(action: action) {
            Text(text)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, minHeight: height)
                .background { shape.fill(.tint).opacity(isSelected ? 0.15 : 0) }
                .overlay {
                    shape.strokeBorder(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .animation(.default, value: isSelected)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
