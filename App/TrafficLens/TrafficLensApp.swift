import SwiftUI
import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let alert = NSAlert()
        alert.messageText = "Quit TrafficLens?"
        alert.informativeText = "Traffic will no longer be recorded and the system proxy will be turned off."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn ? .terminateNow : .terminateCancel
    }
}

@main
struct TrafficLensApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            MainWindow()
                .environmentObject(model)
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
                .environmentObject(model)
        }

        WindowGroup(id: "editRepeat", for: Int.self) { $flowID in
            EditRepeatWindow(flowID: flowID)
                .environmentObject(model)
        }

        Window("Certificate", id: "certificate") {
            CertificateWindow()
                .environmentObject(model)
        }
        .defaultSize(width: 680, height: 580)

        Window("SSL Proxying", id: "sslProxying") {
            SSLProxyingWindow()
                .environmentObject(model)
        }
        .defaultSize(width: 620, height: 500)

        Window("Simulators", id: "simulators") {
            SimulatorWindow()
                .environmentObject(model)
        }
        .defaultSize(width: 760, height: 680)

        Window("Map Local", id: "rules") {
            RulesWindow()
                .environmentObject(model)
        }
        .defaultSize(width: 980, height: 680)
    }
}

struct TrafficLensCommands: Commands {
    @ObservedObject var model: AppModel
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
        }
    }
}
