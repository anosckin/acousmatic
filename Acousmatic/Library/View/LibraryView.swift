import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    let showsContinueBar: Bool

    @Environment(Router.self) private var router
    @State private var viewModel = LibraryViewModel()
    @State private var isPickingFile = false
    @State private var isShowingSettings = false

    var body: some View {
        @Bindable var viewModel = viewModel

        Group {
            switch viewModel.viewState {
            case .idle, .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .loaded:
                if viewModel.isEmpty {
                    ContentUnavailableView(
                        "No Audiobooks Yet",
                        systemImage: "books.vertical",
                        description: Text("Use the + button to add an m4b file.")
                    )
                } else {
                    bookList
                }
            case let .error(error):
                ErrorStateView(error: error)
            }
        }
        .animation(.default, value: [viewModel.unfinishedBooks, viewModel.finishedBooks].map { $0.map(\.id) })
        .navigationTitle("Library")
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    isShowingSettings = true
                } label: {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel("Settings")

                if viewModel.isImporting {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("Adding Audiobook")
                } else {
                    Button {
                        isPickingFile = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add Audiobook")
                }
            }
            .flat()
        }
        .fileImporter(
            isPresented: $isPickingFile,
            // Movies too, because a downloaded m4b can end up named .m4b.mp4.
            allowedContentTypes: [UTType(filenameExtension: "m4b") ?? .audio, .mpeg4Movie],
            onCompletion: importBook
        )
        .sheet(isPresented: $isShowingSettings) {
            SettingsView()
        }
        .errorAlert($viewModel.alertError)
        .task { await viewModel.setup() }
    }

    private var bookList: some View {
        @Bindable var router = router

        return List(selection: $router.destination) {
            ForEach(viewModel.unfinishedBooks, content: row)
            if !viewModel.finishedBooks.isEmpty {
                Section("Finished") {
                    ForEach(viewModel.finishedBooks, content: row)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if showsContinueBar, let book = viewModel.bookToContinue {
                ContinueBar(book: book, viewModel: viewModel) {
                    router.destination = .book(id: book.id)
                }
                .id(book.id)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.default, value: viewModel.bookToContinue?.id)
    }

    private func row(_ book: Book) -> some View {
        NavigationLink(value: Router.Destination.book(id: book.id)) {
            BookRow(book: book)
        }
        .swipeActions(edge: .leading) {
            finishedButton(book)
                .tint(.gray)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            deleteButton(book)
        }
        .contextMenu {
            finishedButton(book)
            deleteButton(book)
        }
    }

    private func finishedButton(_ book: Book) -> some View {
        Button {
            Task { await viewModel.setFinished(!book.isFinished, book) }
        } label: {
            if book.isFinished {
                Label("Mark as Unfinished", systemImage: "arrow.uturn.backward")
            } else {
                Label("Mark as Finished", systemImage: "checkmark")
            }
        }
    }

    private func deleteButton(_ book: Book) -> some View {
        Button(role: .destructive) {
            Task { await viewModel.delete(book) }
        } label: {
            Label("Delete", systemImage: "trash")
        }
    }

    private func importBook(_ selection: Result<URL, Error>) {
        guard let url = viewModel.startImport(selection) else { return }
        Task { await viewModel.importBook(url) }
    }
}

private struct BookRow: View {
    let book: Book

    var body: some View {
        HStack(spacing: 12) {
            CoverView(bookId: book.id, size: .thumbnail)
                .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 2) {
                Text(book.title)
                    .lineLimit(2)
                if let author = book.author {
                    Text(author)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }
}
