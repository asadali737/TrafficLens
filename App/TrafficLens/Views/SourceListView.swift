import SwiftUI
import FlowStore

struct SourceListView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        List(selection: $model.selectedSource) {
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
