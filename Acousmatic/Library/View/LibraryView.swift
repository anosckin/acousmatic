import SwiftUI

struct LibraryView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView(
                "No Audiobooks Yet",
                systemImage: "books.vertical",
                description: Text("Books you add will show up here.")
            )
            .navigationTitle("Library")
        }
    }
}

#Preview {
    LibraryView()
}
