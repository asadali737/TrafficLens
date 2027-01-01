//
//  RawHTTPTokenizer.swift
//  SyntaxKit
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation

/// Tokenizer for raw HTTP request and response text shown in the Raw tabs.
///
/// The text is tokenized exactly as captured: nothing is pretty-printed or
/// reordered. JSON bodies reuse the same token kinds as the Body view.
public enum RawHTTPTokenizer {
    /// Tokenizes raw HTTP text.
    /// - Parameter text: Raw request or response text.
    /// - Returns: Tokens in source order, with UTF-16 ranges.
    public static func tokenize(_ text: String) -> [SyntaxToken] {
        let units = Array(text.utf16)
        return tokenize(units: units)
    }

    /// Whether the body of a raw HTTP message should be tokenized as JSON.
    ///
    /// The body is treated as JSON when its `Content-Type` is `application/json`
    /// or ends in `+json`, or when the body parses as JSON.
    /// - Parameter text: Raw request or response text.
    /// - Returns: `true` when the body should use JSON token colors.
    public static func bodyIsJSON(_ text: String) -> Bool {
        bodyIsJSON(units: Array(text.utf16))
    }

    /// Whether the body of a raw HTTP message should be tokenized as JSON.
    /// - Parameter units: UTF-16 code units of the raw request or response text.
    /// - Returns: `true` when the body should use JSON token colors.
    public static func bodyIsJSON(units: [UInt16]) -> Bool {
        let count = units.count
        guard count > 0 else { return false }
        let firstLine = lineRange(units: units, from: 0)
        var index = firstLine.end
        var contentType: String?
        var bodyStart: Int?
        while index < count {
            let line = lineRange(units: units, from: index)
            if line.range.length == 0 {
                bodyStart = line.end
                break
            }
            if let header = tokenizeHeaderLine(units: units, range: line.range) {
                if header.name.lowercased() == "content-type" {
                    contentType = header.value
                }
            }
            index = line.end
        }
        guard let bodyStart, bodyStart < count else { return false }
        return isJSONBody(units: units, bodyStart: bodyStart, contentType: contentType)
    }

    /// Tokenizes a UTF-16 slice of raw HTTP text.
    ///
    /// Headers are small and tokenized in full; a JSON body is tokenized only
    /// within `range` using the tokenizer state at the slice start.
    /// - Parameters:
    ///   - units: UTF-16 code units of the full raw text.
    ///   - range: Range of `units` to tokenize.
    /// - Returns: Tokens in source order, with ranges relative to the full text.
    public static func tokenize(units: [UInt16], range: NSRange) -> [SyntaxToken] {
        tokenize(units: units, range: range, bodyIsJSON: nil)
    }

    /// Tokenizes a UTF-16 slice of raw HTTP text with a known body type.
    /// - Parameters:
    ///   - units: UTF-16 code units of the full raw text.
    ///   - range: Range of `units` to tokenize.
    ///   - bodyIsJSON: Whether the body is JSON, or `nil` to detect it.
    /// - Returns: Tokens in source order, with ranges relative to the full text.
    public static func tokenize(units: [UInt16], range: NSRange, bodyIsJSON: Bool?) -> [SyntaxToken] {
        let count = units.count
        guard count > 0 else { return [] }
        let end = min(range.location + range.length, count)
        guard end > range.location else { return [] }

        let firstLine = lineRange(units: units, from: 0)
        var tokens: [SyntaxToken] = []
        if let startLine = tokenizeStartLine(units: units, range: firstLine.range) {
            tokens = startLine.filter { intersects($0.range, range) }
        }

        var index = firstLine.end
        var contentType: String?
        var bodyStart: Int?

        var headerCount = 0
        while index < count {
            headerCount += 1
            if headerCount & 0xFF == 0, Task.isCancelled { return tokens }
            let line = lineRange(units: units, from: index)
            if line.range.length == 0 {
                bodyStart = line.end
                break
            }
            if let header = tokenizeHeaderLine(units: units, range: line.range) {
                tokens.append(contentsOf: header.tokens.filter { intersects($0.range, range) })
                if header.name.lowercased() == "content-type" {
                    contentType = header.value
                }
            }
            index = line.end
        }

        if let bodyStart, bodyStart < count, end > bodyStart {
            let isJSON = bodyIsJSON ?? isJSONBody(units: units, bodyStart: bodyStart, contentType: contentType)
            if isJSON {
                let sliceStart = max(range.location, bodyStart)
                let sliceEnd = min(end, count)
                let state = JSONTokenizer.state(units: units, from: bodyStart, to: sliceStart)
                let slice = JSONTokenizer.tokenize(
                    units: units,
                    range: NSRange(location: sliceStart, length: sliceEnd - sliceStart),
                    state: state
                )
                tokens.append(contentsOf: slice)
            }
        }
        return tokens
    }

    /// Whether two ranges overlap.
    /// - Parameters:
    ///   - lhs: First range.
    ///   - rhs: Second range.
    /// - Returns: `true` when the ranges share at least one location.
    private static func intersects(_ lhs: NSRange, _ rhs: NSRange) -> Bool {
        lhs.location < rhs.location + rhs.length && rhs.location < lhs.location + lhs.length
    }

    /// Tokenizes raw HTTP text from UTF-16 code units.
    /// - Parameter units: UTF-16 code units of the raw text.
    /// - Returns: Tokens in source order.
    public static func tokenize(units: [UInt16]) -> [SyntaxToken] {
        var tokens: [SyntaxToken] = []
        let count = units.count
        guard count > 0 else { return tokens }

        let firstLine = lineRange(units: units, from: 0)
        if let startLine = tokenizeStartLine(units: units, range: firstLine.range) {
            tokens.append(contentsOf: startLine)
        }

        var index = firstLine.end
        var contentType: String?
        var bodyStart: Int?

        var headerCount = 0
        while index < count {
            headerCount += 1
            if headerCount & 0xFF == 0, Task.isCancelled { return tokens }
            let line = lineRange(units: units, from: index)
            if line.range.length == 0 {
                bodyStart = line.end
                break
            }
            if let header = tokenizeHeaderLine(units: units, range: line.range) {
                tokens.append(contentsOf: header.tokens)
                if header.name.lowercased() == "content-type" {
                    contentType = header.value
                }
            }
            index = line.end
        }

        if let bodyStart, bodyStart < count {
            let bodyRange = NSRange(location: bodyStart, length: count - bodyStart)
            if isJSONBody(units: units, bodyStart: bodyStart, contentType: contentType) {
                tokens.append(contentsOf: JSONTokenizer.tokenize(units: units, range: bodyRange))
            }
        }
        return tokens
    }

    /// Whether a raw message body should be tokenized as JSON.
    /// - Parameters:
    ///   - units: UTF-16 code units of the raw text.
    ///   - bodyStart: Offset where the body begins.
    ///   - contentType: Declared `Content-Type` header value, if any.
    /// - Returns: `true` for a JSON content type or a body that parses as JSON.
    private static func isJSONBody(units: [UInt16], bodyStart: Int, contentType: String?) -> Bool {
        if JSONContentType.isJSON(contentType) { return true }
        let bodyLength = units.count - bodyStart
        guard bodyLength > 0 else { return false }
        if bodyLength <= 1_000_000 {
            let bodyText = String(decoding: units[bodyStart..<units.count], as: UTF16.self)
            return JSONParser.parse(bodyText) != nil
        }
        return looksLikeJSON(units: units, start: bodyStart, containersOnly: true)
    }

    /// Whether the first non-whitespace unit can start a JSON value.
    /// - Parameters:
    ///   - units: UTF-16 code units of the raw text.
    ///   - start: Offset where the body begins.
    ///   - containersOnly: Whether to accept only object and array openers.
    /// - Returns: `true` when the body starts like JSON.
    private static func looksLikeJSON(units: [UInt16], start: Int, containersOnly: Bool) -> Bool {
        var index = start
        if index < units.count, units[index] == 0xFEFF { index += 1 }
        while index < units.count {
            switch units[index] {
            case 0x20, 0x09, 0x0A, 0x0D:
                index += 1
            case 0x7B, 0x5B:
                return true
            case 0x22, 0x2D, 0x30...0x39, 0x74, 0x66, 0x6E:
                return !containersOnly
            default:
                return false
            }
        }
        return false
    }

    /// Range of a line starting at `start`, excluding its line terminator.
    /// - Parameters:
    ///   - units: UTF-16 code units of the raw text.
    ///   - start: Offset where the line begins.
    /// - Returns: The line content range and the offset just past its terminator.
    private static func lineRange(units: [UInt16], from start: Int) -> (range: NSRange, end: Int) {
        var index = start
        while index < units.count, units[index] != 0x0A, units[index] != 0x0D {
            index += 1
        }
        let contentEnd = index
        if index < units.count, units[index] == 0x0D { index += 1 }
        if index < units.count, units[index] == 0x0A { index += 1 }
        return (NSRange(location: start, length: contentEnd - start), index)
    }

    /// Tokenizes the request line or status line.
    /// - Parameters:
    ///   - units: UTF-16 code units of the raw text.
    ///   - range: Range of the first line.
    /// - Returns: Tokens for the line, or `nil` when it is not an HTTP start line.
    private static func tokenizeStartLine(units: [UInt16], range: NSRange) -> [SyntaxToken]? {
        let line = String(decoding: units[range.location..<(range.location + range.length)], as: UTF16.self)
        if line.hasPrefix("HTTP/") {
            return tokenizeStatusLine(units: units, range: range)
        }
        return tokenizeRequestLine(units: units, range: range)
    }

    /// Tokenizes a request line: method, target and protocol version.
    /// - Parameters:
    ///   - units: UTF-16 code units of the raw text.
    ///   - range: Range of the request line.
    /// - Returns: Tokens for the line, or `nil` when it is not a request line.
    private static func tokenizeRequestLine(units: [UInt16], range: NSRange) -> [SyntaxToken]? {
        let parts = splitBySpaces(units: units, range: range)
        guard parts.count >= 2 else { return nil }
        let method = String(decoding: units[parts[0].location..<(parts[0].location + parts[0].length)], as: UTF16.self)
        guard !method.isEmpty, method.allSatisfy({ ($0.isUppercase && $0.isLetter) || $0 == "-" }) else { return nil }
        var tokens: [SyntaxToken] = []
        tokens.append(SyntaxToken(range: parts[0], kind: .boolean))
        tokens.append(SyntaxToken(range: NSRange(location: parts[0].location + parts[0].length, length: parts[1].location - (parts[0].location + parts[0].length)), kind: .punctuation))
        tokens.append(SyntaxToken(range: parts[1], kind: .string))
        if parts.count >= 3 {
            tokens.append(SyntaxToken(range: NSRange(location: parts[1].location + parts[1].length, length: parts[2].location - (parts[1].location + parts[1].length)), kind: .punctuation))
            tokens.append(SyntaxToken(range: parts[2], kind: .boolean))
        }
        return tokens
    }

    /// Tokenizes a status line: protocol version, status code and reason.
    /// - Parameters:
    ///   - units: UTF-16 code units of the raw text.
    ///   - range: Range of the status line.
    /// - Returns: Tokens for the line, or `nil` when it is not a status line.
    private static func tokenizeStatusLine(units: [UInt16], range: NSRange) -> [SyntaxToken]? {
        let parts = splitBySpaces(units: units, range: range)
        guard parts.count >= 1 else { return nil }
        var tokens: [SyntaxToken] = []
        tokens.append(SyntaxToken(range: parts[0], kind: .boolean))
        if parts.count >= 2 {
            tokens.append(SyntaxToken(range: NSRange(location: parts[0].location + parts[0].length, length: parts[1].location - (parts[0].location + parts[0].length)), kind: .punctuation))
            tokens.append(SyntaxToken(range: parts[1], kind: .number))
        }
        if parts.count >= 3 {
            tokens.append(SyntaxToken(range: NSRange(location: parts[1].location + parts[1].length, length: parts[2].location - (parts[1].location + parts[1].length)), kind: .punctuation))
            let reasonStart = parts[2].location
            let reasonEnd = range.location + range.length
            if reasonEnd > reasonStart {
                tokens.append(SyntaxToken(range: NSRange(location: reasonStart, length: reasonEnd - reasonStart), kind: .string))
            }
        }
        return tokens
    }

    /// Splits a line into space-separated ranges.
    /// - Parameters:
    ///   - units: UTF-16 code units of the raw text.
    ///   - range: Range of the line.
    /// - Returns: Ranges of the non-empty parts, in order.
    private static func splitBySpaces(units: [UInt16], range: NSRange) -> [NSRange] {
        var parts: [NSRange] = []
        let end = range.location + range.length
        var index = range.location
        while index < end {
            while index < end, units[index] == 0x20 { index += 1 }
            let start = index
            while index < end, units[index] != 0x20 { index += 1 }
            if index > start {
                parts.append(NSRange(location: start, length: index - start))
            }
        }
        return parts
    }

    /// Tokenizes a header line as name, colon separator and value.
    /// - Parameters:
    ///   - units: UTF-16 code units of the raw text.
    ///   - range: Range of the header line.
    /// - Returns: Tokens and the parsed name and value, or `nil` when the line has no colon.
    private static func tokenizeHeaderLine(units: [UInt16], range: NSRange) -> (tokens: [SyntaxToken], name: String, value: String)? {
        let end = range.location + range.length
        var colon = range.location
        while colon < end, units[colon] != 0x3A { colon += 1 }
        guard colon < end else { return nil }
        let nameRange = NSRange(location: range.location, length: colon - range.location)
        let name = String(decoding: units[nameRange.location..<(nameRange.location + nameRange.length)], as: UTF16.self)
        var valueStart = colon + 1
        while valueStart < end, units[valueStart] == 0x20 || units[valueStart] == 0x09 { valueStart += 1 }
        let valueRange = NSRange(location: valueStart, length: end - valueStart)
        let value = String(decoding: units[valueStart..<end], as: UTF16.self)
        var tokens: [SyntaxToken] = []
        if nameRange.length > 0 {
            tokens.append(SyntaxToken(range: nameRange, kind: .key))
        }
        tokens.append(SyntaxToken(range: NSRange(location: colon, length: valueStart - colon), kind: .punctuation))
        if valueRange.length > 0 {
            tokens.append(SyntaxToken(range: valueRange, kind: .string))
        }
        return (tokens, name, value)
    }
}
