import SwiftUI

/// A flat slider with a round thumb. The system one has a glass capsule and no
/// setting to change it.
struct CircleSlider: View {
    let label: String
    let value: Double
    let range: ClosedRange<Double>
    /// `nil` moves freely.
    var step: Double?
    /// A small tick on the track, to find a value again.
    var mark: Double?
    let valueText: (Double) -> String
    /// Where the thumb is while it's being moved, so the screen can show it.
    @Binding var draft: Double?
    /// Called once, when the thumb is let go. The thumb stays put until this is
    /// done, so it doesn't jump back for a moment.
    let onCommit: (Double) async -> Void

    @State private var dragStart: Double?
    @GestureState private var isTouching = false

    private static let thumbSize: CGFloat = 20
    private static let trackHeight: CGFloat = 4
    /// How far from the thumb's middle still counts as grabbing it.
    private static let grabRadius: CGFloat = 22

    var body: some View {
        GeometryReader { geometry in
            let travel = max(geometry.size.width - Self.thumbSize, 1)
            let thumbX = travel * fraction(of: draft ?? value)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.quaternary)
                    .frame(height: Self.trackHeight)
                Capsule()
                    .fill(.tint)
                    .frame(width: thumbX + Self.thumbSize / 2, height: Self.trackHeight)
                if let mark {
                    Capsule()
                        .fill(.secondary)
                        .frame(width: 2, height: Self.thumbSize * 0.8)
                        .offset(x: travel * fraction(of: mark) + Self.thumbSize / 2 - 1)
                }
                Circle()
                    // Like the buttons, so it stands out from the line it sits on.
                    .fill(Color.primary)
                    // On a Mac that color is see-through, and the line would show.
                    .background(.background, in: .circle)
                    .frame(width: Self.thumbSize, height: Self.thumbSize)
                    .scaleEffect(dragStart == nil ? 1 : 1.2)
                    .offset(x: thumbX)
            }
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(drag(travel: travel))
        }
        .frame(height: 32)
        .animation(.snappy, value: dragStart == nil)
        .onChange(of: isTouching) { _, isTouching in
            // The system can take a touch over, to scroll or close a sheet. It
            // wasn't meant for the slider then, so nothing should change.
            if !isTouching, dragStart != nil {
                dragStart = nil
                draft = nil
            }
        }
        .accessibilityRepresentation {
            Slider(value: Binding(get: { draft ?? value }, set: { commit(stepped($0)) }), in: range) {
                Text(label)
            }
            .accessibilityValue(valueText(draft ?? value))
        }
    }

    private func drag(travel: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isTouching) { _, isTouching, _ in isTouching = true }
            .onChanged { gesture in
                let start = dragStart ?? startValue(gesture, travel: travel)
                dragStart = start
                let moved = gesture.translation.width / travel * (range.upperBound - range.lowerBound)
                let new = stepped(start + moved)
                // A tap that doesn't move the thumb shouldn't count as a change.
                if new != draft ?? value { draft = new }
            }
            .onEnded { _ in finish() }
    }

    /// Pressing the line moves the thumb there. Grabbing the thumb doesn't move
    /// it until the finger does, so it never jumps under a touch.
    private func startValue(_ gesture: DragGesture.Value, travel: CGFloat) -> Double {
        let pressed = gesture.startLocation.x - Self.thumbSize / 2
        guard abs(pressed - travel * fraction(of: value)) > Self.grabRadius else { return value }
        return range.lowerBound + pressed / travel * (range.upperBound - range.lowerBound)
    }

    private func finish() {
        guard dragStart != nil else { return }
        dragStart = nil
        if let draft { commit(draft) }
    }

    private func commit(_ new: Double) {
        draft = new
        Task {
            await onCommit(new)
            // Unless it was picked up again in the meantime.
            if draft == new, dragStart == nil { draft = nil }
        }
    }

    private func fraction(of value: Double) -> Double {
        let length = range.upperBound - range.lowerBound
        guard length > 0 else { return 0 }
        return min(max((value - range.lowerBound) / length, 0), 1)
    }

    private func stepped(_ value: Double) -> Double {
        let value = min(max(value, range.lowerBound), range.upperBound)
        guard let step else { return value }
        return value.rounded(toMultipleOf: step)
    }
}

extension Double {
    /// Dividing by the inverse of a small step keeps 1.75 exactly 1.75.
    func rounded(toMultipleOf step: Double) -> Double {
        let steps = (self / step).rounded()
        return step < 1 ? steps / (1 / step).rounded() : steps * step
    }
}
