import SwiftUI
import FlowStore

struct SourceListView: View {
    @EnvironmentObject var model: AppModel

    private var selectionBinding: Binding<SourceSelection?> {
        Binding(
            get: { model.sourceSelection },
            set: { model.sourceSelection = $0 ?? .all }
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
