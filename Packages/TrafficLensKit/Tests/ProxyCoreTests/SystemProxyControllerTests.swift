//
//  SystemProxyControllerTests.swift
//  ProxyCoreTests
//
//  Created by Asad Ali on 01/01/2027.
//

import XCTest
@testable import ProxyCore

final class MockSystemCommandRunner: SystemCommandRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var _commands: [(String, [String])] = []
    private var _adminScripts: [String] = []
    private var _settings: [String: String] = [:]
    var adminError: Error?

    func setSetting(service: String, secure: Bool, output: String) {
        lock.lock()
        _settings["\(service)|\(secure ? "-getsecurewebproxy" : "-getwebproxy")"] = output
        lock.unlock()
    }

    var commands: [(String, [String])] {
        lock.lock()
        defer { lock.unlock() }
        return _commands
    }

    var adminScripts: [String] {
        lock.lock()
        defer { lock.unlock() }
        return _adminScripts
    }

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

final class SystemProxyControllerTests: XCTestCase {
    private var backupURL: URL!

    override func setUp() {
        backupURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("TrafficLensSystemProxyTests-\(UUID().uuidString)")
            .appendingPathComponent("backup.json")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: backupURL.deletingLastPathComponent())
    }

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

    func testListServicesSkipsHeaderAndDisabled() throws {
        let runner = MockSystemCommandRunner()
        let controller = SystemProxyController(runner: runner, backupURL: backupURL)
        XCTAssertEqual(try controller.listServices(), ["Wi-Fi", "USB LAN"])
    }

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
