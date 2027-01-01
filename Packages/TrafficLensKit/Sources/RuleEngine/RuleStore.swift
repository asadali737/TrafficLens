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
    /// The on-disk representation of the store.
    public struct PersistedState: Codable, Sendable {
        /// Whether Map Local is enabled globally.
        public var isEnabled: Bool
        /// Path of the folder new rules use by default.
        public var defaultFolder: String
        /// The stored rules in display order.
        public var rules: [MapLocalRule]

        /// Creates a persisted state.
        /// - Parameters:
        ///   - isEnabled: Whether Map Local is enabled globally.
        ///   - defaultFolder: Path of the folder new rules use by default.
        ///   - rules: The stored rules in display order.
        public init(isEnabled: Bool, defaultFolder: String, rules: [MapLocalRule]) {
            self.isEnabled = isEnabled
            self.defaultFolder = defaultFolder
            self.rules = rules
        }
    }

    /// Mutable state protected by `state`.
    private struct State {
        /// Whether Map Local is enabled globally.
        var isEnabled: Bool
        /// Folder new rules use by default.
        var defaultFolder: URL
        /// The stored rules in display order.
        var rules: [MapLocalRule]
    }

    /// Lock protecting all mutable state.
    private let state: OSAllocatedUnfairLock<State>
    /// File the rules are persisted to.
    private let fileURL: URL
    /// Responder used to build overrides from matching rules.
    private let responder: MapLocalResponder

    /// Creates a store and loads any rules already saved on disk.
    /// - Parameters:
    ///   - fileURL: File to persist to; defaults to `defaultFileURL`.
    ///   - defaultFolder: Folder new rules use by default; defaults to `defaultFolderURL`.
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

    /// File the rules are persisted to by default, inside Application Support.
    public static var defaultFileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("TrafficLens", isDirectory: true)
            .appendingPathComponent("map-local-rules.json")
    }

    /// Folder new rules use by default, inside the user's Documents folder.
    public static var defaultFolderURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Documents", isDirectory: true)
            .appendingPathComponent("TrafficLens Map Local", isDirectory: true)
    }

    // MARK: - Persistence

    /// Loads the persisted state, replacing the in-memory rules. Duplicate
    /// patterns are dropped and the file is rewritten when that happens.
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
    /// - Parameter rules: The rules to deduplicate.
    /// - Returns: The remaining rules in their original order.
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

    /// Writes the current state to disk, creating the parent folder if needed.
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

    /// Whether Map Local is enabled globally. Setting it saves the store.
    public var isEnabled: Bool {
        get { state.withLock { $0.isEnabled } }
        set {
            state.withLock { $0.isEnabled = newValue }
            save()
        }
    }

    /// Folder new rules use by default. Setting it saves the store.
    public var defaultFolder: URL {
        get { state.withLock { $0.defaultFolder } }
        set {
            state.withLock { $0.defaultFolder = newValue }
            save()
        }
    }

    /// The stored rules in display order.
    public var rules: [MapLocalRule] {
        state.withLock { $0.rules }
    }

    /// Looks up a rule by identifier.
    /// - Parameter id: Identifier of the rule.
    /// - Returns: The rule, or `nil` when it does not exist.
    public func rule(id: UUID) -> MapLocalRule? {
        state.withLock { $0.rules.first { $0.id == id } }
    }

    /// Finds a rule that already uses the given URL pattern.
    /// - Parameters:
    ///   - pattern: The pattern to compare, matched case-insensitively after trimming.
    ///   - id: Identifier of a rule to ignore, usually the one being edited.
    /// - Returns: The conflicting rule, or `nil` when the pattern is free.
    public func rule(withPattern pattern: String, excluding id: UUID? = nil) -> MapLocalRule? {
        let normalized = pattern.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return state.withLock { state in
            state.rules.first { $0.id != id && $0.normalizedPattern == normalized }
        }
    }

    /// Reports whether another rule already uses the given URL pattern.
    /// - Parameters:
    ///   - pattern: The pattern to compare.
    ///   - id: Identifier of a rule to ignore, usually the one being edited.
    /// - Returns: `true` when a conflicting rule exists.
    public func isDuplicatePattern(_ pattern: String, excluding id: UUID? = nil) -> Bool {
        rule(withPattern: pattern, excluding: id) != nil
    }

    // MARK: - Mutations

    /// Adds a rule unless another rule already uses the same URL pattern.
    /// - Parameter rule: The rule to add.
    /// - Returns: `true` when the rule was added.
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
    /// - Parameter rule: The rule to replace, matched by identifier.
    /// - Returns: `true` when the rule was updated.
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

    /// Deletes a rule and saves the store.
    /// - Parameter id: Identifier of the rule to delete.
    public func delete(id: UUID) {
        state.withLock { $0.rules.removeAll { $0.id == id } }
        save()
    }

    /// Moves a rule to a new index. `to` is the final index after the move.
    /// - Parameters:
    ///   - from: Index of the rule to move.
    ///   - to: Final index of the rule after the move.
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

    /// Enables or disables a single rule and saves the store.
    /// - Parameters:
    ///   - id: Identifier of the rule to change.
    ///   - isEnabled: Whether the rule should be enabled.
    public func setEnabled(id: UUID, isEnabled: Bool) {
        state.withLock { state in
            guard let index = state.rules.firstIndex(where: { $0.id == id }) else { return }
            state.rules[index].isEnabled = isEnabled
        }
        save()
    }

    /// Replaces every rule with the given list, dropping duplicate patterns.
    /// - Parameter rules: The rules to store.
    public func replaceAll(_ rules: [MapLocalRule]) {
        let deduplicated = Self.deduplicated(rules)
        state.withLock { $0.rules = deduplicated }
        save()
    }

    // MARK: - Matching

    /// Finds the first enabled rule that matches the request.
    /// - Parameter request: The request to match.
    /// - Returns: The matching rule, or `nil` when Map Local is disabled or no
    ///   rule matches.
    public func matchingRule(for request: RecordedRequest) -> MapLocalRule? {
        let snapshot = state.withLock { state -> (Bool, [MapLocalRule]) in
            (state.isEnabled, state.rules)
        }
        guard snapshot.0 else { return nil }
        return snapshot.1.first { $0.matches(url: request.url, method: request.method) }
    }

    /// Produces the Map Local response for a request, if a rule matches.
    /// - Parameter request: The request to answer.
    /// - Returns: The override to send, or `nil` when no rule matches.
    public func override(for request: RecordedRequest) -> MapLocalOverride? {
        guard let rule = matchingRule(for: request) else { return nil }
        return responder.respond(rule: rule, request: request)
    }

    // MARK: - Default folder

    /// Creates the default folder on disk if it does not exist.
    /// - Returns: The default folder URL.
    @discardableResult
    public func ensureDefaultFolder() -> URL {
        let folder = defaultFolder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}
