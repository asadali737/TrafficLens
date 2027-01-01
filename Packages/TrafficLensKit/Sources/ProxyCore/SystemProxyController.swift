//
//  SystemProxyController.swift
//  ProxyCore
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import os

public struct ProxySetting: Codable, Sendable, Equatable {
    public var enabled: Bool
    public var server: String
    public var port: Int

    public init(enabled: Bool, server: String, port: Int) {
        self.enabled = enabled
        self.server = server
        self.port = port
    }
}

public struct ServiceProxySnapshot: Codable, Sendable, Equatable {
    public var name: String
    public var web: ProxySetting
    public var secureWeb: ProxySetting

    public init(name: String, web: ProxySetting, secureWeb: ProxySetting) {
        self.name = name
        self.web = web
        self.secureWeb = secureWeb
    }
}

public struct SystemProxyBackup: Codable, Sendable, Equatable {
    public var host: String
    public var port: Int
    public var createdAt: Date
    public var services: [ServiceProxySnapshot]

    public init(host: String, port: Int, createdAt: Date = Date(), services: [ServiceProxySnapshot]) {
        self.host = host
        self.port = port
        self.createdAt = createdAt
        self.services = services
    }
}

public enum SystemProxyError: Error, LocalizedError, Sendable {
    case commandFailed(String)
    case userCancelled
    case noServices

    public var errorDescription: String? {
        switch self {
        case .commandFailed(let detail):
            return "Could not change the system proxy: \(detail)"
        case .userCancelled:
            return "The administrator prompt was cancelled. The system proxy was not changed."
        case .noServices:
            return "No enabled network services were found."
        }
    }
}

public protocol SystemCommandRunning: Sendable {
    func run(_ executable: String, arguments: [String]) throws -> (status: Int32, output: String, error: String)
    func runWithAdministratorPrivileges(script: String) throws
}

public struct ProcessCommandRunner: SystemCommandRunning {
    public init() {}

    public func run(_ executable: String, arguments: [String]) throws -> (status: Int32, output: String, error: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        try process.run()
        process.waitUntilExit()
        let output = String(decoding: outPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let error = String(decoding: errPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        return (process.terminationStatus, output, error)
    }

    public func runWithAdministratorPrivileges(script: String) throws {
        let escaped = script
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let appleScript = "do shell script \"\(escaped)\" with administrator privileges"
        let result = try run("/usr/bin/osascript", arguments: ["-e", appleScript])
        if result.status != 0 {
            let message = result.error.trimmingCharacters(in: .whitespacesAndNewlines)
            if message.contains("-128")
                || message.localizedCaseInsensitiveContains("User canceled")
                || message.localizedCaseInsensitiveContains("User cancelled") {
                throw SystemProxyError.userCancelled
            }
            throw SystemProxyError.commandFailed(message.isEmpty ? "osascript failed" : message)
        }
    }
}

/// Turns the macOS HTTP and HTTPS proxy on and off with `networksetup`, saving
/// the previous settings so they can be restored on quit or after a crash.
public final class SystemProxyController: @unchecked Sendable {
    public static let shared = SystemProxyController()

    public static var defaultBackupURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("TrafficLens", isDirectory: true)
            .appendingPathComponent("system-proxy-backup.json")
    }

    private let runner: any SystemCommandRunning
    private let backupURL: URL
    private let networksetupPath = "/usr/sbin/networksetup"

    public init(runner: any SystemCommandRunning = ProcessCommandRunner(), backupURL: URL = SystemProxyController.defaultBackupURL) {
        self.runner = runner
        self.backupURL = backupURL
    }

    // MARK: - Reading

    public func listServices() throws -> [String] {
        let result = try runner.run(networksetupPath, arguments: ["-listallnetworkservices"])
        guard result.status == 0 else {
            throw SystemProxyError.commandFailed(result.error.isEmpty ? result.output : result.error)
        }
        return result.output
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { line in
                !line.isEmpty
                    && !line.hasPrefix("An asterisk")
                    && !line.hasPrefix("*")
            }
    }

    public func readSetting(service: String, secure: Bool) throws -> ProxySetting {
        let flag = secure ? "-getsecurewebproxy" : "-getwebproxy"
        let result = try runner.run(networksetupPath, arguments: [flag, service])
        guard result.status == 0 else {
            throw SystemProxyError.commandFailed(result.error.isEmpty ? result.output : result.error)
        }
        return Self.parseSetting(result.output)
    }

    public static func parseSetting(_ output: String) -> ProxySetting {
        var enabled = false
        var server = ""
        var port = 0
        for line in output.split(separator: "\n") {
            let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { continue }
            let key = parts[0].trimmingCharacters(in: .whitespaces).lowercased()
            let value = parts[1].trimmingCharacters(in: .whitespaces)
            switch key {
            case "enabled":
                enabled = value.lowercased() == "yes"
            case "server":
                server = value
            case "port":
                port = Int(value) ?? 0
            default:
                break
            }
        }
        return ProxySetting(enabled: enabled, server: server, port: port)
    }

    public func snapshot() throws -> [ServiceProxySnapshot] {
        let services = try listServices()
        return try services.map { service in
            ServiceProxySnapshot(
                name: service,
                web: try readSetting(service: service, secure: false),
                secureWeb: try readSetting(service: service, secure: true)
            )
        }
    }

    public func isProxyActive(host: String, port: Int) throws -> Bool {
        let snapshots = try snapshot()
        return snapshots.contains { snapshot in
            (snapshot.web.enabled && snapshot.web.server == host && snapshot.web.port == port)
                || (snapshot.secureWeb.enabled && snapshot.secureWeb.server == host && snapshot.secureWeb.port == port)
        }
    }

    public func currentBackup() -> SystemProxyBackup? {
        guard let data = try? Data(contentsOf: backupURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(SystemProxyBackup.self, from: data)
    }

    // MARK: - Writing

    /// Saves the current settings and points the HTTP and HTTPS proxy at
    /// `host:port` for every enabled network service.
    public func enable(host: String, port: Int) async throws {
        let snapshots = try snapshot()
        guard !snapshots.isEmpty else {
            throw SystemProxyError.noServices
        }
        let backup = SystemProxyBackup(host: host, port: port, services: snapshots)
        try saveBackup(backup)

        var lines: [String] = []
        for snapshot in snapshots {
            let service = Self.shellQuote(snapshot.name)
            lines.append("\(networksetupPath) -setwebproxy \(service) \(Self.shellQuote(host)) \(port)")
            lines.append("\(networksetupPath) -setwebproxystate \(service) on")
            lines.append("\(networksetupPath) -setsecurewebproxy \(service) \(Self.shellQuote(host)) \(port)")
            lines.append("\(networksetupPath) -setsecurewebproxystate \(service) on")
        }
        do {
            try runner.runWithAdministratorPrivileges(script: lines.joined(separator: "\n"))
        } catch SystemProxyError.userCancelled {
            try? FileManager.default.removeItem(at: backupURL)
            throw SystemProxyError.userCancelled
        }
    }

    /// Restores the settings saved by `enable`. If no backup exists, turns the
    /// HTTP and HTTPS proxy off for every enabled service.
    public func disable() async throws {
        try disableSync()
    }

    /// Synchronous variant used when the app is quitting.
    public func disableSync() throws {
        if let backup = currentBackup() {
            try restoreSync(backup)
            try? FileManager.default.removeItem(at: backupURL)
            return
        }
        let services = try listServices()
        guard !services.isEmpty else { return }
        var lines: [String] = []
        for service in services {
            let quoted = Self.shellQuote(service)
            lines.append("\(networksetupPath) -setwebproxystate \(quoted) off")
            lines.append("\(networksetupPath) -setsecurewebproxystate \(quoted) off")
        }
        try runner.runWithAdministratorPrivileges(script: lines.joined(separator: "\n"))
    }

    /// Called at launch. If a backup exists and the system proxy still points at
    /// TrafficLens, restores the previous settings. Otherwise removes the stale
    /// backup.
    public func restoreIfNeededOnLaunch() async throws {
        guard let backup = currentBackup() else { return }
        if (try? isProxyActive(host: backup.host, port: backup.port)) == true {
            try restoreSync(backup)
        }
        try? FileManager.default.removeItem(at: backupURL)
    }

    private func restoreSync(_ backup: SystemProxyBackup) throws {
        var lines: [String] = []
        for snapshot in backup.services {
            let service = Self.shellQuote(snapshot.name)
            if snapshot.web.enabled {
                lines.append("\(networksetupPath) -setwebproxy \(service) \(Self.shellQuote(snapshot.web.server)) \(snapshot.web.port)")
                lines.append("\(networksetupPath) -setwebproxystate \(service) on")
            } else {
                lines.append("\(networksetupPath) -setwebproxystate \(service) off")
            }
            if snapshot.secureWeb.enabled {
                lines.append("\(networksetupPath) -setsecurewebproxy \(service) \(Self.shellQuote(snapshot.secureWeb.server)) \(snapshot.secureWeb.port)")
                lines.append("\(networksetupPath) -setsecurewebproxystate \(service) on")
            } else {
                lines.append("\(networksetupPath) -setsecurewebproxystate \(service) off")
            }
        }
        guard !lines.isEmpty else { return }
        try runner.runWithAdministratorPrivileges(script: lines.joined(separator: "\n"))
    }

    private func saveBackup(_ backup: SystemProxyBackup) throws {
        let directory = backupURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(backup)
        try data.write(to: backupURL, options: .atomic)
    }

    static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
