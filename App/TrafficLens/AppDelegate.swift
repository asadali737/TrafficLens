//
//  AppDelegate.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard AppPreferences.confirmQuit else { return .terminateNow }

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
