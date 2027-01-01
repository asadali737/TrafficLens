//
//  RequestValidator.swift
//  RequestSender
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import FlowStore

/// A validation failure for a request draft, tagged with the field that failed.
public struct RequestValidationError: Error, LocalizedError, Sendable, Equatable {
    /// The part of the draft that failed validation.
    public enum Field: String, Sendable {
        /// The request URL.
        case url
        /// A header name.
        case headerName
        /// A header value.
        case headerValue
        /// The raw request text as a whole.
        case raw
    }

    /// The part of the draft that failed validation.
    public var field: Field
    /// Human-readable description of the failure.
    public var message: String

    /// Creates a validation error.
    /// - Parameters:
    ///   - field: The part of the draft that failed validation.
    ///   - message: Human-readable description of the failure.
    public init(field: Field, message: String) {
        self.field = field
        self.message = message
    }

    /// The failure message, used as the localized description.
    public var errorDescription: String? { message }
}

/// Validates request drafts and converts between drafts and raw HTTP text.
public enum RequestValidator {
    /// Validates the URL and every header of a draft.
    /// - Parameter draft: The draft to validate.
    /// - Throws: `RequestValidationError` for the first invalid field.
    public static func validate(_ draft: RequestDraft) throws {
        try validateURL(draft.url)
        for header in draft.headers {
            try validateHeaderName(header.name)
            try validateHeaderValue(header.value)
        }
    }

    /// Checks that the URL is an absolute HTTP or HTTPS URL with a host.
    /// - Parameter url: The URL text to check.
    /// - Throws: `RequestValidationError` with the `.url` field when invalid.
    public static func validateURL(_ url: String) throws {
        guard let components = URLComponents(string: url),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty else {
            throw RequestValidationError(field: .url, message: "Enter a valid http:// or https:// URL with a host.")
        }
    }

    /// Checks that the header name is non-empty and uses only HTTP token characters.
    /// - Parameter name: The header name to check.
    /// - Throws: `RequestValidationError` with the `.headerName` field when invalid.
    public static func validateHeaderName(_ name: String) throws {
        guard !name.isEmpty else {
            throw RequestValidationError(field: .headerName, message: "Header name cannot be empty.")
        }
        let allowed = CharacterSet(charactersIn: "!#$%&'*+-.^_`|~0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ")
        guard name.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            throw RequestValidationError(
                field: .headerName,
                message: "Invalid header name “\(name)”. Use letters, digits and !#$%&'*+-.^_`|~ only."
            )
        }
    }

    /// Checks that the header value contains no line breaks.
    /// - Parameter value: The header value to check.
    /// - Throws: `RequestValidationError` with the `.headerValue` field when invalid.
    public static func validateHeaderValue(_ value: String) throws {
        let hasLineBreak = value.unicodeScalars.contains { $0.value == 13 || $0.value == 10 }
        guard !hasLineBreak else {
            throw RequestValidationError(field: .headerValue, message: "Header values cannot contain line breaks.")
        }
    }

    /// Parses the Raw tab into a draft. Throws a `.raw` error pointing at the
    /// first invalid line.
    /// - Parameters:
    ///   - raw: The raw HTTP request text.
    ///   - originalFlowID: Identifier of the flow the draft was created from, if any.
    /// - Returns: A draft built from the parsed request line, headers and body.
    /// - Throws: `RequestValidationError` with the `.raw` field when a line is invalid.
    public static func parseRaw(_ raw: String, originalFlowID: Int?) throws -> RequestDraft {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        guard let first = lines.first, !first.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw RequestValidationError(field: .raw, message: "The raw request is empty.")
        }
        let requestLine = first.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true).map(String.init)
        guard requestLine.count >= 2 else {
            throw RequestValidationError(field: .raw, message: "The first line must be: METHOD URL HTTP/1.1")
        }
        let method = requestLine[0]
        let url = requestLine[1]
        try validateURL(url)

        var headers: [HeaderField] = []
        var bodyStartIndex: Int?
        for index in 1..<lines.count {
            let line = lines[index]
            if line.isEmpty {
                bodyStartIndex = index + 1
                break
            }
            guard let colon = line.firstIndex(of: ":") else {
                throw RequestValidationError(field: .raw, message: "Header line \(index + 1) is missing a colon: \(line)")
            }
            let name = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            let value = String(line.dropFirst(line.distance(from: line.startIndex, to: colon) + 1))
                .trimmingCharacters(in: .whitespaces)
            do {
                try validateHeaderName(name)
                try validateHeaderValue(value)
            } catch let error as RequestValidationError {
                throw RequestValidationError(field: .raw, message: "Header line \(index + 1): \(error.message)")
            }
            headers.append(HeaderField(name: name, value: value))
        }

        var body: Data?
        if let bodyStartIndex, bodyStartIndex < lines.count {
            let bodyText = lines[bodyStartIndex...].joined(separator: "\n")
            body = bodyText.isEmpty ? nil : Data(bodyText.utf8)
        } else {
            body = nil
        }
        return RequestDraft(
            method: method,
            url: url,
            headers: headers,
            body: body,
            bodyMode: body == nil ? .none : .raw,
            originalFlowID: originalFlowID
        )
    }

    /// Renders a draft as raw HTTP text for the Raw tab.
    /// - Parameter draft: The draft to render.
    /// - Returns: The request line, headers and body joined with CRLF line endings.
    public static func rawString(for draft: RequestDraft) -> String {
        var lines = ["\(draft.method) \(draft.url) HTTP/1.1"]
        for header in draft.headers {
            lines.append("\(header.name): \(header.value)")
        }
        lines.append("")
        if let body = draft.body, !body.isEmpty {
            if let text = String(data: body, encoding: .utf8) {
                lines.append(text)
            } else {
                lines.append("<\(body.count) bytes of binary data>")
            }
        }
        return lines.joined(separator: "\r\n")
    }
}
