//
//  SSLProxyingRules.swift
//  ProxyCore
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import os

public struct SSLProxyingRule: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    /// Domain, app name, or wildcard pattern using `*` and `?`.
    public var pattern: String
    /// When true the pattern matches the client app name instead of the host.
    public var isApp: Bool
    public var isEnabled: Bool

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

public struct SSLProxyingConfiguration: Codable, Sendable, Equatable {
    public var isEnabled: Bool
    public var include: [SSLProxyingRule]
    public var exclude: [SSLProxyingRule]

    public init(isEnabled: Bool = true, include: [SSLProxyingRule] = [], exclude: [SSLProxyingRule] = []) {
        self.isEnabled = isEnabled
        self.include = include
        self.exclude = exclude
    }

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

public enum SSLProxyingMatcher {
    /// Exclude wins over include. Nothing is decrypted until an include rule matches.
    public static func shouldDecrypt(host: String, clientApp: String, configuration: SSLProxyingConfiguration) -> Bool {
        guard configuration.isEnabled else { return false }
        if configuration.exclude.contains(where: { matches(rule: $0, host: host, clientApp: clientApp) }) {
            return false
        }
        return configuration.include.contains(where: { matches(rule: $0, host: host, clientApp: clientApp) })
    }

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
    private let state = OSAllocatedUnfairLock(initialState: SSLProxyingConfiguration())

    public init(configuration: SSLProxyingConfiguration = SSLProxyingConfiguration()) {
        state.withLock { $0 = configuration }
    }

    public var configuration: SSLProxyingConfiguration {
        get { state.withLock { $0 } }
        set { state.withLock { $0 = newValue } }
    }

    public func shouldDecrypt(host: String, clientApp: String) -> Bool {
        SSLProxyingMatcher.shouldDecrypt(host: host, clientApp: clientApp, configuration: configuration)
    }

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
