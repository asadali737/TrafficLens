import SwiftUI

struct MainWindow: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @State private var inspectorHeight: CGFloat = 260
    @State private var dragStartHeight: CGFloat?

    var body: some View {
        VStack(spacing: 0) {
            MainToolbar()
            Divider()
            GeometryReader { geo in
                let maxInspectorHeight = max(180, geo.size.height - 205)
                let height = min(max(inspectorHeight, 180), maxInspectorHeight)
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        if model.showSidebar {
                            SourceListView()
                                .frame(width: 220)
                            Divider()
                        }
                        FlowListPane()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    InspectorDivider()
                        .gesture(
                            DragGesture(minimumDistance: 1)
                                .onChanged { value in
                                    if dragStartHeight == nil { dragStartHeight = height }
                                    let proposed = (dragStartHeight ?? height) - value.translation.height
                                    inspectorHeight = min(max(proposed, 180), maxInspectorHeight)
                                }
                                .onEnded { _ in
                                    dragStartHeight = nil
                                }
                        )
                    InspectorView()
                        .frame(height: height)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            StatusBar()
        }
        .frame(minWidth: 1000, maxWidth: .infinity, minHeight: 600, maxHeight: .infinity)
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

struct MainToolbar: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        HStack(spacing: 6) {
            ToolbarButton(
                title: model.isRecording ? "Pause" : (model.keychainAccessRequired ? "Start Recording" : "Record"),
                systemImage: model.isRecording ? "pause.circle" : "record.circle",
                width: model.keychainAccessRequired && !model.isRecording ? 124 : 84,
                help: model.isRecording
                    ? "Pause recording (traffic still forwards)"
                    : (model.keychainAccessRequired ? "Grant keychain access and start recording" : "Resume recording")
            ) {
                model.toggleRecording()
            }

            ToolbarButton(title: "Clear", systemImage: "trash", width: 72, help: "Clear all flows") {
                model.clearFlows()
            }

            Spacer(minLength: 12)

            ToolbarButton(
                title: model.isSystemProxyOn ? "System Proxy On" : "System Proxy Off",
                systemImage: model.isSystemProxyOn ? "network" : "network.slash",
                width: 132,
                isActive: model.isSystemProxyOn,
                help: model.isSystemProxyOn ? "Turn off the macOS HTTP and HTTPS proxy" : "Turn on the macOS HTTP and HTTPS proxy"
            ) {
                Task { await model.toggleSystemProxy() }
            }

            ToolbarButton(title: "SSL Proxying", systemImage: "lock.shield", width: 112, help: "SSL Proxying rules (⌘⌥P)") {
                openWindow(id: "sslProxying")
            }

            ToolbarButton(
                title: model.certificateStatus.title,
                systemImage: model.certificateStatus == .trusted ? "checkmark.shield" : "exclamationmark.shield",
                width: 160,
                isActive: model.certificateStatus == .trusted,
                help: "Certificate status: \(model.certificateStatus.title)"
            ) {
                openWindow(id: "certificate")
            }

            ToolbarButton(
                title: "Sidebar",
                systemImage: "sidebar.left",
                width: 84,
                isActive: model.showSidebar,
                help: "Toggle sidebar"
            ) {
                model.showSidebar.toggle()
            }

            ToolbarButton(
                title: "Layout",
                systemImage: model.inspectorLayout.symbol,
                width: 80,
                help: "Toggle inspector layout"
            ) {
                model.inspectorLayout = model.inspectorLayout == .horizontal ? .vertical : .horizontal
            }

            ToolbarButton(
                title: "Inspector",
                systemImage: "rectangle.expand.vertical",
                width: 92,
                help: "Open inspector in a new window"
            ) {
                if let id = model.selectedFlow?.id {
                    openWindow(id: "inspector", value: id)
                }
            }
            .disabled(model.selectedFlow == nil)
        }
        .padding(.horizontal, 10)
        .frame(height: 40)
        .background(.bar)
    }
}

struct ToolbarButton: View {
    let title: String
    let systemImage: String
    let width: CGFloat
    var isActive: Bool = false
    let help: String
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .medium))
                Text(title)
                    .font(.system(size: 12))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(width: width, height: 28)
            .background(isActive ? Color.accentColor.opacity(0.18) : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

struct InspectorDivider: View {
    @State private var isHovering = false

    var body: some View {
        ZStack {
            Rectangle()
                .fill(Color(nsColor: .separatorColor))
                .frame(height: 1)
        }
        .frame(height: 5)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onHover { hovering in
            guard hovering != isHovering else { return }
            isHovering = hovering
            if hovering {
                NSCursor.resizeUpDown.push()
            } else {
                NSCursor.pop()
            }
        }
    }
}

struct FlowListPane: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            if model.keychainAccessRequired {
                KeychainAccessBanner()
                Divider()
            }
            FilterBar()
            Divider()
            if model.sourceSelection == .savedAll {
                SavedAPICallsView()
            } else {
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
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct KeychainAccessBanner: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.trianglebadge.exclamationmark")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Keychain access required")
                    .font(.callout.weight(.semibold))
                Text(model.keychainMessage ?? "Start recording to grant access to the TrafficLens root certificate key.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            Button("Start Recording") {
                model.startRecordingWithKeychainAccess()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.12))
    }
}

struct SavedAPICallsView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Group {
            if model.savedCalls.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "square.and.arrow.down")
                        .font(.system(size: 28))
                        .foregroundStyle(.secondary)
                    Text("No saved API calls")
                        .font(.headline)
                    Text("Right-click a flow and choose Save Request/Response to keep a copy here.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Table(model.savedCalls, selection: $model.selectedSavedCallID) {
                    TableColumn("Saved") { call in
                        Text(Formatters.dateTime(call.savedAt))
                            .lineLimit(1)
                    }
                    .width(min: 120, ideal: 150)
                    TableColumn("Method") { call in
                        Text(call.flow.request.method)
                            .lineLimit(1)
                    }
                    .width(min: 50, ideal: 64)
                    TableColumn("URL") { call in
                        Text(call.flow.request.url)
                            .lineLimit(1)
                            .help(call.flow.request.url)
                    }
                    TableColumn("Status") { call in
                        Text(Formatters.status(call.flow))
                            .lineLimit(1)
                    }
                    .width(min: 44, ideal: 56)
                    TableColumn("Client") { call in
                        Text(call.flow.clientApp)
                            .lineLimit(1)
                    }
                    .width(min: 60, ideal: 100)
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
