import SwiftUI

/// Buttons for the values people pick most, in even columns. Large text gets
/// fewer columns, so nothing is cut off.
struct PresetGrid<Value: Hashable, Content: View>: View {
    let values: [Value]
    /// How many to try, from most to fewest.
    let columns: [Int]
    @ViewBuilder let button: (Value) -> Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(columns, id: \.self, content: grid)
        }
    }

    private func grid(columns: Int) -> some View {
        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            ForEach(Array(stride(from: 0, to: values.count, by: columns)), id: \.self) { start in
                GridRow {
                    ForEach(values[start ..< min(start + columns, values.count)], id: \.self, content: button)
                }
            }
        }
    }
}
