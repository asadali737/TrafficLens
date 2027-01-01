//
//  AppPreferences.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation

/// User options that can be reset from the app menu.
enum AppPreferences {
    /// User defaults key storing the quit confirmation preference.
    private static let confirmQuitKey = "confirmQuit"

    /// Whether quitting asks for confirmation. Defaults to `true`.
    static var confirmQuit: Bool {
        get {
            UserDefaults.standard.object(forKey: confirmQuitKey) as? Bool ?? true
        }
        set {
            UserDefaults.standard.set(newValue, forKey: confirmQuitKey)
        }
    }

    /// Restores every preference to its default value.
    static func reset() {
        UserDefaults.standard.removeObject(forKey: confirmQuitKey)
    }
}
