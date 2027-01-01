//
//  SSLProxyingRules.swift
//  ProxyCore
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import os

/// A single include or exclude rule that decides whether a host is decrypted.
public struct SSLProxyingRule: Codable, Sendable, Hashable, Identifiable {
    /// Stable identifier of the rule.
    public var id: UUID
    /// Domain, app name, or wildcard pattern using `*` and `?`.
    public var pattern: String
    /// When true the pattern matches the client app name instead of the host.
    public var isApp: Bool
    /// Whether the rule takes part in matching.
    public var isEnabled: Bool

    /// Creates a rule.
    /// - Parameters:
    ///   - id: Stable identifier of the rule.
    ///   - pattern: Domain, app name, or wildcard pattern.
    ///   - isApp: Whether the pattern matches the client app name instead of the host.
    ///   - isEnabled: Whether the rule takes part in matching.
    public init(id: UUID = UUID(), pattern: String, isApp: Bool = false, isEnabled: Bool = true) {
        self.id = id
        self.pattern = pattern
        self.isApp = isApp
        self.isEnabled = isEnabled
    }

    /// Pattern normalized for duplicate detection: trimmed and lowercased.
    public var normalizedPattern: String {
        pattern.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

/// The full set of SSL Proxying rules and the master switch.
public struct SSLProxyingConfiguration: Codable, Sendable, Equatable {
    /// Whether SSL Proxying is active at all.
    public var isEnabled: Bool
    /// Rules that allow decryption when they match.
    public var include: [SSLProxyingRule]
    /// Rules that prevent decryption when they match.
    public var exclude: [SSLProxyingRule]

    /// Creates a configuration.
    /// - Parameters:
    ///   - isEnabled: Whether SSL Proxying is active at all.
    ///   - include: Rules that allow decryption when they match.
    ///   - exclude: Rules that prevent decryption when they match.
    public init(isEnabled: Bool = true, include: [SSLProxyingRule] = [], exclude: [SSLProxyingRule] = []) {
        self.isEnabled = isEnabled
        self.include = include
        self.exclude = exclude
    }

    /// Whether any enabled rule matches on the client app name.
    public var hasAppRules: Bool {
        include.contains { $0.isApp && $0.isEnabled } || exclude.contains { $0.isApp && $0.isEnabled }
    }

    /// Returns a copy with duplicate patterns removed from each list. Rules are
    /// unique per list and per kind (domain vs app), ignoring case and
    /// surrounding whitespace. Empty patterns are kept only once so the editor
    /// can still show a single blank row.
    public func deduplicated() -> SSLProxyingConfiguration {
        var copy = self
        copy.include = Self.deduplicated(include)
        copy.exclude = Self.deduplicated(exclude)
        return copy
    }

    /// Removes duplicate rules from one list, keeping the first occurrence.
    /// - Parameter rules: Rules to deduplicate.
    /// - Returns: Rules with duplicate patterns removed.
    private static func deduplicated(_ rules: [SSLProxyingRule]) -> [SSLProxyingRule] {
        var seen = Set<String>()
        var result: [SSLProxyingRule] = []
        for rule in rules {
            let key = "\(rule.isApp ? "app" : "domain"):\(rule.normalizedPattern)"
            if seen.insert(key).inserted {
                result.append(rule)
            }
        }
        return result
    }
}

/// Matches hosts and client apps against SSL Proxying rules.
public enum SSLProxyingMatcher {
    /// Exclude wins over include. Nothing is decrypted until an include rule matches.
    /// - Parameters:
    ///   - host: Target host name of the connection.
    ///   - clientApp: Name of the app that opened the connection.
    ///   - configuration: Rules and master switch to evaluate.
    /// - Returns: `true` when the connection should be decrypted.
    public static func shouldDecrypt(host: String, clientApp: String, configuration: SSLProxyingConfiguration) -> Bool {
        guard configuration.isEnabled else { return false }
        if configuration.exclude.contains(where: { matches(rule: $0, host: host, clientApp: clientApp) }) {
            return false
        }
        return configuration.include.contains(where: { matches(rule: $0, host: host, clientApp: clientApp) })
    }

    /// Tests a single rule against a host and client app.
    /// - Parameters:
    ///   - rule: The rule to evaluate.
    ///   - host: Target host name of the connection.
    ///   - clientApp: Name of the app that opened the connection.
    /// - Returns: `true` when the rule matches.
    public static func matches(rule: SSLProxyingRule, host: String, clientApp: String) -> Bool {
        guard rule.isEnabled else { return false }
        let pattern = rule.pattern.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !pattern.isEmpty else { return false }
        let value = (rule.isApp ? clientApp : host).lowercased()
        if pattern.contains("*") || pattern.contains("?") {
            return globMatch(pattern: pattern, value: value)
        }
        if rule.isApp {
            return value == pattern
        }
        // A plain domain rule matches the host and its subdomains.
        return value == pattern || value.hasSuffix("." + pattern)
    }

    /// Matches a value against a pattern supporting `*` and `?` wildcards.
    /// - Parameters:
    ///   - pattern: Lowercased pattern containing wildcards.
    ///   - value: Lowercased value to test.
    /// - Returns: `true` when the whole value matches the pattern.
    static func globMatch(pattern: String, value: String) -> Bool {
        let patternChars = Array(pattern)
        let valueChars = Array(value)
        var previous = [Bool](repeating: false, count: valueChars.count + 1)
        previous[0] = true
        for patternChar in patternChars {
            var current = [Bool](repeating: false, count: valueChars.count + 1)
            if patternChar == "*" {
                current[0] = previous[0]
                for index in 1...valueChars.count {
                    current[index] = previous[index] || current[index - 1]
                }
            } else {
                for index in 1...valueChars.count {
                    if previous[index - 1] && (patternChar == "?" || patternChar == valueChars[index - 1]) {
                        current[index] = true
                    }
                }
            }
            previous = current
        }
        return previous[valueChars.count]
    }
}

/// Thread-safe holder for the SSL Proxying rules. The proxy reads it on every
/// CONNECT; the UI edits it and saves it to disk.
public final class SSLProxyingRulesStore: @unchecked Sendable {
    /// Lock protecting the current configuration.
    private let state = OSAllocatedUnfairLock(initialState: SSLProxyingConfiguration())

    /// Creates a store holding the given configuration.
    /// - Parameter configuration: Initial rules and master switch.
    public init(configuration: SSLProxyingConfiguration = SSLProxyingConfiguration()) {
        state.withLock { $0 = configuration }
    }

    /// The current rules and master switch.
    public var configuration: SSLProxyingConfiguration {
        get { state.withLock { $0 } }
        set { state.withLock { $0 = newValue } }
    }

    /// Decides whether a connection should be decrypted using the current rules.
    /// - Parameters:
    ///   - host: Target host name of the connection.
    ///   - clientApp: Name of the app that opened the connection.
    /// - Returns: `true` when the connection should be decrypted.
    public func shouldDecrypt(host: String, clientApp: String) -> Bool {
        SSLProxyingMatcher.shouldDecrypt(host: host, clientApp: clientApp, configuration: configuration)
    }

    /// Loads rules from a JSON file, replacing the current configuration.
    /// Duplicate rules are removed and the cleaned file is written back.
    /// - Parameter url: Location of the configuration file.
    public func load(from url: URL) {
        guard let data = try? Data(contentsOf: url),
              let configuration = try? JSONDecoder().decode(SSLProxyingConfiguration.self, from: data) else {
            return
        }
        let sanitized = configuration.deduplicated()
        state.withLock { $0 = sanitized }
        if sanitized != configuration {
            save(to: url)
        }
    }

    /// Writes the current configuration to a JSON file, creating its directory
    /// when needed.
    /// - Parameter url: Location of the configuration file.
    public func save(to url: URL) {
        let configuration = self.configuration
        let directory = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(configuration) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
