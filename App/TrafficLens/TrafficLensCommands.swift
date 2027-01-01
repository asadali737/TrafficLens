//
//  TrafficLensCommands.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import AppKit

struct TrafficLensCommands: Commands {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandMenu("Session") {
            Button(model.isRecording ? "Pause Recording" : (model.keychainAccessRequired ? "Start Recording" : "Resume Recording")) {
                model.toggleRecording()
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])

            Button("Clear Flows") {
                model.clearFlows()
            }
            .keyboardShortcut("k", modifiers: [.command])
        }

        CommandMenu("View") {
            Button("Toggle Sidebar") {
                model.showSidebar.toggle()
            }
            .keyboardShortcut("s", modifiers: [.command, .control])

            Button("Toggle Inspector Layout") {
                model.inspectorLayout = model.inspectorLayout == .horizontal ? .vertical : .horizontal
            }
            .keyboardShortcut("l", modifiers: [.command, .option])
        }

        CommandMenu("Certificate") {
            Button("Install Certificate on this Mac…") {
                openWindow(id: "certificate")
            }

            Menu("Install Certificate on iOS") {
                Button("Simulators") {
                    openWindow(id: "simulators")
                }
            }

            Divider()

            Button("Reset all Certificates") {
                Task { await model.resetCertificates() }
            }
        }

        CommandMenu("Tools") {
            Button("Edit and Repeat…") {
                model.requestEditRepeat(flowID: model.selectedFlow?.id)
            }
            .keyboardShortcut(.return, modifiers: [.command, .option])

            Button("Map Local…") {
                model.requestMapLocal(flowID: nil)
                openWindow(id: "rules")
            }
            .keyboardShortcut("m", modifiers: [.command, .option])

            Divider()

            Button("SSL Proxying…") {
                openWindow(id: "sslProxying")
            }
            .keyboardShortcut("p", modifiers: [.command, .option])

            Divider()

            Button("Reset User Options") {
                AppPreferences.reset()
            }
        }
    }
}
