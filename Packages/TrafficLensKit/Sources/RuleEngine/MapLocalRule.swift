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

public enum MapLocalSource: String, Codable, Sendable, CaseIterable, Identifiable {
    case message
    case file
    case directory

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .message: return "Edited HTTP Message"
        case .file: return "Local File"
        case .directory: return "Local Directory"
        }
    }
}

public struct MapLocalRule: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var isEnabled: Bool
    public var name: String
    public var pattern: String
    public var patternKind: MapLocalPatternKind
    public var includeQuery: Bool
    /// "Any" or a specific HTTP method.
    public var method: String
    public var source: MapLocalSource
    public var status: Int
    public var headers: [HeaderField]
    /// Body text for the edited HTTP message source. May contain a
    /// `<FILE_URL="~/path/file.json">` line.
    public var body: String
    public var filePath: String?
    public var directoryPath: String?
    public var delayMilliseconds: Int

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
