import SwiftUI

struct TimerButton: View {
    let timer: SleepTimer?
    /// Until it pauses the book. `nil` when it's off.
    let left: TimeInterval?
    /// Counts the current one. 0 when the book has no chapters.
    let chaptersLeft: Int
    let onSet: (SleepTimer?) async -> Void

    @State private var isPicking = false
    @State private var keepsRoomForHours = false

    var body: some View {
        Button {
            isPicking = true
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "timer")
                if let left {
                    ZStack(alignment: .leading) {
                        // Keeps its width when 1:00:00 turns into 59:59, or 10:00
                        // into 9:59, so the buttons next to it stay put.
                        Text(keepsRoomForHours ? "0:00:00" : "00:00").hidden()
                        Text(left.clockText)
                    }
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .transition(.opacity)
                }
            }
            .foregroundStyle(Color.primary)
            .animation(.default, value: timer == nil)
        }
        .onChange(of: left, initial: true) { old, new in
            // Counting down goes a second or so at a time. A bigger drop is a new
            // timer or a skip, and those can take less room.
            let isCountingDown = (old ?? 0) - (new ?? 0) < 5
            keepsRoomForHours = (new ?? 0) >= 3600 || (keepsRoomForHours && isCountingDown)
        }
        .accessibilityLabel("Timer")
        .accessibilityValue(spokenStatus)
        .sheetOrPopover(isPresented: $isPicking) {
            TimerPicker(timer: timer, chaptersLeft: chaptersLeft, onSet: onSet)
        }
    }

    private var spokenStatus: String {
        guard let timer, let left else { return "Off" }
        return switch timer {
        case .minutes: left.clockText
        case let .chapters(count): "\(count == 1 ? "1 chapter" : "\(count) chapters"), \(left.clockText)"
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

            PresetGrid(values: SleepTimer.quickMinutes, columns: [3, 2]) { minutes in
                PresetButton(
                    text: "\(minutes) min",
                    label: "\(minutes) minutes",
                    isSelected: minutes == pickedMinutes
                ) {
                    set(.lasting(minutes))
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
