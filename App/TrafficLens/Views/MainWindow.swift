import SwiftUI

struct MainWindow: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 0) {
            if model.showSidebar {
                HSplitView {
                    SourceListView()
                        .frame(minWidth: 170, idealWidth: 210, maxWidth: 320, maxHeight: .infinity)
                    FlowListPane()
                        .frame(minWidth: 420, maxHeight: .infinity)
                    InspectorView()
                        .frame(minWidth: 360, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HSplitView {
                    FlowListPane()
                        .frame(minWidth: 420, maxHeight: .infinity)
                    InspectorView()
                        .frame(minWidth: 360, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            StatusBar()
        }
        .frame(minWidth: 1000, maxWidth: .infinity, minHeight: 600, maxHeight: .infinity)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    model.toggleRecording()
                } label: {
                    Label(
                        model.isRecording ? "Pause" : "Record",
                        systemImage: model.isRecording ? "pause.circle" : "record.circle"
                    )
                }
                .help(model.isRecording ? "Pause recording (traffic still forwards)" : "Resume recording")

                Button {
                    model.clearFlows()
                } label: {
                    Label("Clear", systemImage: "trash")
                }
                .help("Clear all flows")
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    Task { await model.toggleSystemProxy() }
                } label: {
                    Label(
                        model.isSystemProxyOn ? "System Proxy On" : "System Proxy Off",
                        systemImage: model.isSystemProxyOn ? "network" : "network.slash"
                    )
                }
                .help(model.isSystemProxyOn ? "Turn off the macOS HTTP and HTTPS proxy" : "Turn on the macOS HTTP and HTTPS proxy")

                Button {
                    openWindow(id: "sslProxying")
                } label: {
                    Label("SSL Proxying", systemImage: "lock.shield")
                }
                .help("SSL Proxying rules (⌘⌥P)")

                Button {
                    openWindow(id: "certificate")
                } label: {
                    Label(
                        model.certificateStatus.title,
                        systemImage: model.certificateStatus == .trusted ? "checkmark.shield" : "exclamationmark.shield"
                    )
                }
                .help("Certificate status: \(model.certificateStatus.title)")

                Button {
                    model.showSidebar.toggle()
                } label: {
                    Label("Sidebar", systemImage: "sidebar.left")
                }
                .help("Toggle sidebar")

                Button {
                    model.inspectorLayout = model.inspectorLayout == .horizontal ? .vertical : .horizontal
                } label: {
                    Label("Layout", systemImage: model.inspectorLayout.symbol)
                }
                .help("Toggle inspector layout")

                Button {
                    if let id = model.selectedFlow?.id {
                        openWindow(id: "inspector", value: id)
                    }
                } label: {
                    Label("Open Inspector", systemImage: "rectangle.expand.vertical")
                }
                .disabled(model.selectedFlow == nil)
                .help("Open inspector in a new window")
            }
        }
        .sheet(isPresented: $model.showPortError) {
            PortErrorSheet()
                .environmentObject(model)
        }
        .onChange(of: model.editRepeatRequestID) { _, newValue in
            if let id = newValue {
                openWindow(id: "editRepeat", value: id)
                model.editRepeatRequestID = nil
            }
        }
        .onChange(of: model.rulesWindowRequest) { _, _ in
            openWindow(id: "rules")
        }
    }
}

struct FlowListPane: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            FilterBar()
            Divider()
            ZStack {
                FlowTableView(model: model)
                if model.visibleCount == 0 {
                    VStack(spacing: 6) {
                        Image(systemName: "arrow.left.arrow.right.circle")
                            .font(.system(size: 28))
                            .foregroundStyle(.secondary)
                        Text(model.flowCount == 0 ? "No flows yet" : "No flows match the filter")
                            .font(.headline)
                        Text(model.flowCount == 0
                             ? "Send traffic through \(model.listenAddress) to see it here."
                             : "Adjust the search or filter.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(20)
                    .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
