//
//  RuleStoreTests.swift
//  RuleEngineTests
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import Testing
import FlowStore
import RuleEngine

/// Creates a unique temporary directory that the caller removes.
/// - Returns: URL of the created directory.
/// - Throws: An error when the directory cannot be created.
private func makeRuleTempDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("RuleStoreTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// Builds a store backed by a fresh temporary directory.
/// - Returns: The store and the directory that owns its files.
/// - Throws: An error when the directory cannot be created.
private func makeStore() throws -> (store: RuleStore, directory: URL) {
    let directory = try makeRuleTempDirectory()
    let store = RuleStore(
        fileURL: directory.appendingPathComponent("rules.json"),
        defaultFolder: directory.appendingPathComponent("folder", isDirectory: true)
    )
    return (store, directory)
}

// MARK: - Defaults

@Test func defaultFileURLPointsAtApplicationSupport() {
    let url = RuleStore.defaultFileURL
    #expect(url.lastPathComponent == "map-local-rules.json")
    #expect(url.deletingLastPathComponent().lastPathComponent == "TrafficLens")
    #expect(url.path.contains("Application Support"), "Default rules file should live in Application Support")
}

@Test func defaultFolderURLPointsAtDocuments() {
    let url = RuleStore.defaultFolderURL
    #expect(url.lastPathComponent == "TrafficLens Map Local")
    #expect(url.deletingLastPathComponent().lastPathComponent == "Documents")
}

@Test func initWithoutArgumentsUsesDefaultLocations() {
    let store = RuleStore()
    #expect(store.defaultFolder == RuleStore.defaultFolderURL)
    #expect(store.isEnabled)
}

@Test func initWithCustomFolderUsesThatFolder() throws {
    let directory = try makeRuleTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let folder = directory.appendingPathComponent("custom", isDirectory: true)

    let store = RuleStore(fileURL: directory.appendingPathComponent("rules.json"), defaultFolder: folder)
    #expect(store.defaultFolder == folder)
}

// MARK: - rule(withPattern:excluding:)

@Test func ruleWithPatternFindsMatchingRuleIgnoringCaseAndWhitespace() throws {
    let (store, directory) = try makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }

    let rule = MapLocalRule(name: "API", pattern: "https://example.com/api/*")
    store.add(rule)

    #expect(store.rule(withPattern: "https://example.com/api/*")?.id == rule.id)
    #expect(store.rule(withPattern: "  HTTPS://EXAMPLE.COM/API/*  ")?.id == rule.id)
    #expect(store.rule(withPattern: "https://example.com/other/*") == nil)
}

@Test func ruleWithPatternExcludesTheGivenIdentifier() throws {
    let (store, directory) = try makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }

    let rule = MapLocalRule(name: "API", pattern: "https://example.com/api/*")
    store.add(rule)

    #expect(store.rule(withPattern: "https://example.com/api/*", excluding: rule.id) == nil)
    #expect(store.rule(withPattern: "https://example.com/api/*", excluding: UUID())?.id == rule.id)
}

@Test func ruleWithPatternReturnsNilWhenStoreIsEmpty() throws {
    let (store, directory) = try makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }

    #expect(store.rule(withPattern: "https://example.com/api/*") == nil)
}

// MARK: - isDuplicatePattern(_:excluding:)

@Test func isDuplicatePatternReportsConflicts() throws {
    let (store, directory) = try makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }

    let rule = MapLocalRule(name: "API", pattern: "https://example.com/api/*")
    store.add(rule)

    #expect(store.isDuplicatePattern("https://example.com/api/*"))
    #expect(store.isDuplicatePattern("  HTTPS://EXAMPLE.COM/API/* "))
    #expect(store.isDuplicatePattern("https://example.com/api/*", excluding: rule.id) == false)
    #expect(store.isDuplicatePattern("https://example.com/other/*") == false)
}

// MARK: - replaceAll(_:)

@Test func replaceAllDeduplicatesPatternsKeepingTheFirstEnabledRule() throws {
    let (store, directory) = try makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }

    let disabled = MapLocalRule(isEnabled: false, name: "Disabled", pattern: "https://example.com/api/*")
    let enabled = MapLocalRule(name: "Enabled", pattern: "https://example.com/api/*")
    let other = MapLocalRule(name: "Other", pattern: "https://example.com/other/*")

    store.replaceAll([disabled, enabled, other])

    #expect(store.rules.map(\.name) == ["Enabled", "Other"], "The first enabled rule should win a duplicate pattern")
}

@Test func replaceAllKeepsTheFirstRuleWhenAllDuplicatesAreDisabled() throws {
    let (store, directory) = try makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }

    let first = MapLocalRule(isEnabled: false, name: "First", pattern: "https://example.com/api/*")
    let second = MapLocalRule(isEnabled: false, name: "Second", pattern: "https://example.com/api/*")

    store.replaceAll([first, second])

    #expect(store.rules.map(\.name) == ["First"])
}

@Test func replaceAllPreservesOriginalOrder() throws {
    let (store, directory) = try makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }

    let a = MapLocalRule(name: "A", pattern: "https://example.com/a")
    let b = MapLocalRule(name: "B", pattern: "https://example.com/b")
    let c = MapLocalRule(name: "C", pattern: "https://example.com/c")

    store.replaceAll([a, b, c])

    #expect(store.rules.map(\.name) == ["A", "B", "C"])
}

@Test func replaceAllPersistsToDisk() throws {
    let (store, directory) = try makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }

    store.replaceAll([MapLocalRule(name: "Persisted", pattern: "https://example.com/persisted")])

    let reloaded = RuleStore(
        fileURL: directory.appendingPathComponent("rules.json"),
        defaultFolder: directory
    )
    #expect(reloaded.rules.map(\.name) == ["Persisted"])
}

@Test func replaceAllWithEmptyListClearsRules() throws {
    let (store, directory) = try makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }

    store.add(MapLocalRule(name: "Rule", pattern: "https://example.com/rule"))
    store.replaceAll([])
    #expect(store.rules.isEmpty)
}

// MARK: - Loading

@Test func loadUsesDefaultFolderWhenPersistedFolderIsEmpty() throws {
    let directory = try makeRuleTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let fileURL = directory.appendingPathComponent("rules.json")

    let persisted = RuleStore.PersistedState(isEnabled: false, defaultFolder: "", rules: [])
    try JSONEncoder().encode(persisted).write(to: fileURL)

    let store = RuleStore(fileURL: fileURL, defaultFolder: directory)
    #expect(store.defaultFolder == RuleStore.defaultFolderURL)
    #expect(store.isEnabled == false)
}

@Test func loadExpandsTildeInPersistedFolder() throws {
    let directory = try makeRuleTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let fileURL = directory.appendingPathComponent("rules.json")

    let persisted = RuleStore.PersistedState(isEnabled: true, defaultFolder: "~/Documents/MapLocal", rules: [])
    try JSONEncoder().encode(persisted).write(to: fileURL)

    let store = RuleStore(fileURL: fileURL, defaultFolder: directory)
    #expect(store.defaultFolder.path.hasPrefix("/"), "Tilde paths should be expanded to an absolute path")
    #expect(store.defaultFolder.path.hasSuffix("Documents/MapLocal"))
}

@Test func loadIgnoresMissingFile() throws {
    let directory = try makeRuleTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }

    let store = RuleStore(fileURL: directory.appendingPathComponent("absent.json"), defaultFolder: directory)
    #expect(store.rules.isEmpty)
    #expect(store.isEnabled)
}

// MARK: - Mutations

@Test func addRejectsDuplicatePatterns() throws {
    let (store, directory) = try makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }

    #expect(store.add(MapLocalRule(name: "First", pattern: "https://example.com/api/*")))
    #expect(store.add(MapLocalRule(name: "Duplicate", pattern: "  HTTPS://EXAMPLE.COM/API/*  ")) == false)
    #expect(store.rules.map(\.name) == ["First"])
}

@Test func updateRejectsUnknownIdentifier() throws {
    let (store, directory) = try makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }

    #expect(store.update(MapLocalRule(name: "Ghost", pattern: "https://example.com/ghost")) == false)
}

@Test func moveIgnoresOutOfRangeIndexes() throws {
    let (store, directory) = try makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }

    let a = MapLocalRule(name: "A", pattern: "https://example.com/a")
    let b = MapLocalRule(name: "B", pattern: "https://example.com/b")
    store.add(a)
    store.add(b)

    store.move(from: 5, to: 0)
    store.move(from: 0, to: 5)
    store.move(from: 0, to: 0)
    #expect(store.rules.map(\.name) == ["A", "B"])
}

@Test func setEnabledIgnoresUnknownIdentifier() throws {
    let (store, directory) = try makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }

    let rule = MapLocalRule(name: "Rule", pattern: "https://example.com/rule")
    store.add(rule)
    store.setEnabled(id: UUID(), isEnabled: false)
    #expect(store.rule(id: rule.id)?.isEnabled == true)
}

@Test func matchingRuleReturnsNilWhenDisabled() throws {
    let (store, directory) = try makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }

    store.add(MapLocalRule(name: "Rule", pattern: "https://example.com/*", body: "mapped"))
    let request = RecordedRequest(method: "GET", url: "https://example.com/a", protocolVersion: "HTTP/1.1", headers: [])

    #expect(store.matchingRule(for: request)?.name == "Rule")
    store.isEnabled = false
    #expect(store.matchingRule(for: request) == nil)
}

@Test func overrideReturnsNilWhenNoRuleMatches() throws {
    let (store, directory) = try makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }

    store.add(MapLocalRule(name: "Rule", pattern: "https://example.com/*", body: "mapped"))
    let request = RecordedRequest(method: "GET", url: "https://other.test/a", protocolVersion: "HTTP/1.1", headers: [])
    #expect(store.override(for: request) == nil)
}
