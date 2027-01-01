//
//  SimulatorKitTests.swift
//  SimulatorKitTests
//
//  Created by Asad Ali on 01/01/2027.
//

import XCTest
import os
@testable import SimulatorKit

/// Fake `simctl` runner that records issued commands and returns canned results.
final class MockSimulatorRunner: SimulatorCommandRunning, @unchecked Sendable {
    /// Mutable state protected by `state`.
    private struct State {
        /// Argument lists of every command that was run.
        var commands: [[String]] = []
        /// Result returned by the next command.
        var result: (status: Int32, output: String, error: String) = (0, "", "")
        /// Error thrown by the next command, if any.
        var error: Error?
    }

    /// Lock protecting all mutable state.
    private let state = OSAllocatedUnfairLock(initialState: State())

    /// Result returned by the next command.
    var result: (status: Int32, output: String, error: String) {
        get { state.withLock { $0.result } }
        set { state.withLock { $0.result = newValue } }
    }

    /// Error thrown by the next command, if any.
    var error: Error? {
        get { state.withLock { $0.error } }
        set { state.withLock { $0.error = newValue } }
    }

    /// Argument lists of every command that was run.
    var commands: [[String]] {
        state.withLock { $0.commands }
    }

    /// Records the command and returns the configured result or throws the configured error.
    /// - Parameters:
    ///   - executable: Executable name passed by the service.
    ///   - arguments: Arguments passed by the service.
    /// - Returns: The configured status, output, and error text.
    /// - Throws: The configured error, when one is set.
    func run(_ executable: String, arguments: [String]) async throws -> (status: Int32, output: String, error: String) {
        let (result, error) = state.withLock { state -> ((Int32, String, String), Error?) in
            state.commands.append(arguments)
            return (state.result, state.error)
        }
        if let error {
            throw error
        }
        return result
    }
}

/// Tests for Simulator device parsing and `simctl` command construction.
final class SimulatorKitTests: XCTestCase {
    /// Sample `simctl list devices --json` output covering two runtimes.
    private let sampleJSON = """
    {
      "devices": {
        "com.apple.CoreSimulator.SimRuntime.iOS-17-0": [
          {
            "udid": "AAAA-1111",
            "name": "iPhone 15",
            "state": "Booted",
            "isAvailable": true
          },
          {
            "udid": "AAAA-2222",
            "name": "iPhone 15 Pro",
            "state": "Shutdown",
            "isAvailable": true
          }
        ],
        "com.apple.CoreSimulator.SimRuntime.iOS-16-4": [
          {
            "udid": "BBBB-3333",
            "name": "iPhone 14",
            "state": "Shutdown",
            "isAvailable": false
          }
        ]
      }
    }
    """

    /// Verifies device JSON is parsed into names, runtimes, and boot/availability flags.
    func testParseDevices() throws {
        let devices = try SimulatorService.parseDevices(sampleJSON)
        XCTAssertEqual(devices.count, 3)
        let iphone15 = try XCTUnwrap(devices.first { $0.udid == "AAAA-1111" })
        XCTAssertEqual(iphone15.name, "iPhone 15")
        XCTAssertEqual(iphone15.runtime, "iOS 17.0")
        XCTAssertTrue(iphone15.isBooted)
        XCTAssertTrue(iphone15.isAvailable)

        let iphone14 = try XCTUnwrap(devices.first { $0.udid == "BBBB-3333" })
        XCTAssertEqual(iphone14.runtime, "iOS 16.4")
        XCTAssertFalse(iphone14.isAvailable)
        XCTAssertTrue(iphone14.isShutdown)
    }

    /// Verifies listing devices runs `simctl list devices --json` and returns the parsed devices.
    func testListDevices() async throws {
        let runner = MockSimulatorRunner()
        runner.result = (0, sampleJSON, "")
        let service = SimulatorService(runner: runner)
        let devices = try await service.listDevices()
        XCTAssertEqual(devices.count, 3)
        XCTAssertEqual(runner.commands.first, ["simctl", "list", "devices", "--json"])
    }

    /// Verifies installing the root certificate runs the `simctl keychain add-root-cert` command.
    func testInstallRootCertificate() async throws {
        let runner = MockSimulatorRunner()
        let service = SimulatorService(runner: runner)
        try await service.installRootCertificate(udid: "AAAA-1111", certificatePath: "/tmp/ca.pem")
        XCTAssertEqual(runner.commands.first, ["simctl", "keychain", "AAAA-1111", "add-root-cert", "/tmp/ca.pem"])
    }

    /// Verifies booting and rebooting issue the expected `simctl` commands in order.
    func testBootAndReboot() async throws {
        let runner = MockSimulatorRunner()
        let service = SimulatorService(runner: runner)
        try await service.boot(udid: "AAAA-1111")
        XCTAssertEqual(runner.commands.last, ["simctl", "boot", "AAAA-1111"])

        try await service.reboot(udid: "AAAA-1111")
        XCTAssertEqual(runner.commands.suffix(2).map { $0 }, [
            ["simctl", "shutdown", "AAAA-1111"],
            ["simctl", "boot", "AAAA-1111"]
        ])
    }

    /// Verifies a failing `simctl` command surfaces its error text as a simulator error.
    func testCommandFailure() async throws {
        let runner = MockSimulatorRunner()
        runner.result = (1, "", "Invalid device: NOPE")
        let service = SimulatorService(runner: runner)
        do {
            try await service.boot(udid: "NOPE")
            XCTFail("Expected commandFailed")
        } catch let error as SimulatorError {
            XCTAssertEqual(error.errorDescription, "Invalid device: NOPE")
        }
    }

    /// Verifies availability detection reports false when the `xcrun` path does not exist.
    func testXcrunMissing() async {
        let runner = MockSimulatorRunner()
        let service = SimulatorService(runner: runner, xcrunPath: "/nonexistent/xcrun")
        let available = await service.isXcrunAvailable()
        XCTAssertFalse(available)
    }
}
