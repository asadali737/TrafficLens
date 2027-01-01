//
//  MapLocalMessageCodec.swift
//  RuleEngine
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import FlowStore

/// A response written as one HTTP message: status line, headers and body.
public struct MapLocalMessage: Sendable, Equatable {
    /// HTTP status code of the response.
    public var status: Int
    /// Reason phrase shown after the status code.
    public var reason: String
    /// Response headers in the order they were written.
    public var headers: [HeaderField]
    /// Response body text.
    public var body: String

    /// Creates a message from its parts.
    /// - Parameters:
    ///   - status: HTTP status code.
    ///   - reason: Reason phrase.
    ///   - headers: Response headers.
    ///   - body: Response body text.
    public init(status: Int, reason: String, headers: [HeaderField], body: String) {
        self.status = status
        self.reason = reason
        self.headers = headers
        self.body = body
    }
}

/// Reasons a Map Local message could not be decoded.
public enum MapLocalMessageError: Error, LocalizedError, Equatable {
    /// The text had no status line.
    case missingStatusLine
    /// The status line was not an HTTP status line.
    case invalidStatusLine(String)
    /// The status code was not a number from 100 to 599.
    case invalidStatusCode(String)
    /// A header line had no `Name: Value` form.
    case invalidHeader(String)

    /// A message describing the failure to the user.
    public var errorDescription: String? {
        switch self {
        case .missingStatusLine:
            return "The message needs a status line such as HTTP/1.1 200 OK."
        case .invalidStatusLine(let line):
            return "Invalid status line: \(line)"
        case .invalidStatusCode(let value):
            return "Status code must be a number from 100 to 599, not \(value)."
        case .invalidHeader(let line):
            return "Invalid header line: \(line)"
        }
    }
}

/// Encodes and decodes the single HTTP message shown in the Map Local editor.
public enum MapLocalMessageCodec {
    /// Renders a message as HTTP text with a status line, headers and body.
    /// - Parameters:
    ///   - status: HTTP status code.
    ///   - reason: Reason phrase; the standard phrase is used when empty.
    ///   - headers: Headers to write after the status line.
    ///   - body: Body text appended after a blank line.
    /// - Returns: The message as HTTP text.
    public static func encode(status: Int, reason: String, headers: [HeaderField], body: String) -> String {
        var lines: [String] = []
        let reasonText = reason.isEmpty ? HTTPReasonPhrase.reason(for: status) : reason
        lines.append(reasonText.isEmpty ? "HTTP/1.1 \(status)" : "HTTP/1.1 \(status) \(reasonText)")
        for header in headers {
            lines.append("\(header.name): \(header.value)")
        }
        return lines.joined(separator: "\n") + "\n\n" + body
    }

    /// Parses HTTP text into a message.
    /// - Parameter text: HTTP text with a status line, headers and optional body.
    /// - Returns: The parsed message.
    /// - Throws: `MapLocalMessageError` when the status line, status code or a header is invalid.
    public static func decode(_ text: String) throws -> MapLocalMessage {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        let head: String
        let body: String
        if let range = normalized.range(of: "\n\n") {
            head = String(normalized[..<range.lowerBound])
            body = String(normalized[range.upperBound...])
        } else {
            head = normalized
            body = ""
        }
        let lines = head.components(separatedBy: "\n")
        guard let statusLine = lines.first, !statusLine.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw MapLocalMessageError.missingStatusLine
        }
        let parts = statusLine.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true).map(String.init)
        guard parts.count >= 2, parts[0].uppercased().hasPrefix("HTTP/") else {
            throw MapLocalMessageError.invalidStatusLine(statusLine)
        }
        guard let status = Int(parts[1]), (100...599).contains(status) else {
            throw MapLocalMessageError.invalidStatusCode(parts.count >= 2 ? parts[1] : "")
        }
        let reason = parts.count >= 3 ? parts[2] : HTTPReasonPhrase.reason(for: status)
        var headers: [HeaderField] = []
        for line in lines.dropFirst() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            guard let colon = line.firstIndex(of: ":") else {
                throw MapLocalMessageError.invalidHeader(line)
            }
            let name = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else {
                throw MapLocalMessageError.invalidHeader(line)
            }
            headers.append(HeaderField(name: name, value: value))
        }
        return MapLocalMessage(status: status, reason: reason, headers: headers, body: body)
    }

    /// Returns the path from a `<FILE_URL="...">` line in the body, if present.
    /// - Parameter body: Body text to scan line by line.
    /// - Returns: The first non-empty file path, or `nil` when no line matches.
    public static func fileURL(in body: String) -> String? {
        for rawLine in body.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("<FILE_URL=\""), line.hasSuffix("\">") else { continue }
            let start = line.index(line.startIndex, offsetBy: "<FILE_URL=\"".count)
            let end = line.index(line.endIndex, offsetBy: -2)
            let path = String(line[start..<end]).trimmingCharacters(in: .whitespaces)
            if !path.isEmpty { return path }
        }
        return nil
    }
}

/// JSON validation and formatting for the Map Local body editor.
public enum JSONBodyValidator {
    /// Returns nil when the text is empty or valid JSON, otherwise a message.
    /// - Parameter text: Body text to check.
    /// - Returns: A user-facing error message, or `nil` when the text is acceptable.
    public static func validate(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let data = trimmed.data(using: .utf8) else { return "The body is not valid UTF-8." }
        do {
            _ = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
            return nil
        } catch {
            return "Invalid JSON: \(error.localizedDescription)"
        }
    }

    /// Pretty-prints JSON text.
    /// - Parameter text: Body text to format.
    /// - Returns: The indented JSON text, or `nil` when the text is empty or not valid JSON.
    public static func format(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return nil }
        guard let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return nil }
        guard let pretty = try? JSONSerialization.data(
            withJSONObject: object,
            options: [.prettyPrinted, .withoutEscapingSlashes]
        ) else { return nil }
        return String(data: pretty, encoding: .utf8)
    }

    /// Whether the text starts with `{` or `[` after trimming whitespace.
    /// - Parameter text: Body text to inspect.
    /// - Returns: `true` when the first non-whitespace character opens a JSON object or array.
    public static func looksLikeJSON(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return false }
        return first == "{" || first == "["
    }
}
