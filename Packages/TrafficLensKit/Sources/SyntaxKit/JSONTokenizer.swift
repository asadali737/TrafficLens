//
//  JSONTokenizer.swift
//  SyntaxKit
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation

/// Single-pass JSON tokenizer that produces UTF-16 ranges for text views.
public enum JSONTokenizer {
    /// Parser state carried between tokenizer calls so a slice can be tokenized
    /// with the same key/value context as the full document.
    public struct State: Sendable, Equatable {
        /// Whether the next string literal is an object key.
        public var expectingKey: Bool
        /// Open container delimiters, `{` or `[`.
        public var containerStack: [UInt16]
        /// Whether the offset falls inside a string literal.
        public var inString: Bool
        /// Whether the string literal containing the offset is an object key.
        public var stringIsKey: Bool
        /// Whether the character at the offset is escaped by a preceding backslash.
        public var escapedNext: Bool

        /// Creates a tokenizer state.
        /// - Parameters:
        ///   - expectingKey: Whether the next string is an object key.
        ///   - containerStack: Open container delimiters.
        ///   - inString: Whether the offset falls inside a string literal.
        ///   - stringIsKey: Whether that string literal is an object key.
        ///   - escapedNext: Whether the character at the offset is escaped.
        public init(
            expectingKey: Bool = false,
            containerStack: [UInt16] = [],
            inString: Bool = false,
            stringIsKey: Bool = false,
            escapedNext: Bool = false
        ) {
            self.expectingKey = expectingKey
            self.containerStack = containerStack
            self.inString = inString
            self.stringIsKey = stringIsKey
            self.escapedNext = escapedNext
        }
    }

    /// Tokenizes JSON text in a single pass.
    ///
    /// The tokenizer is tolerant: malformed or truncated input yields tokens for
    /// the parts that parse and leaves the rest uncolored.
    /// - Parameter text: JSON text to tokenize.
    /// - Returns: Tokens in source order.
    public static func tokenize(_ text: String) -> [SyntaxToken] {
        let units = Array(text.utf16)
        return tokenize(units: units, range: NSRange(location: 0, length: units.count))
    }

    /// Tokenizes a UTF-16 slice of JSON text.
    /// - Parameters:
    ///   - units: UTF-16 code units of the full text.
    ///   - range: Range of `units` to tokenize.
    /// - Returns: Tokens in source order, with ranges relative to the full text.
    public static func tokenize(units: [UInt16], range: NSRange) -> [SyntaxToken] {
        tokenize(units: units, range: range, state: State())
    }

    /// Tokenizes a UTF-16 slice of JSON text starting from a known state.
    /// - Parameters:
    ///   - units: UTF-16 code units of the full text.
    ///   - range: Range of `units` to tokenize.
    ///   - state: Parser state at `range.location`.
    /// - Returns: Tokens in source order, with ranges relative to the full text.
    public static func tokenize(units: [UInt16], range: NSRange, state: State) -> [SyntaxToken] {
        var tokens: [SyntaxToken] = []
        let end = min(range.location + range.length, units.count)
        var index = max(range.location, 0)
        var current = state

        if current.inString, index < end {
            let scanStart = current.escapedNext ? min(index + 1, end) : index
            let scan = scanStringContinuation(units: units, start: scanStart, limit: end)
            let partial = !scan.closed && end < units.count
            if scan.closed || partial {
                let kind: SyntaxTokenKind = current.stringIsKey ? .key : .string
                if scan.end > index {
                    tokens.append(SyntaxToken(range: NSRange(location: index, length: scan.end - index), kind: kind))
                }
            }
            index = scan.end
            current.inString = false
            current.stringIsKey = false
            current.escapedNext = false
            current.expectingKey = false
        }

        var steps = 0
        while index < end {
            steps += 1
            if steps & 0xFFF == 0, Task.isCancelled { break }
            let unit = units[index]
            if isWhitespace(unit) {
                index += 1
                continue
            }
            switch unit {
            case 0x7B: // {
                tokens.append(SyntaxToken(range: NSRange(location: index, length: 1), kind: .punctuation))
                current.containerStack.append(unit)
                current.expectingKey = true
                index += 1
            case 0x5B: // [
                tokens.append(SyntaxToken(range: NSRange(location: index, length: 1), kind: .punctuation))
                current.containerStack.append(unit)
                current.expectingKey = false
                index += 1
            case 0x7D, 0x5D: // } ]
                tokens.append(SyntaxToken(range: NSRange(location: index, length: 1), kind: .punctuation))
                if !current.containerStack.isEmpty { current.containerStack.removeLast() }
                current.expectingKey = false
                index += 1
            case 0x2C: // ,
                tokens.append(SyntaxToken(range: NSRange(location: index, length: 1), kind: .punctuation))
                current.expectingKey = current.containerStack.last == 0x7B
                index += 1
            case 0x3A: // :
                tokens.append(SyntaxToken(range: NSRange(location: index, length: 1), kind: .punctuation))
                current.expectingKey = false
                index += 1
            case 0x22: // "
                let scan = scanStringStatus(units: units, start: index, limit: end)
                let partial = !scan.closed && end < units.count
                if scan.closed || partial {
                    let kind: SyntaxTokenKind = current.expectingKey ? .key : .string
                    tokens.append(SyntaxToken(range: NSRange(location: index, length: scan.end - index), kind: kind))
                    current.expectingKey = false
                }
                index = scan.end
            case 0x2D, 0x30...0x39: // - or digit
                let length = scanNumberLength(units: units, start: index, limit: end)
                if length > 0 {
                    tokens.append(SyntaxToken(range: NSRange(location: index, length: length), kind: .number))
                    current.expectingKey = false
                    index += length
                } else {
                    index += 1
                }
            default:
                if let literal = scanLiteral(units: units, start: index, limit: end) {
                    tokens.append(SyntaxToken(range: NSRange(location: index, length: literal.length), kind: literal.kind))
                    index += literal.length
                    current.expectingKey = false
                } else {
                    index += 1
                }
            }
        }
        return tokens
    }

    /// Computes the tokenizer state at a UTF-16 offset without emitting tokens.
    /// - Parameters:
    ///   - units: UTF-16 code units of the full text.
    ///   - offset: Offset to compute the state at.
    /// - Returns: The parser state just before `offset`.
    public static func state(units: [UInt16], upTo offset: Int) -> State {
        state(units: units, from: 0, to: offset)
    }

    /// Computes the tokenizer state between two UTF-16 offsets without emitting tokens.
    /// - Parameters:
    ///   - units: UTF-16 code units of the full text.
    ///   - start: Offset to start scanning from.
    ///   - end: Offset to stop scanning at.
    /// - Returns: The parser state just before `end`.
    public static func state(units: [UInt16], from start: Int, to end: Int) -> State {
        var current = State()
        let end = min(max(end, 0), units.count)
        var index = min(max(start, 0), end)
        var steps = 0
        while index < end {
            steps += 1
            if steps & 0xFFF == 0, Task.isCancelled { break }
            let unit = units[index]
            if isWhitespace(unit) {
                index += 1
                continue
            }
            switch unit {
            case 0x7B:
                current.containerStack.append(unit)
                current.expectingKey = true
                index += 1
            case 0x5B:
                current.containerStack.append(unit)
                current.expectingKey = false
                index += 1
            case 0x7D, 0x5D:
                if !current.containerStack.isEmpty { current.containerStack.removeLast() }
                current.expectingKey = false
                index += 1
            case 0x2C:
                current.expectingKey = current.containerStack.last == 0x7B
                index += 1
            case 0x3A:
                current.expectingKey = false
                index += 1
            case 0x22:
                let scan = scanStringStatus(units: units, start: index, limit: end)
                index = scan.end
                if !scan.closed {
                    current.inString = true
                    current.stringIsKey = current.expectingKey
                    current.escapedNext = scan.escapedNext
                    break
                }
                current.expectingKey = false
                current.escapedNext = false
            case 0x2D, 0x30...0x39:
                let length = scanNumberLength(units: units, start: index, limit: end)
                if length > 0 {
                    index += length
                    current.expectingKey = false
                } else {
                    index += 1
                }
            default:
                if let literal = scanLiteral(units: units, start: index, limit: end) {
                    index += literal.length
                    current.expectingKey = false
                } else {
                    index += 1
                }
            }
        }
        return current
    }

    /// Whether a UTF-16 unit is JSON whitespace.
    /// - Parameter unit: UTF-16 code unit.
    /// - Returns: `true` for space, tab, line feed and carriage return.
    private static func isWhitespace(_ unit: UInt16) -> Bool {
        unit == 0x20 || unit == 0x09 || unit == 0x0A || unit == 0x0D
    }

    /// Scans the remainder of a string literal starting at `start`.
    /// - Parameters:
    ///   - units: UTF-16 code units of the full text.
    ///   - start: Index inside the string literal to start scanning at.
    ///   - limit: Exclusive end index of the tokenizable range.
    /// - Returns: The index reached, whether a closing quote was found, and
    ///   whether the next character is escaped by a trailing backslash.
    private static func scanStringContinuation(units: [UInt16], start: Int, limit: Int) -> (end: Int, closed: Bool, escapedNext: Bool) {
        var index = start
        while index < limit {
            let unit = units[index]
            if unit == 0x5C {
                if index + 1 >= limit {
                    return (limit, false, true)
                }
                index += 2
                continue
            }
            if unit == 0x22 {
                return (index + 1, true, false)
            }
            index += 1
        }
        return (limit, false, false)
    }

    /// Scans a quoted string and reports whether it closed before `limit`.
    /// - Parameters:
    ///   - units: UTF-16 code units of the full text.
    ///   - start: Index of the opening quote.
    ///   - limit: Exclusive end index of the tokenizable range.
    /// - Returns: The index reached, whether a closing quote was found, and
    ///   whether the next character is escaped by a trailing backslash.
    private static func scanStringStatus(units: [UInt16], start: Int, limit: Int) -> (end: Int, closed: Bool, escapedNext: Bool) {
        var index = start + 1
        while index < limit {
            let unit = units[index]
            if unit == 0x5C {
                if index + 1 >= limit {
                    return (limit, false, true)
                }
                index += 2
                continue
            }
            if unit == 0x22 {
                return (index + 1, true, false)
            }
            index += 1
        }
        return (limit, false, false)
    }

    /// Scans the longest valid JSON number prefix starting at a minus sign or digit.
    /// - Parameters:
    ///   - units: UTF-16 code units of the full text.
    ///   - start: Index of the first number character.
    ///   - limit: Exclusive end index of the tokenizable range.
    /// - Returns: Length of the valid number prefix, or `0` when none is valid.
    private static func scanNumberLength(units: [UInt16], start: Int, limit: Int) -> Int {
        var index = start
        if index < limit, units[index] == 0x2D { index += 1 }
        guard index < limit else { return 0 }
        if units[index] == 0x30 {
            index += 1
        } else if isDigit(units[index]) {
            index += 1
            while index < limit, isDigit(units[index]) { index += 1 }
        } else {
            return 0
        }
        if index < limit, units[index] == 0x2E {
            var fraction = index + 1
            if fraction < limit, isDigit(units[fraction]) {
                fraction += 1
                while fraction < limit, isDigit(units[fraction]) { fraction += 1 }
                index = fraction
            }
        }
        if index < limit, units[index] == 0x65 || units[index] == 0x45 {
            var exponent = index + 1
            if exponent < limit, units[exponent] == 0x2B || units[exponent] == 0x2D { exponent += 1 }
            if exponent < limit, isDigit(units[exponent]) {
                exponent += 1
                while exponent < limit, isDigit(units[exponent]) { exponent += 1 }
                index = exponent
            }
        }
        return index - start
    }

    /// Whether a UTF-16 unit is an ASCII digit.
    /// - Parameter unit: UTF-16 code unit.
    /// - Returns: `true` for `0` through `9`.
    private static func isDigit(_ unit: UInt16) -> Bool {
        unit >= 0x30 && unit <= 0x39
    }

    /// Scans a `true`, `false` or `null` literal.
    /// - Parameters:
    ///   - units: UTF-16 code units of the full text.
    ///   - start: Index of the first literal character.
    ///   - limit: Exclusive end index of the tokenizable range.
    /// - Returns: The literal length and kind, or `nil` when no literal matches.
    private static func scanLiteral(units: [UInt16], start: Int, limit: Int) -> (length: Int, kind: SyntaxTokenKind)? {
        if matches(units: units, start: start, limit: limit, literal: [0x74, 0x72, 0x75, 0x65]) {
            return (4, .boolean)
        }
        if matches(units: units, start: start, limit: limit, literal: [0x66, 0x61, 0x6C, 0x73, 0x65]) {
            return (5, .boolean)
        }
        if matches(units: units, start: start, limit: limit, literal: [0x6E, 0x75, 0x6C, 0x6C]) {
            return (4, .null)
        }
        return nil
    }

    /// Whether the units at `start` match a literal.
    /// - Parameters:
    ///   - units: UTF-16 code units of the full text.
    ///   - start: Index to compare from.
    ///   - limit: Exclusive end index of the tokenizable range.
    ///   - literal: Expected UTF-16 code units.
    /// - Returns: `true` when the literal fits within `limit` and matches.
    private static func matches(units: [UInt16], start: Int, limit: Int, literal: [UInt16]) -> Bool {
        guard start + literal.count <= limit else { return false }
        for offset in 0..<literal.count where units[start + offset] != literal[offset] {
            return false
        }
        return true
    }
}
