//
//  SystemProxyControllerTests.swift
//  ProxyCoreTests
//
//  Created by Asad Ali on 01/01/2027.
//

import XCTest
@testable import ProxyCore

/// Fake `networksetup` runner that records commands and returns canned proxy settings.
final class MockSystemCommandRunner: SystemCommandRunning, @unchecked Sendable {
    /// Lock protecting all mutable state.
    private let lock = NSLock()
    /// Executable and arguments of every command that was run.
    private var _commands: [(String, [String])] = []
    /// Scripts passed to the privileged runner.
    private var _adminScripts: [String] = []
    /// Canned `networksetup` output keyed by service and flag.
    private var _settings: [String: String] = [:]
    /// Error thrown by the privileged runner, if any.
    var adminError: Error?

    /// Registers canned output for a service's proxy query.
    /// - Parameters:
    ///   - service: Network service name.
    ///   - secure: Whether the output is for the secure web proxy query.
    ///   - output: Text the runner should return.
    func setSetting(service: String, secure: Bool, output: String) {
        lock.lock()
        _settings["\(service)|\(secure ? "-getsecurewebproxy" : "-getwebproxy")"] = output
        lock.unlock()
    }

    /// Executable and arguments of every command that was run.
    var commands: [(String, [String])] {
        lock.lock()
        defer { lock.unlock() }
        return _commands
    }

    /// Scripts passed to the privileged runner.
    var adminScripts: [String] {
        lock.lock()
        defer { lock.unlock() }
        return _adminScripts
    }

    /// Records the command and returns canned output for service listing and proxy queries.
    /// - Parameters:
    ///   - executable: Executable name passed by the controller.
    ///   - arguments: Arguments passed by the controller.
    /// - Returns: The canned status, output, and error text.
    /// - Throws: Never throws in this fake.
    func run(_ executable: String, arguments: [String]) throws -> (status: Int32, output: String, error: String) {
        lock.lock()
        _commands.append((executable, arguments))
        let settings = _settings
        lock.unlock()

        if arguments.first == "-listallnetworkservices" {
            return (0, "An asterisk (*) denotes that a network service is disabled.\nWi-Fi\n*Disabled Service\nUSB LAN\n", "")
        }
        if let flag = arguments.first, flag == "-getwebproxy" || flag == "-getsecurewebproxy", arguments.count > 1 {
            let key = "\(arguments[1])|\(flag)"
            let output = settings[key] ?? "Enabled: No\nServer: \nPort: 0\nAuthenticated Proxy Enabled: 0\n"
            return (0, output, "")
        }
        return (0, "", "")
    }

    /// Records the privileged script and throws the configured error, if any.
    /// - Parameter script: Shell script to run with administrator privileges.
    /// - Throws: The configured `adminError`, when one is set.
    func runWithAdministratorPrivileges(script: String) throws {
        lock.lock()
        _adminScripts.append(script)
        let error = adminError
        lock.unlock()
        if let error {
            throw error
        }
    }
}

/// Tests for parsing, enabling, disabling, and restoring the macOS system proxy.
final class SystemProxyControllerTests: XCTestCase {
    /// Location of the backup file used by the controller under test.
    private var backupURL: URL!

    /// Points the controller at a unique temporary backup file.
    override func setUp() {
        backupURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("TrafficLensSystemProxyTests-\(UUID().uuidString)")
            .appendingPathComponent("backup.json")
    }

    /// Removes the temporary backup directory.
    override func tearDown() {
        try? FileManager.default.removeItem(at: backupURL.deletingLastPathComponent())
    }

    /// Verifies `networksetup` proxy output is parsed into enabled, server, and port values.
    func testParseSetting() {
        let enabled = SystemProxyController.parseSetting("""
        Enabled: Yes
        Server: 127.0.0.1
        Port: 9090
        Authenticated Proxy Enabled: 0
        """)
        XCTAssertTrue(enabled.enabled)
        XCTAssertEqual(enabled.server, "127.0.0.1")
        XCTAssertEqual(enabled.port, 9090)

        let disabled = SystemProxyController.parseSetting("""
        Enabled: No
        Server: proxy.local
        Port: 8080
        Authenticated Proxy Enabled: 0
        """)
        XCTAssertFalse(disabled.enabled)
        XCTAssertEqual(disabled.server, "proxy.local")
        XCTAssertEqual(disabled.port, 8080)
    }

    /// Verifies the service list skips the header line and disabled services.
    func testListServicesSkipsHeaderAndDisabled() throws {
        let runner = MockSystemCommandRunner()
        let controller = SystemProxyController(runner: runner, backupURL: backupURL)
        XCTAssertEqual(try controller.listServices(), ["Wi-Fi", "USB LAN"])
    }

    /// Verifies enabling saves the previous settings and points every service at the proxy.
    func testEnableSavesBackupAndSetsProxy() async throws {
        let runner = MockSystemCommandRunner()
        runner.setSetting(service: "Wi-Fi", secure: false, output: "Enabled: Yes\nServer: proxy.local\nPort: 8080\nAuthenticated Proxy Enabled: 0\n")
        runner.setSetting(service: "Wi-Fi", secure: true, output: "Enabled: No\nServer: \nPort: 0\nAuthenticated Proxy Enabled: 0\n")
        let controller = SystemProxyController(runner: runner, backupURL: backupURL)

        try await controller.enable(host: "127.0.0.1", port: 9090)

        let backup = try XCTUnwrap(controller.currentBackup())
        XCTAssertEqual(backup.host, "127.0.0.1")
        XCTAssertEqual(backup.port, 9090)
        XCTAssertEqual(backup.services.count, 2)
        let wifi = try XCTUnwrap(backup.services.first { $0.name == "Wi-Fi" })
        XCTAssertTrue(wifi.web.enabled)
        XCTAssertEqual(wifi.web.server, "proxy.local")
        XCTAssertEqual(wifi.web.port, 8080)
        XCTAssertFalse(wifi.secureWeb.enabled)

        let script = try XCTUnwrap(runner.adminScripts.first)
        XCTAssertTrue(script.contains("/usr/sbin/networksetup -setwebproxy 'Wi-Fi' '127.0.0.1' 9090"))
        XCTAssertTrue(script.contains("/usr/sbin/networksetup -setwebproxystate 'Wi-Fi' on"))
        XCTAssertTrue(script.contains("/usr/sbin/networksetup -setsecurewebproxy 'Wi-Fi' '127.0.0.1' 9090"))
        XCTAssertTrue(script.contains("/usr/sbin/networksetup -setsecurewebproxystate 'Wi-Fi' on"))
        XCTAssertTrue(script.contains("/usr/sbin/networksetup -setwebproxy 'USB LAN' '127.0.0.1' 9090"))
    }

    /// Verifies disabling restores the backed-up settings and clears the backup.
    func testDisableRestoresPreviousSettings() async throws {
        let runner = MockSystemCommandRunner()
        runner.setSetting(service: "Wi-Fi", secure: false, output: "Enabled: Yes\nServer: proxy.local\nPort: 8080\nAuthenticated Proxy Enabled: 0\n")
        runner.setSetting(service: "Wi-Fi", secure: true, output: "Enabled: No\nServer: \nPort: 0\nAuthenticated Proxy Enabled: 0\n")
        let controller = SystemProxyController(runner: runner, backupURL: backupURL)

        try await controller.enable(host: "127.0.0.1", port: 9090)
        try await controller.disable()

        let script = try XCTUnwrap(runner.adminScripts.last)
        XCTAssertTrue(script.contains("/usr/sbin/networksetup -setwebproxy 'Wi-Fi' 'proxy.local' 8080"))
        XCTAssertTrue(script.contains("/usr/sbin/networksetup -setwebproxystate 'Wi-Fi' on"))
        XCTAssertTrue(script.contains("/usr/sbin/networksetup -setsecurewebproxystate 'Wi-Fi' off"))
        XCTAssertNil(controller.currentBackup())
    }

    /// Verifies a leftover backup is restored on launch when the system proxy still points at TrafficLens.
    func testRestoreIfNeededOnLaunch() async throws {
        let runner = MockSystemCommandRunner()
        runner.setSetting(service: "Wi-Fi", secure: false, output: "Enabled: Yes\nServer: 127.0.0.1\nPort: 9090\nAuthenticated Proxy Enabled: 0\n")
        runner.setSetting(service: "Wi-Fi", secure: true, output: "Enabled: Yes\nServer: 127.0.0.1\nPort: 9090\nAuthenticated Proxy Enabled: 0\n")
        let controller = SystemProxyController(runner: runner, backupURL: backupURL)

        // Simulate a crash: a backup exists and the system proxy still points at us.
        let backup = SystemProxyBackup(
            host: "127.0.0.1",
            port: 9090,
            services: [
                ServiceProxySnapshot(
                    name: "Wi-Fi",
                    web: ProxySetting(enabled: true, server: "proxy.local", port: 8080),
                    secureWeb: ProxySetting(enabled: false, server: "", port: 0)
                )
            ]
        )
        let directory = backupURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(backup).write(to: backupURL)

        try await controller.restoreIfNeededOnLaunch()

        let script = try XCTUnwrap(runner.adminScripts.first)
        XCTAssertTrue(script.contains("/usr/sbin/networksetup -setwebproxy 'Wi-Fi' 'proxy.local' 8080"))
        XCTAssertTrue(script.contains("/usr/sbin/networksetup -setsecurewebproxystate 'Wi-Fi' off"))
        XCTAssertNil(controller.currentBackup())
    }

    /// Verifies a stale backup is deleted without running any restore script.
    func testStaleBackupIsRemovedWithoutRestore() async throws {
        let runner = MockSystemCommandRunner()
        let controller = SystemProxyController(runner: runner, backupURL: backupURL)
        let backup = SystemProxyBackup(
            host: "127.0.0.1",
            port: 9090,
            services: [
                ServiceProxySnapshot(
                    name: "Wi-Fi",
                    web: ProxySetting(enabled: false, server: "", port: 0),
                    secureWeb: ProxySetting(enabled: false, server: "", port: 0)
                )
            ]
        )
        let directory = backupURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(backup).write(to: backupURL)

        try await controller.restoreIfNeededOnLaunch()

        XCTAssertTrue(runner.adminScripts.isEmpty)
        XCTAssertNil(controller.currentBackup())
    }

    /// Verifies a cancelled authorization prompt surfaces the cancellation and leaves no backup.
    func testUserCancelledLeavesNoBackup() async throws {
        let runner = MockSystemCommandRunner()
        runner.adminError = SystemProxyError.userCancelled
        let controller = SystemProxyController(runner: runner, backupURL: backupURL)

        do {
            try await controller.enable(host: "127.0.0.1", port: 9090)
            XCTFail("Expected userCancelled")
        } catch let error as SystemProxyError {
            if case .userCancelled = error {
                // expected
            } else {
                XCTFail("Unexpected error: \(error)")
            }
        }
        XCTAssertNil(controller.currentBackup())
    }
}
