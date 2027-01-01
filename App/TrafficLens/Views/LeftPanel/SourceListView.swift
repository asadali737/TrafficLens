//
//  SourceListView.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import FlowStore

/// Sidebar listing all flows, pinned hosts, saved calls, apps, and domains.
struct SourceListView: View {
    /// Shared app model supplying the sidebar groups and selection.
    @Environment(AppModel.self) private var model

    /// Two-way binding for the list selection that defers model updates until
    /// after the current view update pass.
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

    /// Flow counts by host, so pinned rows do not rescan `domainGroups`.
    private var domainCounts: [String: Int] {
        Dictionary(model.domainGroups.map { ($0.name, $0.count) }, uniquingKeysWith: { first, _ in first })
    }

    /// Pinned hosts, live ones first. Hosts without live flows stay listed so
    /// they can still be unpinned.
    private var pinnedHosts: [String] {
        let counts = domainCounts
        return model.pinnedDomains.sorted { lhs, rhs in
            let lhsLive = counts[lhs] != nil
            let rhsLive = counts[rhs] != nil
            if lhsLive != rhsLive { return lhsLive }
            return lhs.localizedCaseInsensitiveCompare(rhs) == .orderedAscending
        }
    }

    /// The view's content.
    var body: some View {
        List(selection: selectionBinding) {
            Section {
                Label("All Flows", systemImage: "tray.full")
                    .badge(model.flowCount)
                    .tag(SourceSelection.all)
            }
            Section("Pinned") {
                ForEach(pinnedHosts, id: \.self) { host in
                    domainRow(host, count: domainCounts[host], isPinned: true)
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

    /// Builds a host row with its flow count, pin toggle, and context menu.
    /// - Parameters:
    ///   - host: Host name shown in the row.
    ///   - count: Number of flows for the host, when known.
    ///   - isPinned: Whether the host is currently pinned.
    /// - Returns: The row view.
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
            .help(pinTitle(for: host, isPinned: isPinned))
            .accessibilityLabel(pinTitle(for: host, isPinned: isPinned))
        }
        .tag(SourceSelection.domain(host))
        .contextMenu {
            Button(pinTitle(for: host, isPinned: isPinned)) {
                model.toggleDomainPin(host)
            }
            Divider()
            Button(sslProxyingTitle(for: host)) {
                model.toggleSSLProxying(for: host)
            }
        }
    }

    /// Label for the pin control, reflecting the host's current pin state.
    /// - Parameters:
    ///   - host: Host name the control applies to.
    ///   - isPinned: Whether the host is currently pinned.
    /// - Returns: `Unpin <host>` when pinned, otherwise `Pin <host>`.
    private func pinTitle(for host: String, isPinned: Bool) -> String {
        isPinned ? "Unpin \(host)" : "Pin \(host)"
    }

    /// Label for the SSL proxying menu item, reflecting the host's current state.
    /// - Parameter host: Host name the item applies to.
    /// - Returns: `Disable SSL Proxying` when enabled, otherwise `Enable SSL Proxying`.
    private func sslProxyingTitle(for host: String) -> String {
        model.isSSLProxyingEnabled(for: host) ? "Disable SSL Proxying" : "Enable SSL Proxying"
    }
}
