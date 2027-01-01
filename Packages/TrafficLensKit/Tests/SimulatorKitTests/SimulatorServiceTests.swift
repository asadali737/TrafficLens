//
//  SimulatorServiceTests.swift
//  SimulatorKitTests
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import os
import Testing
@testable import SimulatorKit

/// Fake `simctl` runner that records issued commands and returns canned results.
final class RecordingSimulatorRunner: SimulatorCommandRunning, @unchecked Sendable {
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

/// A device state paired with the expected boot/shutdown flags.
struct SimulatorDeviceStateCase: Sendable {
    let state: String
    let isBooted: Bool
    let isShutdown: Bool
}

/// An error paired with its expected localized description.
struct SimulatorErrorDescriptionCase: Sendable {
    let error: SimulatorError
    let expected: String
}

/// Tests for simulator device models, error descriptions, and command handling.
struct SimulatorServiceTests {
    @Test func deviceIdentifierIsTheUDID() {
        let device = SimulatorDevice(
            udid: "AAAA-1111",
            name: "iPhone 15",
            state: "Booted",
            runtime: "iOS 17.0",
            isAvailable: true
        )
        #expect(device.id == "AAAA-1111")
        #expect(device.udid == "AAAA-1111")
    }

    @Test(arguments: [
        SimulatorDeviceStateCase(state: "Booted", isBooted: true, isShutdown: false),
        SimulatorDeviceStateCase(state: "Shutdown", isBooted: false, isShutdown: true),
        SimulatorDeviceStateCase(state: "Booting", isBooted: false, isShutdown: false),
        SimulatorDeviceStateCase(state: "Shutting Down", isBooted: false, isShutdown: false)
    ])
    func deviceStateFlagsMatchTheReportedState(_ testCase: SimulatorDeviceStateCase) {
        let device = SimulatorDevice(
            udid: "AAAA-1111",
            name: "iPhone 15",
            state: testCase.state,
            runtime: "iOS 17.0",
            isAvailable: true
        )
        #expect(device.isBooted == testCase.isBooted, "Unexpected isBooted for \(testCase.state)")
        #expect(device.isShutdown == testCase.isShutdown, "Unexpected isShutdown for \(testCase.state)")
    }

    @Test(arguments: [
        SimulatorErrorDescriptionCase(
            error: .xcrunMissing,
            expected: "xcrun was not found. Install Xcode and choose it under Xcode > Settings > Locations > Command Line Tools."
        ),
        SimulatorErrorDescriptionCase(error: .commandFailed("Invalid device: NOPE"), expected: "Invalid device: NOPE"),
        SimulatorErrorDescriptionCase(error: .invalidJSON("bad payload"), expected: "Could not read the Simulator list: bad payload"),
        SimulatorErrorDescriptionCase(error: .noDevices, expected: "No available Simulators were found.")
    ])
    func errorDescriptionsAreUserFacing(_ testCase: SimulatorErrorDescriptionCase) {
        #expect(testCase.error.errorDescription == testCase.expected)
    }

    @Test func processRunnerCapturesStandardOutput() async throws {
        let runner = ProcessSimulatorCommandRunner()
        let result = try await runner.run("/bin/echo", arguments: ["trafficlens"])
        #expect(result.status == 0)
        #expect(result.output.trimmingCharacters(in: .whitespacesAndNewlines) == "trafficlens")
        #expect(result.error.isEmpty)
    }

    @Test func processRunnerReportsNonZeroStatus() async throws {
        let runner = ProcessSimulatorCommandRunner()
        let result = try await runner.run("/bin/sh", arguments: ["-c", "echo oops >&2; exit 3"])
        #expect(result.status == 3)
        #expect(result.error.contains("oops"))
    }

    @Test func processRunnerThrowsWhenExecutableIsMissing() async {
        let runner = ProcessSimulatorCommandRunner()
        await #expect(throws: (any Error).self) {
            try await runner.run("/nonexistent/trafficlens-binary", arguments: [])
        }
    }

    @Test func listDevicesThrowsCommandFailedOnNonZeroStatus() async throws {
        let runner = RecordingSimulatorRunner()
        runner.result = (1, "", "simctl exploded")
        let service = SimulatorService(runner: runner)
        let error = try await #require(throws: SimulatorError.self) {
            try await service.listDevices()
        }
        #expect(error.errorDescription == "simctl exploded")
    }

    @Test func listDevicesFallsBackToStandardOutputWhenStandardErrorIsEmpty() async throws {
        let runner = RecordingSimulatorRunner()
        runner.result = (1, "simctl exploded", "")
        let service = SimulatorService(runner: runner)
        let error = try await #require(throws: SimulatorError.self) {
            try await service.listDevices()
        }
        #expect(error.errorDescription == "simctl exploded")
    }

    @Test func listDevicesThrowsInvalidJSONForMalformedOutput() async throws {
        let runner = RecordingSimulatorRunner()
        runner.result = (0, "not json", "")
        let service = SimulatorService(runner: runner)
        let error = try await #require(throws: SimulatorError.self) {
            try await service.listDevices()
        }
        #expect(error.errorDescription?.hasPrefix("Could not read the Simulator list:") == true)
    }

    @Test func parseDevicesThrowsInvalidJSONForMalformedOutput() throws {
        let error = try #require(throws: SimulatorError.self) {
            try SimulatorService.parseDevices("not json")
        }
        #expect(error.errorDescription?.hasPrefix("Could not read the Simulator list:") == true)
    }

    @Test func parseDevicesThrowsInvalidJSONForMissingDevicesKey() throws {
        let error = try #require(throws: SimulatorError.self) {
            try SimulatorService.parseDevices("{}")
        }
        #expect(error.errorDescription?.hasPrefix("Could not read the Simulator list:") == true)
    }

    @Test func parseDevicesSortsByRuntimeThenName() throws {
        let json = """
        {
          "devices": {
            "com.apple.CoreSimulator.SimRuntime.iOS-17-0": [
              { "udid": "B", "name": "iPhone 15 Pro", "state": "Shutdown", "isAvailable": true },
              { "udid": "A", "name": "iPhone 15", "state": "Booted", "isAvailable": true }
            ],
            "com.apple.CoreSimulator.SimRuntime.iOS-16-4": [
              { "udid": "C", "name": "iPhone 14", "state": "Shutdown", "isAvailable": true }
            ]
          }
        }
        """
        let devices = try SimulatorService.parseDevices(json)
        #expect(devices.map(\.udid) == ["C", "A", "B"], "Devices must be sorted by runtime then name")
    }

    @Test(arguments: [
        ("com.apple.CoreSimulator.SimRuntime.iOS-17-0", "iOS 17.0"),
        ("com.apple.CoreSimulator.SimRuntime.iOS-16-4", "iOS 16.4"),
        ("com.apple.CoreSimulator.SimRuntime.watchOS-10-0", "watchOS 10.0"),
        ("com.apple.CoreSimulator.SimRuntime.iOS", "iOS"),
        ("iOS-17-0", "iOS 17.0")
    ])
    func runtimeNamesAreHumanReadable(_ key: String, _ expected: String) throws {
        let json = """
        {
          "devices": {
            "\(key)": [
              { "udid": "AAAA-1111", "name": "iPhone 15", "state": "Booted", "isAvailable": true }
            ]
          }
        }
        """
        let devices = try SimulatorService.parseDevices(json)
        let device = try #require(devices.first)
        #expect(device.runtime == expected, "Unexpected runtime name for \(key)")
    }

    @Test func bootThrowsCommandFailedOnNonZeroStatus() async throws {
        let runner = RecordingSimulatorRunner()
        runner.result = (1, "", "Invalid device: NOPE")
        let service = SimulatorService(runner: runner)
        let error = try await #require(throws: SimulatorError.self) {
            try await service.boot(udid: "NOPE")
        }
        #expect(error.errorDescription == "Invalid device: NOPE")
    }

    @Test func shutdownThrowsCommandFailedOnNonZeroStatus() async throws {
        let runner = RecordingSimulatorRunner()
        runner.result = (1, "", "Unable to shutdown device")
        let service = SimulatorService(runner: runner)
        let error = try await #require(throws: SimulatorError.self) {
            try await service.shutdown(udid: "AAAA-1111")
        }
        #expect(error.errorDescription == "Unable to shutdown device")
    }

    @Test func rebootStopsWhenShutdownFails() async throws {
        let runner = RecordingSimulatorRunner()
        runner.result = (1, "", "Unable to shutdown device")
        let service = SimulatorService(runner: runner)
        let error = try await #require(throws: SimulatorError.self) {
            try await service.reboot(udid: "AAAA-1111")
        }
        #expect(error.errorDescription == "Unable to shutdown device")
        #expect(runner.commands == [["simctl", "shutdown", "AAAA-1111"]], "Boot must not run after a failed shutdown")
    }

    @Test func installRootCertificateThrowsCommandFailedOnNonZeroStatus() async throws {
        let runner = RecordingSimulatorRunner()
        runner.result = (1, "", "Invalid certificate")
        let service = SimulatorService(runner: runner)
        let error = try await #require(throws: SimulatorError.self) {
            try await service.installRootCertificate(udid: "AAAA-1111", certificatePath: "/tmp/ca.pem")
        }
        #expect(error.errorDescription == "Invalid certificate")
    }

    @Test func isXcrunAvailableIsTrueWhenHelpSucceeds() async {
        let runner = RecordingSimulatorRunner()
        let service = SimulatorService(runner: runner, xcrunPath: "/bin/echo")
        let available = await service.isXcrunAvailable()
        #expect(available, "A runnable xcrun path with a zero exit status must be reported as available")
        #expect(runner.commands == [["simctl", "help"]])
    }

    @Test func isXcrunAvailableIsFalseWhenHelpFails() async {
        let runner = RecordingSimulatorRunner()
        runner.result = (1, "", "unknown command")
        let service = SimulatorService(runner: runner, xcrunPath: "/bin/echo")
        let available = await service.isXcrunAvailable()
        #expect(available == false)
    }
}
