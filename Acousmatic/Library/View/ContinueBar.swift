import SwiftUI

/// Floats over the library, so the last book is always one tap away. It reads
/// the player itself, so the list behind it doesn't redraw as time passes.
struct ContinueBar: View {
    let book: Book
    let viewModel: LibraryViewModel
    let onOpen: () -> Void

    var body: some View {
        let isPlaying = viewModel.isPlaying(book)
        let position = viewModel.position(in: book)
        // The same stretch as the slider on the listening screen, so the two match.
        let range = book.scrubRange(at: position)

        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Button(action: onOpen) {
                    HStack(spacing: 12) {
                        CoverView(bookId: book.id, size: .thumbnail)
                            .frame(width: 44, height: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(book.title)
                                .font(.subheadline.weight(.semibold))
                            place(at: position, in: range)
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)

                Button {
                    // Not inside the task, because it can change before that starts.
                    let wasPlaying = viewModel.isPlaying(book)
                    Task { await viewModel.togglePlayback(of: book, wasPlaying: wasPlaying) }
                } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.title2)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(Color.primary)
                .accessibilityLabel(isPlaying ? "Pause" : "Continue \(book.title)")
            }

            ProgressView(
                value: min(max(position - range.lowerBound, 0), range.upperBound - range.lowerBound),
                total: range.upperBound - range.lowerBound
            )
            .accessibilityLabel("Position")
        }
        .padding(12)
        .background(.background, in: .rect(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(.separator)
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
        .animation(.default, value: isPlaying)
    }

    @ViewBuilder
    private func place(at position: TimeInterval, in range: ClosedRange<TimeInterval>) -> some View {
        let left = range.upperBound - position
        // Like on the listening screen: only time left in the book follows the speed.
        if let chapter = book.chapter(at: position) {
            HStack(spacing: 0) {
                Text(chapter.title)
                // Gets its room first, so a long chapter name is cut and not the time.
                Text(" · \(left.lengthText) left")
                    .layoutPriority(1)
            }
        } else {
            Text("\(viewModel.listeningTime(for: left).lengthText) left")
        }
    }
}
