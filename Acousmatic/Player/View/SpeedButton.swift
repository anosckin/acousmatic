import SwiftUI

/// Its own view so that it only redraws when the speed changes. The rest of the
/// screen redraws as time passes.
struct SpeedButton: View {
    let speed: Double
    let onPick: (Double) async -> Void

    @State private var isPicking = false

    var body: some View {
        Button {
            isPicking = true
        } label: {
            Text(speed.speedText)
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundStyle(Color.primary)
        }
        .accessibilityLabel("Playback Speed")
        .accessibilityValue(speed.speedText)
        .sheetOrPopover(isPresented: $isPicking) {
            ValuePicker(
                title: "Speed",
                value: speed,
                range: Settings.speedRange,
                step: Settings.speedStep,
                mark: Settings.default.playbackSpeed,
                presets: Settings.quickSpeeds,
                valueText: { "\($0.formatted(.number.precision(.fractionLength(2))))×" },
                presetText: { $0.formatted(.number.precision(.fractionLength(1))) },
                onPick: onPick
            )
            .fittedSheet()
        }
    }
}
