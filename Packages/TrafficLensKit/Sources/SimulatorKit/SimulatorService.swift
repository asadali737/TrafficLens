//
//  SimulatorService.swift
//  SimulatorKit
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation

/// A simulator device reported by `xcrun simctl`.
public struct SimulatorDevice: Sendable, Hashable, Identifiable {
    /// Unique device identifier.
    public var udid: String
    /// Display name of the device.
    public var name: String
    /// Current state reported by `simctl`, such as `Booted` or `Shutdown`.
    public var state: String
    /// Human-readable runtime name, such as `iOS 17.0`.
    public var runtime: String
    /// Whether the device is available for use.
    public var isAvailable: Bool

    /// Identifier used by SwiftUI lists.
    public var id: String { udid }

    /// Whether the device is currently booted.
    public var isBooted: Bool { state == "Booted" }
    /// Whether the device is currently shut down.
    public var isShutdown: Bool { state == "Shutdown" }

    /// Creates a device description.
    /// - Parameters:
    ///   - udid: Unique device identifier.
    ///   - name: Display name.
    ///   - state: Current device state.
    ///   - runtime: Human-readable runtime name.
    ///   - isAvailable: Whether the device is available.
    public init(udid: String, name: String, state: String, runtime: String, isAvailable: Bool) {
        self.udid = udid
        self.name = name
        self.state = state
        self.runtime = runtime
        self.isAvailable = isAvailable
    }
}

/// Errors produced while running `simctl` commands.
public enum SimulatorError: Error, LocalizedError, Sendable {
    /// `xcrun` could not be found or executed.
    case xcrunMissing
    /// A `simctl` command exited with a non-zero status.
    case commandFailed(String)
    /// The device list output could not be decoded.
    case invalidJSON(String)
    /// No available simulators were found.
    case noDevices

    /// Localized description of the error.
    public var errorDescription: String? {
        switch self {
        case .xcrunMissing:
            return "xcrun was not found. Install Xcode and choose it under Xcode > Settings > Locations > Command Line Tools."
        case .commandFailed(let detail):
            return detail
        case .invalidJSON(let detail):
            return "Could not read the Simulator list: \(detail)"
        case .noDevices:
            return "No available Simulators were found."
        }
    }
}

/// Runs external commands for the simulator service.
public protocol SimulatorCommandRunning: Sendable {
    /// Runs an executable and collects its output.
    /// - Parameters:
    ///   - executable: Absolute path of the executable.
    ///   - arguments: Arguments passed to the executable.
    /// - Returns: The exit status plus captured standard output and standard error.
    /// - Throws: An error when the process cannot be launched.
    func run(_ executable: String, arguments: [String]) async throws -> (status: Int32, output: String, error: String)
}

/// Command runner that launches a real child process.
public struct ProcessSimulatorCommandRunner: SimulatorCommandRunning {
    /// Creates a process-based runner.
    public init() {}

    /// Runs an executable on a background queue and collects its output.
    /// - Parameters:
    ///   - executable: Absolute path of the executable.
    ///   - arguments: Arguments passed to the executable.
    /// - Returns: The exit status plus captured standard output and standard error.
    /// - Throws: An error when the process cannot be launched.
    public func run(_ executable: String, arguments: [String]) async throws -> (status: Int32, output: String, error: String) {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments
                let outPipe = Pipe()
                let errPipe = Pipe()
                process.standardOutput = outPipe
                process.standardError = errPipe
                do {
                    try process.run()
                    process.waitUntilExit()
                    let output = String(decoding: outPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                    let error = String(decoding: errPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                    continuation.resume(returning: (process.terminationStatus, output, error))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}

/// Wraps `xcrun simctl` for listing, booting and installing the root
/// certificate on iOS Simulators.
public final class SimulatorService: @unchecked Sendable {
    /// Process-wide shared service using the default runner.
    public static let shared = SimulatorService()

    /// Runner used to execute `xcrun` commands.
    private let runner: any SimulatorCommandRunning
    /// Path of the `xcrun` executable.
    private let xcrunPath: String

    /// Creates a simulator service.
    /// - Parameters:
    ///   - runner: Runner used to execute commands.
    ///   - xcrunPath: Path of the `xcrun` executable.
    public init(runner: any SimulatorCommandRunning = ProcessSimulatorCommandRunner(), xcrunPath: String = "/usr/bin/xcrun") {
        self.runner = runner
        self.xcrunPath = xcrunPath
    }

    /// Checks whether `xcrun` exists and responds to `simctl help`.
    /// - Returns: `true` when `xcrun` is usable.
    public func isXcrunAvailable() async -> Bool {
        guard FileManager.default.isExecutableFile(atPath: xcrunPath) else {
            return false
        }
        let result = try? await runner.run(xcrunPath, arguments: ["simctl", "help"])
        return result?.status == 0
    }

    /// Lists every simulator device known to `simctl`.
    /// - Returns: Devices sorted by runtime and then name.
    /// - Throws: A `SimulatorError` when the command fails or its output cannot be decoded.
    public func listDevices() async throws -> [SimulatorDevice] {
        let result = try await runner.run(xcrunPath, arguments: ["simctl", "list", "devices", "--json"])
        guard result.status == 0 else {
            throw SimulatorError.commandFailed(result.error.isEmpty ? result.output : result.error)
        }
        return try Self.parseDevices(result.output)
    }

    /// Decodes the JSON output of `simctl list devices --json`.
    /// - Parameter json: Raw command output.
    /// - Returns: Devices sorted by runtime and then name.
    /// - Throws: A `SimulatorError` when the JSON is not valid.
    public static func parseDevices(_ json: String) throws -> [SimulatorDevice] {
        guard let data = json.data(using: .utf8) else {
            throw SimulatorError.invalidJSON("The output is not UTF-8.")
        }
        let decoded: Payload
        do {
            decoded = try JSONDecoder().decode(Payload.self, from: data)
        } catch {
            throw SimulatorError.invalidJSON(error.localizedDescription)
        }
        var devices: [SimulatorDevice] = []
        for (runtimeKey, entries) in decoded.devices {
            let runtime = runtimeName(from: runtimeKey)
            for entry in entries {
                devices.append(SimulatorDevice(
                    udid: entry.udid,
                    name: entry.name,
                    state: entry.state,
                    runtime: runtime,
                    isAvailable: entry.isAvailable
                ))
            }
        }
        return devices.sorted { lhs, rhs in
            if lhs.runtime != rhs.runtime { return lhs.runtime < rhs.runtime }
            return lhs.name < rhs.name
        }
    }

    /// Converts a runtime identifier such as `com.apple.CoreSimulator.SimRuntime.iOS-17-0`
    /// into a display name such as `iOS 17.0`.
    /// - Parameter key: Runtime identifier from the `simctl` payload.
    /// - Returns: Human-readable runtime name.
    private static func runtimeName(from key: String) -> String {
        let suffix = key.components(separatedBy: "SimRuntime.").last ?? key
        let parts = suffix.split(separator: "-")
        guard let first = parts.first else { return suffix }
        let rest = parts.dropFirst().joined(separator: ".")
        return rest.isEmpty ? String(first) : "\(first) \(rest)"
    }

    /// Boots the simulator with the given identifier.
    /// - Parameter udid: Unique device identifier.
    /// - Throws: A `SimulatorError` when the command fails.
    public func boot(udid: String) async throws {
        let result = try await runner.run(xcrunPath, arguments: ["simctl", "boot", udid])
        guard result.status == 0 else {
            throw SimulatorError.commandFailed(result.error.isEmpty ? result.output : result.error)
        }
    }

    /// Shuts down the simulator with the given identifier.
    /// - Parameter udid: Unique device identifier.
    /// - Throws: A `SimulatorError` when the command fails.
    public func shutdown(udid: String) async throws {
        let result = try await runner.run(xcrunPath, arguments: ["simctl", "shutdown", udid])
        guard result.status == 0 else {
            throw SimulatorError.commandFailed(result.error.isEmpty ? result.output : result.error)
        }
    }

    /// Shuts down and then boots the simulator.
    /// - Parameter udid: Unique device identifier.
    /// - Throws: A `SimulatorError` when either command fails.
    public func reboot(udid: String) async throws {
        try await shutdown(udid: udid)
        try await boot(udid: udid)
    }

    /// Adds a root certificate to the simulator's keychain.
    /// - Parameters:
    ///   - udid: Unique device identifier.
    ///   - certificatePath: Path of the PEM or DER certificate file.
    /// - Throws: A `SimulatorError` when the command fails.
    public func installRootCertificate(udid: String, certificatePath: String) async throws {
        let result = try await runner.run(xcrunPath, arguments: ["simctl", "keychain", udid, "add-root-cert", certificatePath])
        guard result.status == 0 else {
            throw SimulatorError.commandFailed(result.error.isEmpty ? result.output : result.error)
        }
    }

    /// Top-level `simctl` device list payload.
    private struct Payload: Decodable {
        /// Devices grouped by runtime identifier.
        var devices: [String: [Entry]]
    }

    /// A single device entry in the `simctl` payload.
    private struct Entry: Decodable {
        /// Unique device identifier.
        var udid: String
        /// Display name of the device.
        var name: String
        /// Current device state.
        var state: String
        /// Whether the device is available.
        var isAvailable: Bool
    }
}
