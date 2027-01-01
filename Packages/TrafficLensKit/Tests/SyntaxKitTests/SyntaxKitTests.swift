//
//  SyntaxKitTests.swift
//  SyntaxKitTests
//
//  Created by Asad Ali on 01/01/2027.
//

import XCTest
@testable import SyntaxKit

/// Tests for the shared JSON tokenizer, parser, pretty printer, theme and raw HTTP tokenizer.
final class SyntaxKitTests: XCTestCase {
    /// Returns the token kind covering a UTF-16 offset.
    /// - Parameters:
    ///   - tokens: Tokens to search.
    ///   - offset: UTF-16 offset to look up.
    /// - Returns: The kind of the token containing `offset`, or `nil`.
    private func kind(at offset: Int, in tokens: [SyntaxToken]) -> SyntaxTokenKind? {
        tokens.first { NSLocationInRange(offset, $0.range) }?.kind
    }

    /// Returns the text covered by a token.
    /// - Parameters:
    ///   - token: Token to slice.
    ///   - text: Full text the token refers to.
    /// - Returns: The substring covered by the token.
    private func slice(_ token: SyntaxToken, in text: String) -> String {
        let ns = text as NSString
        return ns.substring(with: token.range)
    }

    /// Verifies nested objects and arrays produce the expected token kinds.
    func testNestedObjectsAndArrays() {
        let text = #"{"user":{"name":"Ada","tags":["a","b"],"active":true,"score":12.5,"none":null}}"#
        let tokens = JSONTokenizer.tokenize(text)
        let ns = text as NSString
        XCTAssertEqual(kind(at: ns.range(of: "\"user\"").location, in: tokens), .key)
        XCTAssertEqual(kind(at: ns.range(of: "\"name\"").location, in: tokens), .key)
        XCTAssertEqual(kind(at: ns.range(of: "\"Ada\"").location, in: tokens), .string)
        XCTAssertEqual(kind(at: ns.range(of: "\"tags\"").location, in: tokens), .key)
        XCTAssertEqual(kind(at: ns.range(of: "\"a\"").location, in: tokens), .string)
        XCTAssertEqual(kind(at: ns.range(of: "\"b\"").location, in: tokens), .string)
        XCTAssertEqual(kind(at: ns.range(of: "\"active\"").location, in: tokens), .key)
        XCTAssertEqual(kind(at: ns.range(of: "true").location, in: tokens), .boolean)
        XCTAssertEqual(kind(at: ns.range(of: "12.5").location, in: tokens), .number)
        XCTAssertEqual(kind(at: ns.range(of: "null").location, in: tokens), .null)
        XCTAssertEqual(kind(at: ns.range(of: "{").location, in: tokens), .punctuation)
        XCTAssertEqual(kind(at: ns.range(of: "[").location, in: tokens), .punctuation)
        XCTAssertEqual(kind(at: ns.range(of: ":").location, in: tokens), .punctuation)
        XCTAssertEqual(kind(at: ns.range(of: ",").location, in: tokens), .punctuation)
    }

    /// Verifies escaped quotes and backslashes stay inside one string token.
    func testEscapedQuotesAndBackslashes() {
        let text = #"{"quote":"say \"hi\"","path":"a\\b","slash":"a\/b"}"#
        let tokens = JSONTokenizer.tokenize(text)
        let ns = text as NSString
        let quoteRange = ns.range(of: #""say \"hi\"""#)
        XCTAssertEqual(kind(at: quoteRange.location, in: tokens), .string)
        XCTAssertEqual(kind(at: quoteRange.location + quoteRange.length - 1, in: tokens), .string)
        let pathRange = ns.range(of: #""a\\b""#)
        XCTAssertEqual(kind(at: pathRange.location, in: tokens), .string)
        XCTAssertEqual(kind(at: pathRange.location + pathRange.length - 1, in: tokens), .string)
        let slashRange = ns.range(of: #""a\/b""#)
        XCTAssertEqual(kind(at: slashRange.location, in: tokens), .string)
        XCTAssertEqual(kind(at: slashRange.location + slashRange.length - 1, in: tokens), .string)
    }

    /// Verifies emoji and other non-BMP characters produce UTF-16 ranges.
    func testEmojiRangesAreUTF16() {
        let text = #"{"emoji":"😀🎉","after":1}"#
        let tokens = JSONTokenizer.tokenize(text)
        let ns = text as NSString
        let emojiRange = ns.range(of: #""😀🎉""#)
        XCTAssertEqual(emojiRange.length, 6)
        XCTAssertEqual(kind(at: emojiRange.location, in: tokens), .string)
        XCTAssertEqual(kind(at: emojiRange.location + emojiRange.length - 1, in: tokens), .string)
        let afterRange = ns.range(of: "\"after\"")
        XCTAssertEqual(kind(at: afterRange.location, in: tokens), .key)
        let numberRange = ns.range(of: "1")
        XCTAssertEqual(kind(at: numberRange.location, in: tokens), .number)
        for token in tokens {
            XCTAssertLessThanOrEqual(token.range.location + token.range.length, ns.length)
        }
    }

    /// Verifies large numbers keep their exact literal text.
    func testLargeNumbersKeepPrecision() {
        let text = #"{"big":123456789012345678901234567890,"exp":1.5e-10,"neg":-0.0001}"#
        let tokens = JSONTokenizer.tokenize(text)
        let ns = text as NSString
        let bigRange = ns.range(of: "123456789012345678901234567890")
        XCTAssertEqual(kind(at: bigRange.location, in: tokens), .number)
        XCTAssertEqual(kind(at: bigRange.location + bigRange.length - 1, in: tokens), .number)
        let pretty = JSONPrettyPrinter.pretty(text)
        XCTAssertEqual(pretty, "{\n  \"big\": 123456789012345678901234567890,\n  \"exp\": 1.5e-10,\n  \"neg\": -0.0001\n}")
    }

    /// Verifies duplicate keys and key order survive pretty printing.
    func testDuplicateKeysAndOrderPreserved() {
        let text = #"{"b":1,"a":2,"b":3}"#
        let pretty = JSONPrettyPrinter.pretty(text)
        XCTAssertEqual(pretty, "{\n  \"b\": 1,\n  \"a\": 2,\n  \"b\": 3\n}")
        guard case .object(let members)? = JSONParser.parse(text) else {
            return XCTFail("Expected object")
        }
        XCTAssertEqual(members.map(\.key), ["b", "a", "b"])
    }

    /// Verifies malformed and truncated JSON does not crash and colors what parses.
    func testMalformedJSONIsTolerated() {
        let truncated = #"{"a":1,"b":"unterminated"#
        let tokens = JSONTokenizer.tokenize(truncated)
        let ns = truncated as NSString
        XCTAssertEqual(kind(at: ns.range(of: "\"a\"").location, in: tokens), .key)
        XCTAssertEqual(kind(at: ns.range(of: "1").location, in: tokens), .number)
        XCTAssertNil(JSONParser.parse(truncated))
        XCTAssertNil(JSONPrettyPrinter.pretty(truncated))

        let garbage = "not json at all {"
        let garbageTokens = JSONTokenizer.tokenize(garbage)
        XCTAssertEqual(garbageTokens.filter { $0.kind == .punctuation }.count, 1)

        let broken = #"{"a": tru, "b": 1}"#
        let brokenTokens = JSONTokenizer.tokenize(broken)
        let brokenNS = broken as NSString
        XCTAssertEqual(kind(at: brokenNS.range(of: "\"a\"").location, in: brokenTokens), .key)
        XCTAssertEqual(kind(at: brokenNS.range(of: "1").location, in: brokenTokens), .number)
        XCTAssertNil(JSONParser.parse(broken))
    }

    /// Verifies malformed numbers and literals are left plain without crashing.
    func testMalformedNumbersAndLiterals() {
        let text = #"{"a": 1., "b": -, "c": 1e, "d": tru, "e": 01}"#
        let tokens = JSONTokenizer.tokenize(text)
        let ns = text as NSString
        XCTAssertEqual(kind(at: ns.range(of: "\"a\"").location, in: tokens), .key)
        XCTAssertEqual(kind(at: ns.range(of: "1.").location, in: tokens), .number)
        XCTAssertNil(kind(at: ns.range(of: "1.").location + 1, in: tokens))
        XCTAssertNil(kind(at: ns.range(of: "-").location, in: tokens))
        XCTAssertEqual(kind(at: ns.range(of: "1e").location, in: tokens), .number)
        XCTAssertNil(kind(at: ns.range(of: "1e").location + 1, in: tokens))
        XCTAssertNil(kind(at: ns.range(of: "tru").location, in: tokens))
        XCTAssertNil(JSONParser.parse(text))
    }

    /// Verifies a UTF-8 BOM is ignored when parsing JSON.
    func testBOMIsIgnored() {
        let text = "\u{FEFF}{\"a\":1}"
        guard case .object(let members)? = JSONParser.parse(text) else {
            return XCTFail("Expected object")
        }
        XCTAssertEqual(members.first?.key, "a")
        XCTAssertEqual(JSONPrettyPrinter.pretty(text), "{\n  \"a\": 1\n}")
    }

    /// Verifies a +json content type colors a malformed body without crashing.
    func testRawHTTPPlusJSONContentType() {
        let text = "HTTP/1.1 200 OK\r\nContent-Type: application/problem+json\r\n\r\n{\"a\":1,"
        let tokens = RawHTTPTokenizer.tokenize(text)
        let ns = text as NSString
        let bodyRange = ns.range(of: "{\"a\":1,")
        XCTAssertEqual(kind(at: bodyRange.location, in: tokens), .punctuation)
        XCTAssertEqual(kind(at: bodyRange.location + 1, in: tokens), .key)
        XCTAssertEqual(kind(at: bodyRange.location + 5, in: tokens), .number)
    }

    /// Verifies the shared theme exposes the required light and dark colors.
    func testThemeColors() {
        let theme = SyntaxTheme.shared
        XCTAssertEqual(theme.color(for: .key, isDark: false), 0x0451A5)
        XCTAssertEqual(theme.color(for: .string, isDark: false), 0xA31515)
        XCTAssertEqual(theme.color(for: .number, isDark: false), 0x0B7A4B)
        XCTAssertEqual(theme.color(for: .boolean, isDark: false), 0x7A3E9D)
        XCTAssertEqual(theme.color(for: .null, isDark: false), 0x6E6E6E)
        XCTAssertEqual(theme.color(for: .punctuation, isDark: false), 0x333333)
        XCTAssertEqual(theme.color(for: .key, isDark: true), 0x9CDCFE)
        XCTAssertEqual(theme.color(for: .string, isDark: true), 0xCE9178)
        XCTAssertEqual(theme.color(for: .number, isDark: true), 0xB5CEA8)
        XCTAssertEqual(theme.color(for: .boolean, isDark: true), 0xC586C0)
        XCTAssertEqual(theme.color(for: .null, isDark: true), 0x9A9A9A)
        XCTAssertEqual(theme.color(for: .punctuation, isDark: true), 0xD4D4D4)
    }

    /// Verifies JSON content types are detected from the media type.
    func testJSONContentTypeDetection() {
        XCTAssertTrue(JSONContentType.isJSON("application/json"))
        XCTAssertTrue(JSONContentType.isJSON("application/json; charset=utf-8"))
        XCTAssertTrue(JSONContentType.isJSON("application/problem+json"))
        XCTAssertTrue(JSONContentType.isJSON("APPLICATION/VND.API+JSON; charset=utf-8"))
        XCTAssertFalse(JSONContentType.isJSON("text/plain"))
        XCTAssertFalse(JSONContentType.isJSON("application/jsonx"))
        XCTAssertFalse(JSONContentType.isJSON(nil))
    }

    /// Verifies raw HTTP request lines, headers and JSON bodies are tokenized.
    func testRawHTTPRequestTokenization() {
        let text = "POST /api/items?x=1 HTTP/1.1\r\nHost: example.com\r\nContent-Type: application/json\r\n\r\n{\"id\":42,\"ok\":true}"
        let tokens = RawHTTPTokenizer.tokenize(text)
        let ns = text as NSString
        XCTAssertEqual(kind(at: ns.range(of: "POST").location, in: tokens), .boolean)
        XCTAssertEqual(kind(at: ns.range(of: "/api/items?x=1").location, in: tokens), .string)
        XCTAssertEqual(kind(at: ns.range(of: "HTTP/1.1").location, in: tokens), .boolean)
        XCTAssertEqual(kind(at: ns.range(of: "Host").location, in: tokens), .key)
        XCTAssertEqual(kind(at: ns.range(of: "example.com").location, in: tokens), .string)
        XCTAssertEqual(kind(at: ns.range(of: "Content-Type").location, in: tokens), .key)
        XCTAssertEqual(kind(at: ns.range(of: "application/json").location, in: tokens), .string)
        XCTAssertEqual(kind(at: ns.range(of: "\"id\"").location, in: tokens), .key)
        XCTAssertEqual(kind(at: ns.range(of: "42").location, in: tokens), .number)
        XCTAssertEqual(kind(at: ns.range(of: "true").location, in: tokens), .boolean)
    }

    /// Verifies raw HTTP response lines and non-JSON bodies are tokenized.
    func testRawHTTPResponseTokenization() {
        let text = "HTTP/1.1 404 Not Found\r\nContent-Type: text/plain\r\n\r\nmissing"
        let tokens = RawHTTPTokenizer.tokenize(text)
        let ns = text as NSString
        XCTAssertEqual(kind(at: ns.range(of: "HTTP/1.1").location, in: tokens), .boolean)
        XCTAssertEqual(kind(at: ns.range(of: "404").location, in: tokens), .number)
        XCTAssertEqual(kind(at: ns.range(of: "Not Found").location, in: tokens), .string)
        XCTAssertEqual(kind(at: ns.range(of: "Content-Type").location, in: tokens), .key)
        XCTAssertEqual(kind(at: ns.range(of: "text/plain").location, in: tokens), .string)
        XCTAssertNil(kind(at: ns.range(of: "missing").location, in: tokens))
    }

    /// Verifies a JSON body without a JSON content type is still tokenized.
    func testRawHTTPBodyDetectedByParsing() {
        let text = "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\n\r\n{\"a\":1}"
        let tokens = RawHTTPTokenizer.tokenize(text)
        let ns = text as NSString
        let bodyRange = ns.range(of: "{\"a\":1}")
        XCTAssertEqual(kind(at: bodyRange.location + 1, in: tokens), .key)
        XCTAssertEqual(kind(at: bodyRange.location + 5, in: tokens), .number)
    }

    /// Verifies the UTF-16 overload agrees with the string overload.
    func testRawHTTPBodyIsJSONUnitsMatchesString() {
        let samples = [
            "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n\r\n{\"a\":1}",
            "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\n\r\n{\"a\":1}",
            "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\n\r\nplain text",
            "GET / HTTP/1.1\r\nHost: example.com\r\n\r\n",
        ]
        for text in samples {
            XCTAssertEqual(RawHTTPTokenizer.bodyIsJSON(units: Array(text.utf16)), RawHTTPTokenizer.bodyIsJSON(text), text)
        }
    }

    /// Verifies slice tokenization matches full tokenization for a visible range.
    func testSliceTokenizationMatchesFull() {
        let text = #"{"a":[1,2,{"b":"x"}],"c":true}"#
        let units = Array(text.utf16)
        let full = JSONTokenizer.tokenize(text)
        let sliceStart = 10
        let sliceEnd = 24
        let state = JSONTokenizer.state(units: units, upTo: sliceStart)
        let slice = JSONTokenizer.tokenize(units: units, range: NSRange(location: sliceStart, length: sliceEnd - sliceStart), state: state)
        let expected = full.filter { $0.range.location >= sliceStart && $0.range.location < sliceEnd }
        XCTAssertEqual(slice, expected)
    }

    /// Verifies a slice starting inside a string keeps the string token kind.
    func testSliceStartingInsideString() {
        let text = #"{"key":"a long string value","n":1}"#
        let units = Array(text.utf16)
        let full = JSONTokenizer.tokenize(text)
        let ns = text as NSString
        let valueRange = ns.range(of: "long string")
        let state = JSONTokenizer.state(units: units, upTo: valueRange.location)
        XCTAssertTrue(state.inString)
        XCTAssertFalse(state.stringIsKey)
        let slice = JSONTokenizer.tokenize(
            units: units,
            range: NSRange(location: valueRange.location, length: 4),
            state: state
        )
        XCTAssertEqual(slice.first?.kind, .string)
        XCTAssertEqual(slice.first?.range.location, valueRange.location)
        XCTAssertEqual(kind(at: valueRange.location, in: full), .string)
    }

    /// Verifies a slice starting inside a key keeps the key token kind.
    func testSliceStartingInsideKey() {
        let text = #"{"longKeyName":1}"#
        let units = Array(text.utf16)
        let state = JSONTokenizer.state(units: units, upTo: 5)
        XCTAssertTrue(state.inString)
        XCTAssertTrue(state.stringIsKey)
        let slice = JSONTokenizer.tokenize(units: units, range: NSRange(location: 5, length: 4), state: state)
        XCTAssertEqual(slice.first?.kind, .key)
    }

    /// Verifies a slice starting on an escaped quote stays inside the string.
    func testSliceStartingOnEscapedQuote() {
        let text = #"{"s":"a\"b","n":1}"#
        let units = Array(text.utf16)
        let ns = text as NSString
        let quoteRange = ns.range(of: #"\""#)
        let escapedQuote = quoteRange.location + 1
        let state = JSONTokenizer.state(units: units, upTo: escapedQuote)
        XCTAssertTrue(state.inString)
        XCTAssertTrue(state.escapedNext)
        let slice = JSONTokenizer.tokenize(
            units: units,
            range: NSRange(location: escapedQuote, length: 3),
            state: state
        )
        XCTAssertEqual(slice.first?.kind, .string)
        XCTAssertEqual(slice.first?.range.location, escapedQuote)
    }

    /// Verifies raw HTTP slice tokenization matches full tokenization.
    func testRawHTTPSliceMatchesFull() {
        let text = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n\r\n{\"a\":1,\"b\":\"value\"}"
        let units = Array(text.utf16)
        let full = RawHTTPTokenizer.tokenize(text)
        let ns = text as NSString
        let bodyRange = ns.range(of: "{\"a\":1")
        let slice = RawHTTPTokenizer.tokenize(
            units: units,
            range: NSRange(location: bodyRange.location, length: 6)
        )
        let expected = full.filter { $0.range.location >= bodyRange.location && $0.range.location < bodyRange.location + 6 }
        XCTAssertEqual(slice, expected)
    }

    /// Verifies string escapes decode to the expected characters.
    func testStringEscapeDecoding() {
        let text = #"{"s":"line\nbreak \u0041 \uD83D\uDE00"}"#
        guard case .object(let members)? = JSONParser.parse(text),
              case .string(_, let decoded)? = members.first?.value else {
            return XCTFail("Expected decoded string")
        }
        XCTAssertEqual(decoded, "line\nbreak A 😀")
    }
}
