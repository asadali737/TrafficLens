//
//  TrafficLensApp.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import AppKit

@main
struct TrafficLensApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            MainWindow()
                .environment(model)
                .task {
                    await model.start()
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    model.shutdown()
                }
        }
        .commands {
            TrafficLensCommands(model: model)
        }

        WindowGroup(id: "inspector", for: Int.self) { $flowID in
            InspectorWindow(flowID: flowID)
                .environment(model)
        }

        WindowGroup(id: "editRepeat", for: Int.self) { $flowID in
            EditRepeatWindow(flowID: flowID)
                .environment(model)
        }

        Window("Certificate", id: "certificate") {
            CertificateWindow()
                .environment(model)
        }
        .defaultSize(width: 680, height: 580)

        Window("SSL Proxying", id: "sslProxying") {
            SSLProxyingWindow()
                .environment(model)
        }
        .defaultSize(width: 620, height: 500)

        Window("Simulators", id: "simulators") {
            SimulatorWindow()
                .environment(model)
        }
        .defaultSize(width: 760, height: 680)

        Window("Map Local", id: "rules") {
            RulesWindow()
                .environment(model)
        }
        .defaultSize(width: 980, height: 680)
    }
}
