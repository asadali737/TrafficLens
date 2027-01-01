//
//  SSLProxyingRulesTests.swift
//  ProxyCoreTests
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import Testing
@testable import ProxyCore

struct SSLProxyingRulesTests {
    // MARK: - isEnabled

    @Test func isEnabledDefaultsToTrue() {
        let rules = SSLProxyingRulesStore()
        #expect(rules.configuration.isEnabled == true)
    }

    @Test func isEnabledSetterPersists() {
        let rules = SSLProxyingRulesStore()
        rules.configuration.isEnabled = false
        #expect(rules.configuration.isEnabled == false)
        rules.configuration.isEnabled = true
        #expect(rules.configuration.isEnabled == true)
    }

    // MARK: - load / save

    @Test func loadFromMissingFileKeepsDefaults() throws {
        let rules = SSLProxyingRulesStore()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ssl-proxying-missing-\(UUID().uuidString).json")
        rules.load(from: url)
        #expect(rules.configuration.isEnabled == true, "Missing file must not change defaults")
    }

    @Test func loadFromInvalidJSONKeepsDefaults() throws {
        let rules = SSLProxyingRulesStore()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ssl-proxying-invalid-\(UUID().uuidString).json")
        try Data("not json".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        rules.load(from: url)
        #expect(rules.configuration.isEnabled == true, "Invalid JSON must not change defaults")
    }

    @Test func loadAndSaveRoundTrip() throws {
        let rules = SSLProxyingRulesStore()
        rules.configuration.isEnabled = false
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ssl-proxying-roundtrip-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        rules.save(to: url)
        let loaded = SSLProxyingRulesStore()
        loaded.load(from: url)
        #expect(loaded.configuration.isEnabled == false, "Saved state must be restored")
    }

    @Test func saveCreatesFile() throws {
        let rules = SSLProxyingRulesStore()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ssl-proxying-save-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        rules.save(to: url)
        #expect(FileManager.default.fileExists(atPath: url.path), "Save must create the file")
    }
}
