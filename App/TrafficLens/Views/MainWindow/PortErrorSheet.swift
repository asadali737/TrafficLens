//
//  PortErrorSheet.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI

/// Sheet shown when the proxy fails to start, letting the user pick another port.
struct PortErrorSheet: View {
    /// Shared app model supplying the error and proxy start action.
    @Environment(AppModel.self) private var model
    /// Action that closes the sheet.
    @Environment(\.dismiss) private var dismiss
    /// Port number entered by the user.
    @State private var portText = ""

    /// The view's content.
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Proxy Could Not Start")
                .font(.headline)
            Text(model.proxyError ?? "Unknown error")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("Port:")
                TextField("Port", text: $portText)
                    .frame(width: 80)
            }
            HStack {
                Spacer()
                Button("Cancel") {
                    dismiss()
                }
                Button("Start") {
                    guard let port = Int(portText), (1...65535).contains(port) else { return }
                    Task {
                        await model.startProxy(port: port)
                        if model.isProxyRunning {
                            dismiss()
                        }
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 380)
        .onAppear {
            portText = String(model.listenPort)
        }
    }
}
