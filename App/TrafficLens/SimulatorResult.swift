//
//  SimulatorResult.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation

/// Outcome of a Simulator certificate install or reboot, shown per device.
enum SimulatorResult: Equatable {
    case installed
    case rebooted
    case failed(String)

    var isSuccess: Bool {
        switch self {
        case .installed, .rebooted: return true
        case .failed: return false
        }
    }

    var message: String {
        switch self {
        case .installed: return "Installed"
        case .rebooted: return "Rebooted"
        case .failed(let reason): return reason
        }
    }
}
