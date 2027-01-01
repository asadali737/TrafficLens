//
//  TrafficLensApp.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import AppKit

/// SwiftUI entry point that declares the app's windows and commands.
@main
struct TrafficLensApp: App {
    /// AppKit delegate that handles quit confirmation.
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    /// Root model shared with every window.
    @State private var model = AppModel()

    /// The app's scenes, including the main window and tool windows.
    var body: some Scene {
        WindowGroup {
            MainWindow()
                .environment(model)
                .task {
                    // Hosted unit tests must not start the proxy or shell out to networksetup.
                    guard ProcessInfo.processInfo.environment["XCTestBundlePath"] == nil else { return }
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
