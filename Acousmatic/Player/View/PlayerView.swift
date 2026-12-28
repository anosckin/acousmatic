import SwiftUI

struct PlayerView: View {
    @Environment(Router.self) private var router
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var viewModel: PlayerViewModel
    @State private var scrubDraft: TimeInterval?

    init(bookId: UUID) {
        _viewModel = State(wrappedValue: PlayerViewModel(bookId: bookId))
    }

    var body: some View {
        @Bindable var viewModel = viewModel

        Group {
            switch viewModel.viewState {
            case .idle, .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case let .loaded(data):
                loadedContent(data)
            case .notFound:
                ContentUnavailableView(
                    "Book Not Found",
                    systemImage: "questionmark.folder",
                    description: Text("This book may have been deleted.")
                )
                .onAppear { router.close() }
            case let .error(error):
                ErrorStateView(error: error)
            }
        }
        .errorAlert($viewModel.alertError)
        .task { await viewModel.setup() }
    }

    private func loadedContent(_ data: PlayerData) -> some View {
        // Side by side on an iPhone held sideways, where there's no height to stack.
        let isShort = verticalSizeClass == .compact
        let layout = isShort
            ? AnyLayout(HStackLayout(spacing: 32))
            : AnyLayout(VStackLayout(spacing: 24))

        return layout {
            CoverView(bookId: data.book.id, size: .full)
                .frame(maxWidth: 400, maxHeight: 400)

            if isShort {
                // Large text can still be too tall, and then it scrolls.
                ViewThatFits(in: .vertical) {
                    controls(data, spacing: 16)
                    ScrollView { controls(data, spacing: 16) }
                }
            } else {
                controls(data, spacing: 24)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, isShort ? 0 : 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                SpeedButton(speed: data.settings.playbackSpeed, onPick: viewModel.setPlaybackSpeed)
                TimerButton(
                    timer: data.timer,
                    left: data.timerLeft,
                    chaptersLeft: data.book.chaptersLeft(at: data.position),
                    onSet: viewModel.setTimer
                )
                if !data.book.chapters.isEmpty {
                    ChaptersButton(book: data.book, current: data.chapter, onPick: viewModel.move) {
                        Image(systemName: "list.bullet")
                            .foregroundStyle(Color.primary)
                    }
                    .accessibilityLabel("Chapters")
                }
            }
            .flat()
        }
        #if os(macOS)
            .navigationTitle(data.book.title)
        #else
            .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func controls(_ data: PlayerData, spacing: CGFloat) -> some View {
        VStack(spacing: spacing) {
            titles(data.book)
            scrubber(data)
            PlaybackControls(
                isPlaying: data.isPlaying,
                skipInterval: data.settings.skipInterval,
                hasChapters: !data.book.chapters.isEmpty,
                hasNextChapter: data.book.chapter(after: data.position) != nil,
                onToggle: togglePlayback,
                onSkip: viewModel.skip,
                onSkipChapter: viewModel.skipChapter
            )
            // Any bigger and five buttons don't fit next to each other on an iPhone.
            // Held sideways there's no height for them to grow at all.
            .dynamicTypeSize(...(verticalSizeClass == .compact ? DynamicTypeSize.large : .accessibility1))
        }
        .frame(maxWidth: 480)
    }

    private func togglePlayback() {
        // Not inside the task, because it can change before that starts.
        guard case let .loaded(data) = viewModel.viewState else { return }
        Task { await viewModel.togglePlayback(wasPlaying: data.isPlaying) }
    }

    private func titles(_ book: Book) -> some View {
        VStack(spacing: 4) {
            Text(book.title)
                .font(.title2.bold())
                .lineLimit(2)
            if let author = book.author {
                Text(author)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .multilineTextAlignment(.center)
    }

    private func scrubber(_ data: PlayerData) -> some View {
        let range = data.scrubRange
        let position = scrubDraft ?? data.position

        return VStack(spacing: 4) {
            if let chapter = data.chapter {
                ChaptersButton(book: data.book, current: chapter, onPick: viewModel.move) {
                    Text(chapter.title)
                        .font(.subheadline)
                        .lineLimit(1)
                        .contentTransition(.opacity)
                        .animation(.default, value: chapter)
                        // Easier to hit than one line of small text.
                        .contentShape(Rectangle().inset(by: -12))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Shows all chapters")
            }
            CircleSlider(
                label: "Position",
                value: data.position,
                range: range,
                valueText: { ($0 - range.lowerBound).clockText },
                draft: $scrubDraft,
                onCommit: viewModel.seek
            )
            times(in: data, at: position)
        }
    }

    /// The same three as in Audible. Only the middle one follows the speed. The
    /// other two are places on the slider.
    private func times(in data: PlayerData, at position: TimeInterval) -> some View {
        let range = data.scrubRange
        let left = max(range.upperBound - position, 0)
        let elapsed = Text(max(position - range.lowerBound, 0).clockText)
        let bookLeft = Text(bookLeft(in: data, at: position))
            .fontWeight(.semibold)
            .foregroundStyle(Color.primary)
        let rangeLeft = Text("-\(left.clockText)")
            .accessibilityLabel("\(left.lengthText) left in \(data.chapter == nil ? "book" : "chapter")")

        // Large text needs a second line.
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                elapsed.frame(maxWidth: .infinity, alignment: .leading)
                // Gets its full width first, so the speed isn't cut off.
                bookLeft.layoutPriority(1)
                rangeLeft.frame(maxWidth: .infinity, alignment: .trailing)
            }
            VStack(spacing: 4) {
                HStack {
                    elapsed
                    Spacer()
                    rangeLeft
                }
                bookLeft
            }
        }
        .lineLimit(1)
        .font(.subheadline.monospacedDigit())
        .foregroundStyle(.secondary)
    }

    /// "8h 37m left", with the speed behind it when that changes the number.
    private func bookLeft(in data: PlayerData, at position: TimeInterval) -> String {
        let speed = data.settings.playbackSpeed
        let left = data.settings.listeningTime(for: data.book.duration - position)
        return "\(left.lengthText) left" + (speed == 1 ? "" : " (\(speed.speedText))")
    }
}

private struct PlaybackControls: View {
    let isPlaying: Bool
    let skipInterval: Int
    let hasChapters: Bool
    let hasNextChapter: Bool
    let onToggle: () -> Void
    let onSkip: (SkipDirection) async -> Void
    let onSkipChapter: (SkipDirection) async -> Void

    // Grow with the chapter buttons' font, so the row keeps its proportions.
    @ScaledMetric(relativeTo: .title2) private var skipSize: CGFloat = 32
    @ScaledMetric(relativeTo: .title2) private var playSize: CGFloat = 72

    var body: some View {
        HStack(spacing: 0) {
            if hasChapters {
                button("Previous Chapter") { await onSkipChapter(.back) } icon: {
                    Image(systemName: "backward.end.fill").font(.title2)
                }
            }
            button("Back \(skipInterval) Seconds") { await onSkip(.back) } icon: {
                skipIcon(ring: "gobackward", arrows: "chevron.left.2")
            }

            Button(action: onToggle) {
                Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: playSize))
                    .contentTransition(.symbolEffect(.replace))
            }
            .keyboardShortcut(.space, modifiers: [])
            .accessibilityLabel(isPlaying ? "Pause" : "Play")

            button("Forward \(skipInterval) Seconds") { await onSkip(.forward) } icon: {
                skipIcon(ring: "goforward", arrows: "chevron.right.2")
            }
            if hasChapters {
                button("Next Chapter") { await onSkipChapter(.forward) } icon: {
                    Image(systemName: "forward.end.fill").font(.title2)
                }
                .disabled(!hasNextChapter)
                .opacity(hasNextChapter ? 1 : 0.3)
            }
        }
        .frame(maxWidth: hasChapters ? 360 : 260)
        .buttonStyle(.borderless)
        // The accent color is for your place in the book, not for every button.
        .foregroundStyle(Color.primary)
        .animation(.default, value: isPlaying)
        .animation(.default, value: hasNextChapter)
    }

    private func button(
        _ label: String,
        action: @escaping () async -> Void,
        @ViewBuilder icon: () -> some View
    ) -> some View {
        Button {
            Task { await action() }
        } label: {
            icon()
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(.rect)
        }
        .accessibilityLabel(label)
    }

    /// The ring looks empty on its own.
    private func skipIcon(ring: String, arrows: String) -> some View {
        Image(systemName: ring)
            .font(.system(size: skipSize))
            .overlay {
                Image(systemName: arrows)
                    .font(.system(size: skipSize * 0.31, weight: .bold))
                    // The ring sits a little low, to leave room for its arrowhead.
                    .offset(y: skipSize * 0.047)
            }
    }
}
