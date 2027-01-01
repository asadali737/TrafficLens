//
//  RuleStore.swift
//  RuleEngine
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import FlowStore
import os

/// Persisted Map Local rules. The proxy reads it on every request; the UI edits
/// it and saves it to disk. The first enabled matching rule wins.
public final class RuleStore: @unchecked Sendable, MapLocalProviding {
    public struct PersistedState: Codable, Sendable {
        public var isEnabled: Bool
        public var defaultFolder: String
        public var rules: [MapLocalRule]

        public init(isEnabled: Bool, defaultFolder: String, rules: [MapLocalRule]) {
            self.isEnabled = isEnabled
            self.defaultFolder = defaultFolder
            self.rules = rules
        }
    }

    private struct State {
        var isEnabled: Bool
        var defaultFolder: URL
        var rules: [MapLocalRule]
    }

    private let state: OSAllocatedUnfairLock<State>
    private let fileURL: URL
    private let responder: MapLocalResponder

    public init(fileURL: URL? = nil, defaultFolder: URL? = nil) {
        self.fileURL = fileURL ?? Self.defaultFileURL
        self.responder = MapLocalResponder()
        self.state = OSAllocatedUnfairLock(
            initialState: State(
                isEnabled: true,
                defaultFolder: defaultFolder ?? Self.defaultFolderURL,
                rules: []
            )
        )
        load()
    }

    public static var defaultFileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("TrafficLens", isDirectory: true)
            .appendingPathComponent("map-local-rules.json")
    }

    public static var defaultFolderURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Documents", isDirectory: true)
            .appendingPathComponent("TrafficLens Map Local", isDirectory: true)
    }

    // MARK: - Persistence

    public func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let persisted = try? JSONDecoder().decode(PersistedState.self, from: data) else {
            return
        }
        let folder: URL
        if persisted.defaultFolder.isEmpty {
            folder = Self.defaultFolderURL
        } else {
            folder = URL(
                fileURLWithPath: (persisted.defaultFolder as NSString).expandingTildeInPath,
                isDirectory: true
            )
        }
        let deduplicated = Self.deduplicated(persisted.rules)
        state.withLock { state in
            state.isEnabled = persisted.isEnabled
            state.defaultFolder = folder
            state.rules = deduplicated
        }
        if deduplicated.count != persisted.rules.count {
            save()
        }
    }

    /// Keeps one rule per normalized URL pattern. When duplicates exist, the
    /// first enabled rule wins; otherwise the first rule is kept.
    private static func deduplicated(_ rules: [MapLocalRule]) -> [MapLocalRule] {
        var chosen: [String: (index: Int, rule: MapLocalRule)] = [:]
        for (index, rule) in rules.enumerated() {
            let key = rule.normalizedPattern
            if let existing = chosen[key] {
                if !existing.rule.isEnabled && rule.isEnabled {
                    chosen[key] = (existing.index, rule)
                }
            } else {
                chosen[key] = (index, rule)
            }
        }
        return chosen.values.sorted { $0.index < $1.index }.map(\.rule)
    }

    public func save() {
        let persisted = state.withLock { state in
            PersistedState(
                isEnabled: state.isEnabled,
                defaultFolder: state.defaultFolder.path,
                rules: state.rules
            )
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(persisted) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }

    // MARK: - Settings

    public var isEnabled: Bool {
        get { state.withLock { $0.isEnabled } }
        set {
            state.withLock { $0.isEnabled = newValue }
            save()
        }
    }

    public var defaultFolder: URL {
        get { state.withLock { $0.defaultFolder } }
        set {
            state.withLock { $0.defaultFolder = newValue }
            save()
        }
    }

    public var rules: [MapLocalRule] {
        state.withLock { $0.rules }
    }

    public func rule(id: UUID) -> MapLocalRule? {
        state.withLock { $0.rules.first { $0.id == id } }
    }

    public func rule(withPattern pattern: String, excluding id: UUID? = nil) -> MapLocalRule? {
        let normalized = pattern.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return state.withLock { state in
            state.rules.first { $0.id != id && $0.normalizedPattern == normalized }
        }
    }

    public func isDuplicatePattern(_ pattern: String, excluding id: UUID? = nil) -> Bool {
        rule(withPattern: pattern, excluding: id) != nil
    }

    // MARK: - Mutations

    /// Adds a rule unless another rule already uses the same URL pattern.
    @discardableResult
    public func add(_ rule: MapLocalRule) -> Bool {
        let inserted: Bool = state.withLock { state in
            let normalized = rule.normalizedPattern
            if state.rules.contains(where: { $0.normalizedPattern == normalized }) {
                return false
            }
            state.rules.append(rule)
            return true
        }
        if inserted { save() }
        return inserted
    }

    /// Updates a rule unless the new URL pattern duplicates another rule.
    @discardableResult
    public func update(_ rule: MapLocalRule) -> Bool {
        let updated: Bool = state.withLock { state in
            guard let index = state.rules.firstIndex(where: { $0.id == rule.id }) else { return false }
            let normalized = rule.normalizedPattern
            if state.rules.contains(where: { $0.id != rule.id && $0.normalizedPattern == normalized }) {
                return false
            }
            state.rules[index] = rule
            return true
        }
        if updated { save() }
        return updated
    }

    public func delete(id: UUID) {
        state.withLock { $0.rules.removeAll { $0.id == id } }
        save()
    }

    /// Moves a rule to a new index. `to` is the final index after the move.
    public func move(from: Int, to: Int) {
        state.withLock { state in
            guard state.rules.indices.contains(from),
                  to >= 0,
                  to < state.rules.count,
                  from != to else { return }
            let rule = state.rules.remove(at: from)
            state.rules.insert(rule, at: to)
        }
        save()
    }

    public func setEnabled(id: UUID, isEnabled: Bool) {
        state.withLock { state in
            guard let index = state.rules.firstIndex(where: { $0.id == id }) else { return }
            state.rules[index].isEnabled = isEnabled
        }
        save()
    }

    public func replaceAll(_ rules: [MapLocalRule]) {
        let deduplicated = Self.deduplicated(rules)
        state.withLock { $0.rules = deduplicated }
        save()
    }

    // MARK: - Matching

    public func matchingRule(for request: RecordedRequest) -> MapLocalRule? {
        let snapshot = state.withLock { state -> (Bool, [MapLocalRule]) in
            (state.isEnabled, state.rules)
        }
        guard snapshot.0 else { return nil }
        return snapshot.1.first { $0.matches(url: request.url, method: request.method) }
    }

    public func override(for request: RecordedRequest) -> MapLocalOverride? {
        guard let rule = matchingRule(for: request) else { return nil }
        return responder.respond(rule: rule, request: request)
    }

    // MARK: - Default folder

    @discardableResult
    public func ensureDefaultFolder() -> URL {
        let folder = defaultFolder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}
