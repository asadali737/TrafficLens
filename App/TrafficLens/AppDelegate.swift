//
//  AppDelegate.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import AppKit

/// Application delegate that intercepts quit requests to confirm with the user.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Asks the user to confirm quitting when the preference is enabled.
    /// - Parameter sender: Application requesting termination.
    /// - Returns: `.terminateNow` when quitting is allowed, otherwise `.terminateCancel`.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // Test hosts must exit without a modal prompt.
        let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || ProcessInfo.processInfo.environment["XCTestBundlePath"] != nil
        guard !isRunningTests, AppPreferences.confirmQuit else { return .terminateNow }

        let alert = NSAlert()
        alert.messageText = "Quit TrafficLens?"
        alert.informativeText = "Traffic will no longer be recorded and the system proxy will be turned off."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Cancel")
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Do not show this again"
        let response = alert.runModal()
        if alert.suppressionButton?.state == .on {
            AppPreferences.confirmQuit = false
        }
        return response == .alertFirstButtonReturn ? .terminateNow : .terminateCancel
    }
}
