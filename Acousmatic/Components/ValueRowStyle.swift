import SwiftUI

/// A name with its value on the right. The value only moves below when the two
/// don't fit side by side. iOS moves it for any large text, even with room left.
struct ValueRowStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                configuration.label
                Spacer()
                configuration.content
            }
            VStack(alignment: .leading, spacing: 4) {
                configuration.label
                configuration.content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
