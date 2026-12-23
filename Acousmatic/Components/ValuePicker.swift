import SwiftUI

/// Sets a number: a slider for any value, and buttons for the ones people pick most.
struct ValuePicker: View {
    let title: String
    let value: Double
    let range: ClosedRange<Double>
    let step: Double
    let mark: Double
    let presets: [Double]
    /// Shown on top, with its unit.
    let valueText: (Double) -> String
    /// Shown on the buttons, where there's no room for a unit.
    let presetText: (Double) -> String
    let onPick: (Double) async -> Void

    @State private var draft: Double?

    var body: some View {
        let shown = draft ?? value

        VStack(spacing: 20) {
            HStack {
                Text(title)
                Spacer()
                Text(valueText(shown))
                    .monospacedDigit()
            }
            .font(.headline)

            HStack(spacing: 12) {
                stepButton("Less", systemImage: "minus", to: shown - step)
                CircleSlider(
                    label: title,
                    value: value,
                    range: range,
                    step: step,
                    mark: mark,
                    valueText: valueText,
                    draft: $draft,
                    onCommit: onPick
                )
                stepButton("More", systemImage: "plus", to: shown + step)
            }

            HStack(spacing: 8) {
                ForEach(presets, id: \.self) { preset in
                    PresetButton(text: presetText(preset), label: valueText(preset), isSelected: preset == shown) {
                        Task { await onPick(preset) }
                    }
                }
            }
        }
    }

    private func stepButton(_ label: String, systemImage: String, to next: Double) -> some View {
        let next = next.rounded(toMultipleOf: step)

        return StepButton(label: label, systemImage: systemImage) {
            Task { await onPick(next) }
        }
        .disabled(!range.contains(next))
    }
}
