import SwiftUI

struct SavedAPICallsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Group {
            if model.savedCalls.isEmpty {
                ContentUnavailableView(
                    "No Saved API Calls",
                    systemImage: "square.and.arrow.down",
                    description: Text("Right-click a flow and choose Save Request/Response to keep a copy here.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Table(model.savedCalls, selection: $model.selectedSavedCallID) {
                    TableColumn("ID") { call in
                        Text("\(call.flow.id)")
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    .width(min: 36, ideal: 44)
                    TableColumn("URL") { call in
                        Text(call.flow.request.url)
                            .lineLimit(1)
                            .help(call.flow.request.url)
                    }
                    TableColumn("Method") { call in
                        Text(call.flow.request.method)
                            .lineLimit(1)
                    }
                    .width(min: 50, ideal: 64)
                    TableColumn("Status") { call in
                        Text(Formatters.status(call.flow))
                            .lineLimit(1)
                    }
                    .width(min: 44, ideal: 56)
                    TableColumn("Saved") { call in
                        Text(Formatters.dateTime(call.savedAt))
                            .lineLimit(1)
                    }
                    .width(min: 120, ideal: 150)
                }
                .contextMenu(forSelectionType: UUID.self) { selection in
                    if let id = selection.first {
                        Button("Reveal in Finder") {
                            model.revealSavedCallInFinder(id: id)
                        }
                        Button("Delete", role: .destructive) {
                            model.deleteSavedCall(id: id)
                        }
                    }
                } primaryAction: { selection in
                    if let id = selection.first {
                        model.selectedSavedCallID = id
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
