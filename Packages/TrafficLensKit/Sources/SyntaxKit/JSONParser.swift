//
//  JSONParser.swift
//  SyntaxKit
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation

/// A member of a JSON object, preserving source order and duplicate keys.
public struct JSONMember: Sendable, Equatable {
    /// Decoded key text.
    public let key: String
    /// Raw key literal including quotes.
    public let keyRaw: String
    /// Member value.
    public let value: JSONValue

    /// Creates an object member.
    /// - Parameters:
    ///   - key: Decoded key text.
    ///   - keyRaw: Raw key literal including quotes.
    ///   - value: Member value.
    public init(key: String, keyRaw: String, value: JSONValue) {
        self.key = key
        self.keyRaw = keyRaw
        self.value = value
    }
}

/// A parsed JSON value that keeps source order, duplicate keys and number text.
public enum JSONValue: Sendable, Equatable {
    /// Object with members in source order.
    case object([JSONMember])
    /// Array of values in source order.
    case array([JSONValue])
    /// String with its raw literal and decoded text.
    case string(raw: String, decoded: String)
    /// Number with its original literal text.
    case number(String)
    /// Boolean literal.
    case bool(Bool)
    /// Null literal.
    case null
}

/// Errors thrown while parsing JSON.
public enum JSONParseError: Error, Equatable {
    /// Input ended before a value was complete.
    case unexpectedEnd
    /// A character was not valid at this position.
    case unexpectedCharacter
    /// A number literal was malformed.
    case invalidNumber
    /// A string escape was not recognised.
    case invalidEscape
    /// A `\u` escape was malformed or held an invalid surrogate.
    case invalidUnicodeEscape
    /// Extra characters followed the root value.
    case trailingCharacters
    /// Nesting exceeded the parser depth limit.
    case tooDeep
}

/// Order-preserving JSON parser used for display and syntax highlighting.
public enum JSONParser {
    /// Maximum nesting depth accepted before parsing fails.
    public static let maxDepth = 512

    /// Parses JSON bytes as UTF-8.
    /// - Parameter data: Raw JSON bytes, including bare fragments.
    /// - Returns: The parsed value, or `nil` when the data is not valid JSON.
    public static func parse(_ data: Data) -> JSONValue? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        return parse(text)
    }

    /// Parses JSON bytes as UTF-8, tolerating invalid byte sequences.
    /// - Parameter data: Raw JSON bytes, including bare fragments.
    /// - Returns: The parsed value, or `nil` when the data is not valid JSON.
    public static func parseLossy(_ data: Data) -> JSONValue? {
        parse(String(decoding: data, as: UTF8.self))
    }

    /// Parses JSON text.
    /// - Parameter text: JSON text, including bare fragments.
    /// - Returns: The parsed value, or `nil` when the text is not valid JSON.
    public static func parse(_ text: String) -> JSONValue? {
        parse(units: Array(text.utf16))
    }

    /// Parses JSON from UTF-16 code units.
    /// - Parameter units: UTF-16 code units of the JSON text.
    /// - Returns: The parsed value, or `nil` when the units are not valid JSON.
    public static func parse(units: [UInt16]) -> JSONValue? {
        var parser = Parser(units: units)
        if units.first == 0xFEFF { parser.index = 1 }
        do {
            let value = try parser.parseValue(depth: 0)
            parser.skipWhitespace()
            guard parser.index == units.count else { return nil }
            return value
        } catch {
            return nil
        }
    }

    /// Recursive-descent parser over UTF-16 code units.
    private struct Parser {
        /// UTF-16 code units being parsed.
        let units: [UInt16]
        /// Current read position.
        var index = 0

        /// Creates a parser over the given units.
        /// - Parameter units: UTF-16 code units.
        init(units: [UInt16]) {
            self.units = units
        }

        /// Advances past JSON whitespace.
        mutating func skipWhitespace() {
            while index < units.count, isWhitespace(units[index]) {
                index += 1
            }
        }

        /// Parses a value at the current position.
        /// - Parameter depth: Current nesting depth.
        /// - Returns: The parsed value.
        /// - Throws: A `JSONParseError` when the value is malformed.
        mutating func parseValue(depth: Int) throws -> JSONValue {
            guard depth <= JSONParser.maxDepth else { throw JSONParseError.tooDeep }
            skipWhitespace()
            guard index < units.count else { throw JSONParseError.unexpectedEnd }
            switch units[index] {
            case 0x7B: // {
                return try parseObject(depth: depth)
            case 0x5B: // [
                return try parseArray(depth: depth)
            case 0x22: // "
                let string = try parseString()
                return .string(raw: string.raw, decoded: string.decoded)
            case 0x74: // t
                try expectLiteral([0x74, 0x72, 0x75, 0x65])
                return .bool(true)
            case 0x66: // f
                try expectLiteral([0x66, 0x61, 0x6C, 0x73, 0x65])
                return .bool(false)
            case 0x6E: // n
                try expectLiteral([0x6E, 0x75, 0x6C, 0x6C])
                return .null
            case 0x2D, 0x30...0x39: // - or digit
                return try parseNumber()
            default:
                throw JSONParseError.unexpectedCharacter
            }
        }

        /// Parses an object, preserving member order and duplicates.
        /// - Parameter depth: Current nesting depth.
        /// - Returns: An object value.
        /// - Throws: A `JSONParseError` when the object is malformed.
        mutating func parseObject(depth: Int) throws -> JSONValue {
            index += 1
            skipWhitespace()
            var members: [JSONMember] = []
            if index < units.count, units[index] == 0x7D {
                index += 1
                return .object(members)
            }
            while true {
                skipWhitespace()
                guard index < units.count, units[index] == 0x22 else {
                    throw JSONParseError.unexpectedCharacter
                }
                let key = try parseString()
                skipWhitespace()
                guard index < units.count, units[index] == 0x3A else {
                    throw JSONParseError.unexpectedCharacter
                }
                index += 1
                let value = try parseValue(depth: depth + 1)
                members.append(JSONMember(key: key.decoded, keyRaw: key.raw, value: value))
                skipWhitespace()
                guard index < units.count else { throw JSONParseError.unexpectedEnd }
                if units[index] == 0x2C {
                    index += 1
                    continue
                }
                if units[index] == 0x7D {
                    index += 1
                    return .object(members)
                }
                throw JSONParseError.unexpectedCharacter
            }
        }

        /// Parses an array.
        /// - Parameter depth: Current nesting depth.
        /// - Returns: An array value.
        /// - Throws: A `JSONParseError` when the array is malformed.
        mutating func parseArray(depth: Int) throws -> JSONValue {
            index += 1
            skipWhitespace()
            var values: [JSONValue] = []
            if index < units.count, units[index] == 0x5D {
                index += 1
                return .array(values)
            }
            while true {
                let value = try parseValue(depth: depth + 1)
                values.append(value)
                skipWhitespace()
                guard index < units.count else { throw JSONParseError.unexpectedEnd }
                if units[index] == 0x2C {
                    index += 1
                    continue
                }
                if units[index] == 0x5D {
                    index += 1
                    return .array(values)
                }
                throw JSONParseError.unexpectedCharacter
            }
        }

        /// Parses a quoted string, decoding escapes and surrogate pairs.
        /// - Returns: The raw literal and decoded text.
        /// - Throws: A `JSONParseError` when the string is malformed.
        mutating func parseString() throws -> (raw: String, decoded: String) {
            index += 1
            var rawUnits: [UInt16] = [0x22]
            var scalars: [UnicodeScalar] = []
            while index < units.count {
                let unit = units[index]
                if unit == 0x22 {
                    rawUnits.append(unit)
                    index += 1
                    let raw = String(decoding: rawUnits, as: UTF16.self)
                    let decoded = String(String.UnicodeScalarView(scalars))
                    return (raw, decoded)
                }
                if unit == 0x5C {
                    rawUnits.append(unit)
                    index += 1
                    guard index < units.count else { throw JSONParseError.unexpectedEnd }
                    let escape = units[index]
                    rawUnits.append(escape)
                    index += 1
                    switch escape {
                    case 0x22: scalars.append("\"")
                    case 0x5C: scalars.append("\\")
                    case 0x2F: scalars.append("/")
                    case 0x62: scalars.append("\u{08}")
                    case 0x66: scalars.append("\u{0C}")
                    case 0x6E: scalars.append("\n")
                    case 0x72: scalars.append("\r")
                    case 0x74: scalars.append("\t")
                    case 0x75:
                        let code = try readHex4(into: &rawUnits)
                        if code >= 0xD800 && code <= 0xDBFF {
                            guard index + 1 < units.count, units[index] == 0x5C, units[index + 1] == 0x75 else {
                                throw JSONParseError.invalidUnicodeEscape
                            }
                            rawUnits.append(0x5C)
                            rawUnits.append(0x75)
                            index += 2
                            let low = try readHex4(into: &rawUnits)
                            guard low >= 0xDC00 && low <= 0xDFFF else {
                                throw JSONParseError.invalidUnicodeEscape
                            }
                            let value = 0x10000 + ((UInt32(code) - 0xD800) << 10) + (UInt32(low) - 0xDC00)
                            guard let scalar = UnicodeScalar(value) else {
                                throw JSONParseError.invalidUnicodeEscape
                            }
                            scalars.append(scalar)
                        } else if code >= 0xDC00 && code <= 0xDFFF {
                            throw JSONParseError.invalidUnicodeEscape
                        } else {
                            guard let scalar = UnicodeScalar(code) else {
                                throw JSONParseError.invalidUnicodeEscape
                            }
                            scalars.append(scalar)
                        }
                    default:
                        throw JSONParseError.invalidEscape
                    }
                    continue
                }
                rawUnits.append(unit)
                if unit >= 0xD800 && unit <= 0xDBFF {
                    guard index + 1 < units.count else { throw JSONParseError.unexpectedEnd }
                    let low = units[index + 1]
                    guard low >= 0xDC00 && low <= 0xDFFF else {
                        throw JSONParseError.invalidUnicodeEscape
                    }
                    let value = 0x10000 + ((UInt32(unit) - 0xD800) << 10) + (UInt32(low) - 0xDC00)
                    guard let scalar = UnicodeScalar(value) else {
                        throw JSONParseError.invalidUnicodeEscape
                    }
                    scalars.append(scalar)
                    rawUnits.append(low)
                    index += 2
                } else if unit >= 0xDC00 && unit <= 0xDFFF {
                    throw JSONParseError.invalidUnicodeEscape
                } else {
                    guard let scalar = UnicodeScalar(unit) else {
                        throw JSONParseError.invalidUnicodeEscape
                    }
                    scalars.append(scalar)
                    index += 1
                }
            }
            throw JSONParseError.unexpectedEnd
        }

        /// Reads four hexadecimal digits into the raw literal buffer.
        /// - Parameter rawUnits: Raw literal units collected so far.
        /// - Returns: The decoded 16-bit value.
        /// - Throws: A `JSONParseError` when the digits are missing or invalid.
        mutating func readHex4(into rawUnits: inout [UInt16]) throws -> UInt16 {
            guard index + 4 <= units.count else { throw JSONParseError.unexpectedEnd }
            var value: UInt16 = 0
            for _ in 0..<4 {
                let unit = units[index]
                let digit: UInt16
                switch unit {
                case 0x30...0x39: digit = unit - 0x30
                case 0x41...0x46: digit = unit - 0x41 + 10
                case 0x61...0x66: digit = unit - 0x61 + 10
                default: throw JSONParseError.invalidUnicodeEscape
                }
                value = value * 16 + digit
                rawUnits.append(unit)
                index += 1
            }
            return value
        }

        /// Parses a JSON number, keeping its original literal text.
        /// - Returns: A number value.
        /// - Throws: A `JSONParseError` when the number is malformed.
        mutating func parseNumber() throws -> JSONValue {
            let start = index
            if units[index] == 0x2D {
                index += 1
            }
            guard index < units.count else { throw JSONParseError.invalidNumber }
            if units[index] == 0x30 {
                index += 1
            } else if units[index] >= 0x31 && units[index] <= 0x39 {
                index += 1
                while index < units.count, isDigit(units[index]) { index += 1 }
            } else {
                throw JSONParseError.invalidNumber
            }
            if index < units.count, units[index] == 0x2E {
                index += 1
                guard index < units.count, isDigit(units[index]) else { throw JSONParseError.invalidNumber }
                while index < units.count, isDigit(units[index]) { index += 1 }
            }
            if index < units.count, units[index] == 0x65 || units[index] == 0x45 {
                index += 1
                if index < units.count, units[index] == 0x2B || units[index] == 0x2D { index += 1 }
                guard index < units.count, isDigit(units[index]) else { throw JSONParseError.invalidNumber }
                while index < units.count, isDigit(units[index]) { index += 1 }
            }
            let raw = String(decoding: units[start..<index], as: UTF16.self)
            return .number(raw)
        }

        /// Consumes an exact literal.
        /// - Parameter literal: Expected UTF-16 code units.
        /// - Throws: A `JSONParseError` when the literal does not match.
        mutating func expectLiteral(_ literal: [UInt16]) throws {
            guard index + literal.count <= units.count else { throw JSONParseError.unexpectedEnd }
            for offset in 0..<literal.count where units[index + offset] != literal[offset] {
                throw JSONParseError.unexpectedCharacter
            }
            index += literal.count
        }

        /// Whether a UTF-16 unit is JSON whitespace.
        /// - Parameter unit: UTF-16 code unit.
        /// - Returns: `true` for space, tab, line feed and carriage return.
        func isWhitespace(_ unit: UInt16) -> Bool {
            unit == 0x20 || unit == 0x09 || unit == 0x0A || unit == 0x0D
        }

        /// Whether a UTF-16 unit is an ASCII digit.
        /// - Parameter unit: UTF-16 code unit.
        /// - Returns: `true` for `0` through `9`.
        func isDigit(_ unit: UInt16) -> Bool {
            unit >= 0x30 && unit <= 0x39
        }
    }
}

/// Pretty-prints JSON without reordering keys, dropping duplicates or changing
/// number precision.
public enum JSONPrettyPrinter {
    /// Pretty-prints JSON bytes.
    /// - Parameter data: Raw JSON bytes, including bare fragments.
    /// - Returns: Indented JSON text, or `nil` when the data is not valid JSON.
    public static func pretty(_ data: Data) -> String? {
        guard let value = JSONParser.parse(data) else { return nil }
        return pretty(value)
    }

    /// Pretty-prints JSON bytes, tolerating invalid UTF-8 sequences.
    /// - Parameter data: Raw JSON bytes, including bare fragments.
    /// - Returns: Indented JSON text, or `nil` when the data is not valid JSON.
    public static func prettyLossy(_ data: Data) -> String? {
        guard let value = JSONParser.parseLossy(data) else { return nil }
        return pretty(value)
    }

    /// Pretty-prints JSON text.
    /// - Parameter text: JSON text, including bare fragments.
    /// - Returns: Indented JSON text, or `nil` when the text is not valid JSON.
    public static func pretty(_ text: String) -> String? {
        guard let value = JSONParser.parse(text) else { return nil }
        return pretty(value)
    }

    /// Pretty-prints a parsed JSON value.
    /// - Parameter value: Value to render.
    /// - Returns: Indented JSON text.
    public static func pretty(_ value: JSONValue) -> String {
        var output = ""
        write(value, indent: 0, into: &output)
        return output
    }

    /// Appends the indented representation of a value.
    /// - Parameters:
    ///   - value: Value to render.
    ///   - indent: Current indentation level.
    ///   - output: Buffer receiving the text.
    private static func write(_ value: JSONValue, indent: Int, into output: inout String) {
        switch value {
        case .object(let members):
            if members.isEmpty {
                output += "{}"
                return
            }
            output += "{\n"
            let inner = String(repeating: "  ", count: indent + 1)
            for (offset, member) in members.enumerated() {
                output += inner
                output += member.keyRaw
                output += ": "
                write(member.value, indent: indent + 1, into: &output)
                if offset < members.count - 1 { output += "," }
                output += "\n"
            }
            output += String(repeating: "  ", count: indent) + "}"
        case .array(let values):
            if values.isEmpty {
                output += "[]"
                return
            }
            output += "[\n"
            let inner = String(repeating: "  ", count: indent + 1)
            for (offset, item) in values.enumerated() {
                output += inner
                write(item, indent: indent + 1, into: &output)
                if offset < values.count - 1 { output += "," }
                output += "\n"
            }
            output += String(repeating: "  ", count: indent) + "]"
        case .string(let raw, _):
            output += raw
        case .number(let raw):
            output += raw
        case .bool(let flag):
            output += flag ? "true" : "false"
        case .null:
            output += "null"
        }
    }
}

/// Content-type checks shared by body detection and raw message highlighting.
public enum JSONContentType {
    /// Whether a `Content-Type` value declares JSON.
    /// - Parameter contentType: Header value, possibly with parameters.
    /// - Returns: `true` for `application/json` and any `+json` media type.
    public static func isJSON(_ contentType: String?) -> Bool {
        guard let contentType else { return false }
        let mime = contentType
            .split(separator: ";", maxSplits: 1)
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""
        return mime == "application/json" || mime.hasSuffix("+json")
    }
}
