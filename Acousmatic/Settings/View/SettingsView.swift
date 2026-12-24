import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel = SettingsViewModel()

    var body: some View {
        @Bindable var viewModel = viewModel

        NavigationStack {
            Group {
                switch viewModel.viewState {
                case .idle, .loading:
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                case let .loaded(settings):
                    form(settings)
                case let .error(error):
                    ErrorStateView(error: error)
                }
            }
            .navigationTitle("Settings")
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                    .flat()
                }
        }
        .frame(minWidth: 320, idealWidth: 360, minHeight: 200)
        .flatPresentation()
        .errorAlert($viewModel.alertError)
        .task { await viewModel.setup() }
    }

    private func form(_ settings: Settings) -> some View {
        Form {
            Section {
                ValuePicker(
                    title: "Skip Length",
                    value: Double(settings.skipInterval),
                    range: Settings.skipRange,
                    step: Settings.skipStep,
                    mark: Double(Settings.default.skipInterval),
                    presets: Settings.quickSkips,
                    valueText: { "\(Int($0)) seconds" },
                    presetText: { "\(Int($0))" },
                    onPick: { await viewModel.setSkipInterval(Int($0)) }
                )
                .padding(.vertical, 8)
            } footer: {
                Text("How far the back and forward buttons jump, in every book.")
            }
            Section {
                Picker("Book Order", selection: Binding {
                    settings.bookOrder
                } set: { order in
                    Task { await viewModel.setBookOrder(order) }
                }) {
                    Text("Recent").tag(BookOrder.recent)
                    Text("Title").tag(BookOrder.title)
                }
                #if os(iOS)
                    .labeledContentStyle(ValueRowStyle())
                    // The menu button brings its own space, which makes the row too tall.
                    .padding(.vertical, -6)
                #endif
            } footer: {
                Text("Recent puts the book you last played or added at the top.")
            }
        }
        .formStyle(.grouped)
    }
}
