import SwiftUI
import FlowStore

struct SourceListView: View {
    @Environment(AppModel.self) private var model

    private var selectionBinding: Binding<SourceSelection?> {
        Binding(
            get: { model.sourceSelection },
            set: { newValue in
                let selection = newValue ?? .all
                guard model.sourceSelection != selection else { return }
                // The List calls this setter while SwiftUI is updating views.
                // Defer the model mutation so its observable updates happen
                // outside the view update pass.
                DispatchQueue.main.async {
                    model.sourceSelection = selection
                }
            }
        )
    }

    var body: some View {
        List(selection: selectionBinding) {
            Section {
                Label("All Flows", systemImage: "tray.full")
                    .badge(model.flowCount)
                    .tag(SourceSelection.all)
            }
            Section("Pinned") {
                Label("Pinned", systemImage: "pin")
                    .badge(model.pinnedCount)
                    .tag(SourceSelection.pinned)
            }
            Section("Saved API") {
                Label("Saved API", systemImage: "square.and.arrow.down")
                    .badge(model.savedCalls.count)
                    .tag(SourceSelection.savedAll)
            }
            Section("Apps") {
                ForEach(model.appGroups) { group in
                    Label(group.name, systemImage: "app")
                        .badge(group.count)
                        .tag(SourceSelection.app(group.name))
                }
            }
            Section("Domains") {
                ForEach(model.domainGroups) { group in
                    Label(group.name, systemImage: "globe")
                        .badge(group.count)
                        .tag(SourceSelection.domain(group.name))
                }
            }
        }
        .listStyle(.sidebar)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
