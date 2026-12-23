import SwiftUI

struct TimerButton: View {
    let timer: SleepTimer?
    /// Until it pauses the book. `nil` when it's off.
    let left: TimeInterval?
    /// Counts the current one. 0 when the book has no chapters.
    let chaptersLeft: Int
    let onSet: (SleepTimer?) async -> Void

    @State private var isPicking = false

    var body: some View {
        Button {
            isPicking = true
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "timer")
                if let left {
                    ZStack(alignment: .leading) {
                        // Keeps its width when 10:00 turns into 9:59, so the
                        // buttons next to it stay put.
                        Text("00:00").hidden()
                        Text(text(for: left))
                    }
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .transition(.opacity)
                }
            }
            .foregroundStyle(Color.primary)
            .animation(.default, value: timer == nil)
        }
        .accessibilityLabel("Timer")
        .accessibilityValue(spokenStatus)
        .sheetOrPopover(isPresented: $isPicking) {
            TimerPicker(timer: timer, chaptersLeft: chaptersLeft, onSet: onSet)
        }
    }

    /// Goes up to "99:59" before it needs hours, or the 60 minute timer would
    /// get narrower after its first second.
    private func text(for left: TimeInterval) -> String {
        left < 6000
            ? Duration.seconds(left.rounded(.down)).formatted(.time(pattern: .minuteSecond))
            : left.clockText
    }

    private var spokenStatus: String {
        guard let timer, let left else { return "Off" }
        return switch timer {
        case .minutes: text(for: left)
        case let .chapters(count): "\(count == 1 ? "1 chapter" : "\(count) chapters"), \(text(for: left))"
        }
    }
}

private struct TimerPicker: View {
    @Environment(\.dismiss) private var dismiss

    let timer: SleepTimer?
    let chaptersLeft: Int
    let onSet: (SleepTimer?) async -> Void

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Text("Timer")
                Spacer()
                if timer != nil {
                    Button("Turn Off") { set(nil) }
                        .buttonStyle(.plain)
                        .transition(.opacity)
                }
            }
            .font(.headline)

            LazyVGrid(columns: Array(repeating: GridItem(spacing: 8), count: 3), spacing: 8) {
                ForEach(SleepTimer.quickMinutes, id: \.self) { minutes in
                    PresetButton(
                        text: "\(minutes) min",
                        label: "\(minutes) minutes",
                        isSelected: minutes == pickedMinutes
                    ) {
                        set(.lasting(minutes))
                    }
                }
            }

            if chaptersLeft > 0 {
                chapters
            }
        }
        .animation(.default, value: timer == nil)
        .fittedSheet()
    }

    /// Stays open, so the count can be changed. The minus and plus work without
    /// picking it first.
    private var chapters: some View {
        let picked: Int? = if case let .chapters(count) = timer { count } else { nil }
        let count = picked ?? 1
        let title = count == 1 ? "End of chapter" : "End of \(count) chapters"

        return HStack(spacing: 12) {
            StepButton(label: "One Chapter Less", systemImage: "minus") {
                Task { await onSet(.chapters(count - 1)) }
            }
            .disabled(count <= 1)
            PresetButton(text: title, label: title, isSelected: picked != nil) {
                Task { await onSet(.chapters(count)) }
            }
            StepButton(label: "One Chapter More", systemImage: "plus") {
                Task { await onSet(.chapters(count + 1)) }
            }
            .disabled(count >= chaptersLeft)
        }
    }

    private func set(_ timer: SleepTimer?) {
        Task { await onSet(timer) }
        dismiss()
    }

    private var pickedMinutes: Int? {
        if case let .minutes(minutes, _) = timer { minutes } else { nil }
    }
}
