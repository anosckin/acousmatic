import SwiftUI

struct CoverView: View {
    enum Size {
        case thumbnail
        case full
    }

    private let size: Size
    @State private var viewModel: CoverViewModel

    init(bookId: UUID, size: Size) {
        self.size = size
        _viewModel = State(wrappedValue: CoverViewModel(
            bookId: bookId,
            maxPixelSize: size == .thumbnail ? 200 : 1200
        ))
    }

    var body: some View {
        Group {
            if let image = viewModel.image {
                switch size {
                case .thumbnail:
                    // A square, so the titles next to the covers line up.
                    Color.clear
                        .overlay { Image(decorative: image, scale: 1).resizable().scaledToFill() }
                        .aspectRatio(1, contentMode: .fit)
                case .full:
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                }
            } else {
                placeholder
            }
        }
        .clipShape(.rect(cornerRadius: size == .thumbnail ? 6 : 12))
        .animation(.default, value: viewModel.image == nil)
        .task { await viewModel.setup() }
    }

    private var placeholder: some View {
        Rectangle()
            .fill(.tint.opacity(0.15))
            .overlay {
                Image(systemName: "headphones")
                    .font(size == .thumbnail ? .body : .largeTitle)
                    .foregroundStyle(.tint)
            }
            .aspectRatio(1, contentMode: .fit)
            .accessibilityHidden(true)
    }
}
