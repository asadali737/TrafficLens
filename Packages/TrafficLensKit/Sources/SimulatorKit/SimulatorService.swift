//
//  SimulatorService.swift
//  SimulatorKit
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation

public struct SimulatorDevice: Sendable, Hashable, Identifiable {
    public var udid: String
    public var name: String
    public var state: String
    public var runtime: String
    public var isAvailable: Bool

    public var id: String { udid }

    public var isBooted: Bool { state == "Booted" }
    public var isShutdown: Bool { state == "Shutdown" }

    public init(udid: String, name: String, state: String, runtime: String, isAvailable: Bool) {
        self.udid = udid
        self.name = name
        self.state = state
        self.runtime = runtime
        self.isAvailable = isAvailable
    }
}

public enum SimulatorError: Error, LocalizedError, Sendable {
    case xcrunMissing
    case commandFailed(String)
    case invalidJSON(String)
    case noDevices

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

public protocol SimulatorCommandRunning: Sendable {
    func run(_ executable: String, arguments: [String]) async throws -> (status: Int32, output: String, error: String)
}

public struct ProcessSimulatorCommandRunner: SimulatorCommandRunning {
    public init() {}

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
    public static let shared = SimulatorService()

    private let runner: any SimulatorCommandRunning
    private let xcrunPath: String

    public init(runner: any SimulatorCommandRunning = ProcessSimulatorCommandRunner(), xcrunPath: String = "/usr/bin/xcrun") {
        self.runner = runner
        self.xcrunPath = xcrunPath
    }

    public func isXcrunAvailable() async -> Bool {
        guard FileManager.default.isExecutableFile(atPath: xcrunPath) else {
            return false
        }
        let result = try? await runner.run(xcrunPath, arguments: ["simctl", "help"])
        return result?.status == 0
    }

    public func listDevices() async throws -> [SimulatorDevice] {
        let result = try await runner.run(xcrunPath, arguments: ["simctl", "list", "devices", "--json"])
        guard result.status == 0 else {
            throw SimulatorError.commandFailed(result.error.isEmpty ? result.output : result.error)
        }
        return try Self.parseDevices(result.output)
    }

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

    private static func runtimeName(from key: String) -> String {
        let suffix = key.components(separatedBy: "SimRuntime.").last ?? key
        let parts = suffix.split(separator: "-")
        guard let first = parts.first else { return suffix }
        let rest = parts.dropFirst().joined(separator: ".")
        return rest.isEmpty ? String(first) : "\(first) \(rest)"
    }

    public func boot(udid: String) async throws {
        let result = try await runner.run(xcrunPath, arguments: ["simctl", "boot", udid])
        guard result.status == 0 else {
            throw SimulatorError.commandFailed(result.error.isEmpty ? result.output : result.error)
        }
    }

    public func shutdown(udid: String) async throws {
        let result = try await runner.run(xcrunPath, arguments: ["simctl", "shutdown", udid])
        guard result.status == 0 else {
            throw SimulatorError.commandFailed(result.error.isEmpty ? result.output : result.error)
        }
    }

    public func reboot(udid: String) async throws {
        try await shutdown(udid: udid)
        try await boot(udid: udid)
    }

    public func installRootCertificate(udid: String, certificatePath: String) async throws {
        let result = try await runner.run(xcrunPath, arguments: ["simctl", "keychain", udid, "add-root-cert", certificatePath])
        guard result.status == 0 else {
            throw SimulatorError.commandFailed(result.error.isEmpty ? result.output : result.error)
        }
    }

    private struct Payload: Decodable {
        var devices: [String: [Entry]]
    }

    private struct Entry: Decodable {
        var udid: String
        var name: String
        var state: String
        var isAvailable: Bool
    }
}
