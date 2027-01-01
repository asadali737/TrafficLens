//
//  SimulatorResult.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation

/// Outcome of a Simulator certificate install or reboot, shown per device.
enum SimulatorResult: Equatable {
    /// The certificate was installed on the device.
    case installed
    /// The device was rebooted.
    case rebooted
    /// The operation failed with the given reason.
    case failed(String)

    /// Whether the operation succeeded.
    var isSuccess: Bool {
        switch self {
        case .installed, .rebooted: return true
        case .failed: return false
        }
    }

    /// Short text shown for the outcome, or the failure reason.
    var message: String {
        switch self {
        case .installed: return "Installed"
        case .rebooted: return "Rebooted"
        case .failed(let reason): return reason
        }
    }
}
