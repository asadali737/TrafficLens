//
//  SystemProxyControllerExtraTests.swift
//  ProxyCoreTests
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import Testing
@testable import ProxyCore

struct SystemProxyControllerExtraTests {
    // MARK: - SystemProxyError.errorDescription

    @Test(arguments: [
        (SystemProxyError.commandFailed("bad"), "Could not change the system proxy: bad"),
        (.userCancelled, "The administrator prompt was cancelled. The system proxy was not changed."),
        (.noServices, "No enabled network services were found."),
    ] as [(SystemProxyError, String)])
    func systemProxyErrorDescriptionsAreUserFacing(_ testCase: (error: SystemProxyError, expected: String)) {
        #expect(testCase.error.errorDescription == testCase.expected)
    }

    // MARK: - ProcessCommandRunner

    @Test func processCommandRunnerRunsEcho() throws {
        let runner = ProcessCommandRunner()
        let result = try runner.run("/bin/echo", arguments: ["hello"])
        #expect(result.status == 0)
        #expect(result.output.trimmingCharacters(in: .whitespacesAndNewlines) == "hello")
    }

    @Test func processCommandRunnerCapturesStderr() throws {
        let runner = ProcessCommandRunner()
        let result = try runner.run("/bin/sh", arguments: ["-c", "echo error >&2"])
        #expect(result.status == 0)
        #expect(result.error.trimmingCharacters(in: .whitespacesAndNewlines) == "error")
    }

    // MARK: - defaultBackupURL

    @Test func defaultBackupURLIsInApplicationSupport() {
        let url = SystemProxyController.defaultBackupURL
        #expect(url.path.contains("Library/Application Support"), "Backup must be in Application Support")
        #expect(url.path.contains("TrafficLens"), "Backup path must reference TrafficLens")
    }

    // MARK: - ProxySetting / ServiceProxySnapshot / SystemProxyBackup

    @Test func proxySettingStoresFields() {
        let setting = ProxySetting(enabled: true, server: "127.0.0.1", port: 8080)
        #expect(setting.enabled == true)
        #expect(setting.server == "127.0.0.1")
        #expect(setting.port == 8080)
    }

    @Test func serviceProxySnapshotStoresFields() {
        let web = ProxySetting(enabled: true, server: "127.0.0.1", port: 8080)
        let secure = ProxySetting(enabled: false, server: "", port: 0)
        let snapshot = ServiceProxySnapshot(name: "Wi-Fi", web: web, secureWeb: secure)
        #expect(snapshot.name == "Wi-Fi")
        #expect(snapshot.web == web)
        #expect(snapshot.secureWeb == secure)
    }

    @Test func systemProxyBackupStoresFields() {
        let services = [ServiceProxySnapshot(name: "Wi-Fi", web: ProxySetting(enabled: false, server: "", port: 0), secureWeb: ProxySetting(enabled: false, server: "", port: 0))]
        let backup = SystemProxyBackup(host: "127.0.0.1", port: 8080, services: services)
        #expect(backup.host == "127.0.0.1")
        #expect(backup.port == 8080)
        #expect(backup.services.count == 1)
    }
}
