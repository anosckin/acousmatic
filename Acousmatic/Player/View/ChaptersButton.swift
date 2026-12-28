import SwiftUI

/// Opens the chapter list. Used in the toolbar and for the chapter's name.
struct ChaptersButton<Label: View>: View {
    let book: Book
    let current: Chapter?
    let onPick: (Chapter) async -> Void
    @ViewBuilder let label: Label

    @State private var isPicking = false

    var body: some View {
        Button {
            isPicking = true
        } label: {
            label
        }
        .sheetOrPopover(isPresented: $isPicking) {
            ChapterListView(book: book, current: current) { chapter in
                isPicking = false
                Task { await onPick(chapter) }
            }
        }
    }
}
