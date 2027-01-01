//
//  MainToolbar.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import CertificateKit

/// Toolbar with recording, clearing, proxy, certificate, and layout controls.
struct MainToolbar: View {
    /// Shared app model supplying the toolbar state and actions.
    @Environment(AppModel.self) private var model
    /// Action used to open the auxiliary windows.
    @Environment(\.openWindow) private var openWindow

    /// The view's content.
    var body: some View {
        HStack(spacing: 6) {
            ToolbarButton(
                title: model.isRecording ? "Pause" : (model.keychainAccessRequired ? "Start Recording" : "Record"),
                systemImage: model.isRecording ? "pause.circle" : "record.circle",
                help: model.isRecording
                    ? "Pause recording (traffic still forwards)"
                    : (model.keychainAccessRequired ? "Grant keychain access and start recording" : "Resume recording")
            ) {
                model.toggleRecording()
            }

            ToolbarButton(title: "Clear", systemImage: "trash", help: "Clear all flows") {
                model.clearFlows()
            }

            Spacer(minLength: 12)

            ToolbarButton(
                title: model.isSystemProxyOn ? "System Proxy On" : "System Proxy Off",
                systemImage: model.isSystemProxyOn ? "network" : "network.slash",
                isActive: model.isSystemProxyOn,
                help: model.isSystemProxyOn ? "Turn off the macOS HTTP and HTTPS proxy" : "Turn on the macOS HTTP and HTTPS proxy"
            ) {
                Task { await model.toggleSystemProxy() }
            }

            ToolbarButton(title: "SSL Proxying", systemImage: "lock.shield", help: "SSL Proxying rules (⌘⌥P)") {
                openWindow(id: "sslProxying")
            }

            ToolbarButton(
                title: model.certificateStatus.title,
                systemImage: model.certificateStatus == .trusted ? "checkmark.shield" : "exclamationmark.shield",
                isActive: model.certificateStatus == .trusted,
                help: "Certificate status: \(model.certificateStatus.title)"
            ) {
                openWindow(id: "certificate")
            }

            ToolbarButton(
                title: "Sidebar",
                systemImage: "sidebar.left",
                isActive: model.showSidebar,
                help: "Toggle sidebar"
            ) {
                model.showSidebar.toggle()
            }

            ToolbarButton(
                title: "Layout",
                systemImage: model.inspectorLayout.symbol,
                help: "Toggle inspector layout"
            ) {
                model.inspectorLayout = model.inspectorLayout == .horizontal ? .vertical : .horizontal
            }

            ToolbarButton(
                title: "Inspector",
                systemImage: "rectangle.expand.vertical",
                help: "Open inspector in a new window"
            ) {
                if let id = model.selectedFlow?.id {
                    openWindow(id: "inspector", value: id)
                }
            }
            .disabled(model.selectedFlow == nil)
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 40)
        .background(.bar)
    }
}
