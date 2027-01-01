//
//  SystemProxyController.swift
//  ProxyCore
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import os

/// Proxy configuration of a single network service as reported by `networksetup`.
public struct ProxySetting: Codable, Sendable, Equatable {
    /// Whether the proxy is currently switched on.
    public var enabled: Bool
    /// Proxy host name or address.
    public var server: String
    /// Proxy port number.
    public var port: Int

    /// Creates a proxy setting.
    /// - Parameters:
    ///   - enabled: Whether the proxy is switched on.
    ///   - server: Proxy host name or address.
    ///   - port: Proxy port number.
    public init(enabled: Bool, server: String, port: Int) {
        self.enabled = enabled
        self.server = server
        self.port = port
    }
}

/// HTTP and HTTPS proxy settings of one network service.
public struct ServiceProxySnapshot: Codable, Sendable, Equatable {
    /// Display name of the network service, such as `Wi-Fi`.
    public var name: String
    /// HTTP proxy setting.
    public var web: ProxySetting
    /// HTTPS proxy setting.
    public var secureWeb: ProxySetting

    /// Creates a snapshot of a network service's proxy settings.
    /// - Parameters:
    ///   - name: Display name of the network service.
    ///   - web: HTTP proxy setting.
    ///   - secureWeb: HTTPS proxy setting.
    public init(name: String, web: ProxySetting, secureWeb: ProxySetting) {
        self.name = name
        self.web = web
        self.secureWeb = secureWeb
    }
}

/// Saved system proxy state used to restore the user's settings later.
public struct SystemProxyBackup: Codable, Sendable, Equatable {
    /// Host the proxy was pointed at when the backup was taken.
    public var host: String
    /// Port the proxy was pointed at when the backup was taken.
    public var port: Int
    /// Time the backup was created.
    public var createdAt: Date
    /// Per-service settings captured before the proxy was changed.
    public var services: [ServiceProxySnapshot]

    /// Creates a backup.
    /// - Parameters:
    ///   - host: Host the proxy was pointed at.
    ///   - port: Port the proxy was pointed at.
    ///   - createdAt: Time the backup was created.
    ///   - services: Per-service settings captured before the change.
    public init(host: String, port: Int, createdAt: Date = Date(), services: [ServiceProxySnapshot]) {
        self.host = host
        self.port = port
        self.createdAt = createdAt
        self.services = services
    }
}

/// Errors raised while reading or changing the macOS system proxy.
public enum SystemProxyError: Error, LocalizedError, Sendable {
    /// A `networksetup` or `osascript` command failed with the given detail.
    case commandFailed(String)
    /// The user dismissed the administrator authorization prompt.
    case userCancelled
    /// No enabled network services were available to configure.
    case noServices

    /// Localized description of the error.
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

/// Abstraction over running shell commands, allowing tests to substitute a fake runner.
public protocol SystemCommandRunning: Sendable {
    /// Runs an executable and waits for it to exit.
    /// - Parameters:
    ///   - executable: Absolute path of the executable.
    ///   - arguments: Arguments passed to the executable.
    /// - Returns: The exit status together with captured standard output and standard error.
    /// - Throws: An error when the process cannot be launched.
    func run(_ executable: String, arguments: [String]) throws -> (status: Int32, output: String, error: String)
    /// Runs a shell script with administrator privileges, prompting the user for authorization.
    /// - Parameter script: Shell script to execute.
    /// - Throws: `SystemProxyError.userCancelled` when the prompt is dismissed, or
    ///   `SystemProxyError.commandFailed` when the script fails.
    func runWithAdministratorPrivileges(script: String) throws
}

/// Default command runner backed by `Foundation.Process` and `osascript`.
public struct ProcessCommandRunner: SystemCommandRunning {
    /// Creates a runner.
    public init() {}

    /// Runs an executable and waits for it to exit.
    /// - Parameters:
    ///   - executable: Absolute path of the executable.
    ///   - arguments: Arguments passed to the executable.
    /// - Returns: The exit status together with captured standard output and standard error.
    /// - Throws: An error when the process cannot be launched.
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

    /// Runs a shell script through `osascript` with administrator privileges.
    /// - Parameter script: Shell script to execute.
    /// - Throws: `SystemProxyError.userCancelled` when the prompt is dismissed, or
    ///   `SystemProxyError.commandFailed` when the script fails.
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
    /// Process-wide controller using the default runner and backup location.
    public static let shared = SystemProxyController()

    /// Location of the JSON file that stores the backup between launches.
    public static var defaultBackupURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("TrafficLens", isDirectory: true)
            .appendingPathComponent("system-proxy-backup.json")
    }

    /// Runner used to invoke `networksetup` and `osascript`.
    private let runner: any SystemCommandRunning
    /// File where the pre-change settings are persisted.
    private let backupURL: URL
    /// Absolute path of the `networksetup` tool.
    private let networksetupPath = "/usr/sbin/networksetup"

    /// Creates a controller.
    /// - Parameters:
    ///   - runner: Runner used to invoke system commands.
    ///   - backupURL: File where the pre-change settings are persisted.
    public init(runner: any SystemCommandRunning = ProcessCommandRunner(), backupURL: URL = SystemProxyController.defaultBackupURL) {
        self.runner = runner
        self.backupURL = backupURL
    }

    // MARK: - Reading

    /// Lists the enabled network services, excluding the disabled ones marked with an asterisk.
    /// - Returns: Names of the enabled network services.
    /// - Throws: `SystemProxyError.commandFailed` when `networksetup` fails.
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

    /// Reads the HTTP or HTTPS proxy setting of one network service.
    /// - Parameters:
    ///   - service: Name of the network service.
    ///   - secure: `true` to read the HTTPS proxy, `false` for the HTTP proxy.
    /// - Returns: The parsed proxy setting.
    /// - Throws: `SystemProxyError.commandFailed` when `networksetup` fails.
    public func readSetting(service: String, secure: Bool) throws -> ProxySetting {
        let flag = secure ? "-getsecurewebproxy" : "-getwebproxy"
        let result = try runner.run(networksetupPath, arguments: [flag, service])
        guard result.status == 0 else {
            throw SystemProxyError.commandFailed(result.error.isEmpty ? result.output : result.error)
        }
        return Self.parseSetting(result.output)
    }

    /// Parses the `Enabled`/`Server`/`Port` lines printed by `networksetup`.
    /// - Parameter output: Raw command output.
    /// - Returns: The parsed proxy setting, with defaults for missing fields.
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

    /// Captures the HTTP and HTTPS proxy settings of every enabled network service.
    /// - Returns: One snapshot per enabled network service.
    /// - Throws: `SystemProxyError.commandFailed` when a `networksetup` call fails.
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

    /// Checks whether any enabled service points its HTTP or HTTPS proxy at the given endpoint.
    /// - Parameters:
    ///   - host: Proxy host to look for.
    ///   - port: Proxy port to look for.
    /// - Returns: `true` when at least one service uses that endpoint.
    /// - Throws: `SystemProxyError.commandFailed` when a `networksetup` call fails.
    public func isProxyActive(host: String, port: Int) throws -> Bool {
        let snapshots = try snapshot()
        return snapshots.contains { snapshot in
            (snapshot.web.enabled && snapshot.web.server == host && snapshot.web.port == port)
                || (snapshot.secureWeb.enabled && snapshot.secureWeb.server == host && snapshot.secureWeb.port == port)
        }
    }

    /// Loads the backup written by `enable`, if one exists and can be decoded.
    /// - Returns: The stored backup, or `nil` when it is missing or unreadable.
    public func currentBackup() -> SystemProxyBackup? {
        guard let data = try? Data(contentsOf: backupURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(SystemProxyBackup.self, from: data)
    }

    // MARK: - Writing

    /// Saves the current settings and points the HTTP and HTTPS proxy at
    /// `host:port` for every enabled network service.
    /// - Parameters:
    ///   - host: Proxy host to point the services at.
    ///   - port: Proxy port to point the services at.
    /// - Throws: `SystemProxyError.noServices` when no enabled service exists,
    ///   `SystemProxyError.userCancelled` when the prompt is dismissed, or
    ///   `SystemProxyError.commandFailed` when the change fails.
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
    /// - Throws: `SystemProxyError.userCancelled` when the prompt is dismissed, or
    ///   `SystemProxyError.commandFailed` when the change fails.
    public func disable() async throws {
        try disableSync()
    }

    /// Synchronous variant used when the app is quitting.
    /// - Throws: `SystemProxyError.userCancelled` when the prompt is dismissed, or
    ///   `SystemProxyError.commandFailed` when the change fails.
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
    /// - Throws: `SystemProxyError.userCancelled` when the prompt is dismissed, or
    ///   `SystemProxyError.commandFailed` when the restore fails.
    public func restoreIfNeededOnLaunch() async throws {
        guard let backup = currentBackup() else { return }
        if (try? isProxyActive(host: backup.host, port: backup.port)) == true {
            try restoreSync(backup)
        }
        try? FileManager.default.removeItem(at: backupURL)
    }

    /// Applies the per-service settings stored in a backup.
    /// - Parameter backup: The backup to restore.
    /// - Throws: `SystemProxyError.userCancelled` when the prompt is dismissed, or
    ///   `SystemProxyError.commandFailed` when the restore fails.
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

    /// Writes a backup to disk as pretty-printed JSON with ISO 8601 dates.
    /// - Parameter backup: The backup to persist.
    /// - Throws: An error when the directory cannot be created or the file cannot be written.
    private func saveBackup(_ backup: SystemProxyBackup) throws {
        let directory = backupURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(backup)
        try data.write(to: backupURL, options: .atomic)
    }

    /// Wraps a value in single quotes for safe use in a shell script.
    /// - Parameter value: The raw value to quote.
    /// - Returns: The single-quoted shell literal.
    static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
