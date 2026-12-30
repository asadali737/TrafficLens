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

    /// Pinned hosts, live ones first. Hosts without live flows stay listed so
    /// they can still be unpinned.
    private var pinnedHosts: [String] {
        let live = Set(model.domainGroups.map(\.name))
        return model.pinnedDomains.sorted { lhs, rhs in
            let lhsLive = live.contains(lhs)
            let rhsLive = live.contains(rhs)
            if lhsLive != rhsLive { return lhsLive }
            return lhs.localizedCaseInsensitiveCompare(rhs) == .orderedAscending
        }
    }

    var body: some View {
        List(selection: selectionBinding) {
            Section {
                Label("All Flows", systemImage: "tray.full")
                    .badge(model.flowCount)
                    .tag(SourceSelection.all)
            }
            Section("Pinned") {
                ForEach(pinnedHosts, id: \.self) { host in
                    domainRow(host, count: model.domainGroups.first { $0.name == host }?.count, isPinned: true)
                }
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
                ForEach(model.domainGroups.filter { !model.isDomainPinned($0.name) }) { group in
                    domainRow(group.name, count: group.count, isPinned: false)
                }
            }
        }
        .listStyle(.sidebar)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func domainRow(_ host: String, count: Int?, isPinned: Bool) -> some View {
        HStack(spacing: 4) {
            Label(host, systemImage: "globe")
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
            if let count {
                Text("\(count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Button {
                model.toggleDomainPin(host)
            } label: {
                Image(systemName: isPinned ? "pin.fill" : "pin")
                    .foregroundStyle(isPinned ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(isPinned ? "Unpin \(host)" : "Pin \(host)")
            .accessibilityLabel(isPinned ? "Unpin \(host)" : "Pin \(host)")
        }
        .tag(SourceSelection.domain(host))
        .contextMenu {
            Button(isPinned ? "Unpin" : "Pin") {
                model.toggleDomainPin(host)
            }
            Divider()
            Button(model.isSSLProxyingEnabled(for: host) ? "Disable SSL Proxying" : "Enable SSL Proxying") {
                if model.isSSLProxyingEnabled(for: host) {
                    model.disableSSLProxying(for: host)
                } else {
                    model.enableSSLProxying(for: host)
                }
            }
        }
    }
}
