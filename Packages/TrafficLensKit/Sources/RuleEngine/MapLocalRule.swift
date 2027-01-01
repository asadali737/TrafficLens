//
//  MapLocalRule.swift
//  RuleEngine
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import FlowStore

/// How a Map Local rule's pattern is interpreted.
public enum MapLocalPatternKind: String, Codable, Sendable, CaseIterable, Identifiable {
    /// Glob matching with `*` and `?`.
    case wildcard
    /// Regular expression matching.
    case regex

    /// The raw value, used as the identifier.
    public var id: String { rawValue }

    /// Display name shown in the pattern kind picker.
    public var title: String {
        switch self {
        case .wildcard: return "Wildcard"
        case .regex: return "Regular Expression"
        }
    }
}

/// Where a Map Local rule gets the response it serves.
public enum MapLocalSource: String, Codable, Sendable, CaseIterable, Identifiable {
    /// Serve the edited HTTP message written in the rule editor.
    case message
    /// Serve the contents of a single local file.
    case file
    /// Serve files from a local directory, mapped by URL path.
    case directory

    /// The raw value, used as the identifier.
    public var id: String { rawValue }

    /// Display name shown in the source picker.
    public var title: String {
        switch self {
        case .message: return "Edited HTTP Message"
        case .file: return "Local File"
        case .directory: return "Local Directory"
        }
    }
}

/// A saved Map Local rule that answers matching requests without contacting the server.
public struct MapLocalRule: Codable, Sendable, Equatable, Identifiable {
    /// Stable identifier of the rule.
    public var id: UUID
    /// Whether the rule takes part in matching.
    public var isEnabled: Bool
    /// User-visible name of the rule.
    public var name: String
    /// URL pattern, interpreted according to `patternKind`.
    public var pattern: String
    /// How `pattern` is interpreted: wildcard or regular expression.
    public var patternKind: MapLocalPatternKind
    /// Whether the query string is part of the matched URL.
    public var includeQuery: Bool
    /// "Any" or a specific HTTP method.
    public var method: String
    /// Where the response content comes from.
    public var source: MapLocalSource
    /// HTTP status code served for a match.
    public var status: Int
    /// Response headers served for a match.
    public var headers: [HeaderField]
    /// Body text for the edited HTTP message source. May contain a
    /// `<FILE_URL="~/path/file.json">` line.
    public var body: String
    /// Path of the file served when `source` is `.file`.
    public var filePath: String?
    /// Path of the directory served when `source` is `.directory`.
    public var directoryPath: String?
    /// Artificial delay applied before the response is sent, in milliseconds.
    public var delayMilliseconds: Int

    /// Creates a rule.
    /// - Parameters:
    ///   - id: Stable identifier of the rule.
    ///   - isEnabled: Whether the rule takes part in matching.
    ///   - name: User-visible name of the rule.
    ///   - pattern: URL pattern, interpreted according to `patternKind`.
    ///   - patternKind: How `pattern` is interpreted.
    ///   - includeQuery: Whether the query string is part of the matched URL.
    ///   - method: "Any" or a specific HTTP method.
    ///   - source: Where the response content comes from.
    ///   - status: HTTP status code served for a match.
    ///   - headers: Response headers served for a match.
    ///   - body: Body text for the edited HTTP message source.
    ///   - filePath: Path of the file served when `source` is `.file`.
    ///   - directoryPath: Path of the directory served when `source` is `.directory`.
    ///   - delayMilliseconds: Artificial delay applied before the response is sent.
    public init(
        id: UUID = UUID(),
        isEnabled: Bool = true,
        name: String,
        pattern: String,
        patternKind: MapLocalPatternKind = .wildcard,
        includeQuery: Bool = true,
        method: String = "Any",
        source: MapLocalSource = .message,
        status: Int = 200,
        headers: [HeaderField] = [],
        body: String = "",
        filePath: String? = nil,
        directoryPath: String? = nil,
        delayMilliseconds: Int = 0
    ) {
        self.id = id
        self.isEnabled = isEnabled
        self.name = name
        self.pattern = pattern
        self.patternKind = patternKind
        self.includeQuery = includeQuery
        self.method = method
        self.source = source
        self.status = status
        self.headers = headers
        self.body = body
        self.filePath = filePath
        self.directoryPath = directoryPath
        self.delayMilliseconds = delayMilliseconds
    }

    /// Pattern normalized for duplicate detection: trimmed and lowercased.
    public var normalizedPattern: String {
        pattern.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Tests whether the rule answers a request.
    /// - Parameters:
    ///   - url: Full request URL.
    ///   - requestMethod: HTTP method of the request.
    /// - Returns: `true` when the rule is enabled and its pattern and method match.
    public func matches(url: String, method requestMethod: String) -> Bool {
        guard isEnabled else { return false }
        if method != "Any" && method.caseInsensitiveCompare(requestMethod) != .orderedSame {
            return false
        }
        let target = includeQuery ? url : Self.urlWithoutQuery(url)
        switch source {
        case .directory:
            let prefix = directoryPrefix
            return target.lowercased().hasPrefix(prefix.lowercased())
        case .message, .file:
            switch patternKind {
            case .wildcard:
                return WildcardMatcher.matches(pattern: pattern, value: target)
            case .regex:
                guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
                    return false
                }
                let range = NSRange(target.startIndex..<target.endIndex, in: target)
                return regex.firstMatch(in: target, options: [], range: range) != nil
            }
        }
    }

    /// True when the pattern is an absolute HTTPS URL.
    public var isHTTPS: Bool {
        pattern.lowercased().hasPrefix("https://")
    }

    /// Host extracted from an absolute URL pattern. Returns nil when the
    /// pattern is not an absolute URL or the host contains a wildcard.
    public var host: String? {
        let lower = pattern.lowercased()
        guard lower.hasPrefix("http://") || lower.hasPrefix("https://") else { return nil }
        guard let components = URLComponents(string: pattern),
              let host = components.host,
              !host.isEmpty else { return nil }
        if host.contains("*") || host.contains("?") { return nil }
        return host
    }

    /// The URL prefix used by directory mode. A trailing `*` is ignored.
    public var directoryPrefix: String {
        var prefix = pattern
        if let star = prefix.firstIndex(of: "*") {
            prefix = String(prefix[..<star])
        }
        if !prefix.hasSuffix("/") {
            prefix += "/"
        }
        return prefix
    }

    /// Removes the query string and fragment from a URL.
    /// - Parameter url: URL to strip.
    /// - Returns: The URL up to, but not including, `?` or `#`.
    public static func urlWithoutQuery(_ url: String) -> String {
        var result = url
        if let hash = result.firstIndex(of: "#") {
            result = String(result[..<hash])
        }
        if let question = result.firstIndex(of: "?") {
            result = String(result[..<question])
        }
        return result
    }
}

/// Glob matcher supporting `*` and `?` wildcards.
public enum WildcardMatcher {
    /// Case-insensitive glob matching with `*` (any sequence) and `?` (one character).
    public static func matches(pattern: String, value: String) -> Bool {
        let patternChars = Array(pattern.lowercased())
        let valueChars = Array(value.lowercased())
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
