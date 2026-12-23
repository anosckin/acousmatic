import SwiftUI

struct StepButton: View {
    @Environment(\.isEnabled) private var isEnabled

    let label: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.subheadline.weight(.semibold))
                // The circle doesn't grow, so the sign can't outgrow it.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .frame(width: 40, height: 40)
                .overlay { Circle().strokeBorder(.tertiary) }
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.3)
        .accessibilityLabel(label)
    }
}
