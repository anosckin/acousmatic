import SwiftUI

struct ChapterListView: View {
    let book: Book
    let current: Chapter?
    let onSelect: (Chapter) -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                List(book.chapters) { chapter in
                    let isCurrent = chapter == current

                    Button {
                        onSelect(chapter)
                    } label: {
                        row(chapter)
                    }
                    .buttonStyle(.plain)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Rectangle().fill(.tint).opacity(isCurrent ? 0.15 : 0))
                    .id(chapter.id)
                    .accessibilityAddTraits(isCurrent ? .isSelected : [])
                }
                .listStyle(.plain)
                .animation(.default, value: current)
                .onAppear { proxy.scrollTo(current?.id, anchor: .center) }
            }
        }
        .frame(minWidth: 320, idealWidth: 360, minHeight: 320, idealHeight: 480)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .flatPresentation()
    }

    private var header: some View {
        Text(book.title)
            .font(.headline)
            .lineLimit(1)
            .padding(.horizontal)
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.top, 16)
            .padding(.bottom, 8)
    }

    private func row(_ chapter: Chapter) -> some View {
        HStack {
            Text(chapter.title)
                .fontWeight(.semibold)
            Spacer()
            Text((chapter.end - chapter.start).rounded().clockText)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
        .contentShape(.rect)
    }
}
