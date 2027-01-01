//
//  MapLocalMessageCodecTests.swift
//  RuleEngineTests
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import Testing
import FlowStore
import RuleEngine

// MARK: - Error descriptions

@Test func missingStatusLineErrorDescription() {
    #expect(
        MapLocalMessageError.missingStatusLine.errorDescription
            == "The message needs a status line such as HTTP/1.1 200 OK."
    )
}

@Test func invalidStatusLineErrorDescriptionIncludesTheLine() {
    #expect(MapLocalMessageError.invalidStatusLine("GET / HTTP/1.1").errorDescription == "Invalid status line: GET / HTTP/1.1")
}

@Test func invalidStatusCodeErrorDescriptionIncludesTheValue() {
    #expect(
        MapLocalMessageError.invalidStatusCode("999").errorDescription
            == "Status code must be a number from 100 to 599, not 999."
    )
}

@Test func invalidHeaderErrorDescriptionIncludesTheLine() {
    #expect(MapLocalMessageError.invalidHeader("NotAHeader").errorDescription == "Invalid header line: NotAHeader")
}

// MARK: - Decoding

@Test func decodeRejectsEmptyHeaderName() {
    #expect(throws: MapLocalMessageError.invalidHeader(": value")) {
        _ = try MapLocalMessageCodec.decode("HTTP/1.1 200 OK\n: value\n\nbody")
    }
}

@Test func decodeRejectsWhitespaceOnlyHeaderName() {
    #expect(throws: MapLocalMessageError.invalidHeader("   : value")) {
        _ = try MapLocalMessageCodec.decode("HTTP/1.1 200 OK\n   : value\n\nbody")
    }
}

@Test func decodeRejectsMissingStatusLine() {
    #expect(throws: MapLocalMessageError.missingStatusLine) {
        _ = try MapLocalMessageCodec.decode("")
    }
}

@Test func decodeRejectsNonHTTPStatusLine() {
    #expect(throws: MapLocalMessageError.invalidStatusLine("GET / HTTP/1.1")) {
        _ = try MapLocalMessageCodec.decode("GET / HTTP/1.1")
    }
}

@Test func decodeRejectsOutOfRangeStatusCode() {
    #expect(throws: MapLocalMessageError.invalidStatusCode("999")) {
        _ = try MapLocalMessageCodec.decode("HTTP/1.1 999 Nope")
    }
}

@Test func decodeRejectsNonNumericStatusCode() {
    #expect(throws: MapLocalMessageError.invalidStatusCode("abc")) {
        _ = try MapLocalMessageCodec.decode("HTTP/1.1 abc Nope")
    }
}

@Test func decodeRejectsHeaderWithoutColon() {
    #expect(throws: MapLocalMessageError.invalidHeader("NotAHeader")) {
        _ = try MapLocalMessageCodec.decode("HTTP/1.1 200 OK\nNotAHeader\n\nbody")
    }
}

@Test func decodeSkipsBlankHeaderLines() throws {
    let decoded = try MapLocalMessageCodec.decode("HTTP/1.1 200 OK\nX-A: 1\n   \nX-B: 2\n\nbody")
    #expect(decoded.headers == [HeaderField(name: "X-A", value: "1"), HeaderField(name: "X-B", value: "2")])
    #expect(decoded.body == "body")
}

@Test func decodeUsesStandardReasonWhenMissing() throws {
    let decoded = try MapLocalMessageCodec.decode("HTTP/1.1 204\nX-A: 1\n\n")
    #expect(decoded.reason == "No Content")
    #expect(decoded.body == "")
}

@Test func decodeAcceptsCRLFLineEndings() throws {
    let decoded = try MapLocalMessageCodec.decode("HTTP/1.1 201 Created\r\nX-A: 1\r\n\r\n{\"ok\":true}")
    #expect(decoded.status == 201)
    #expect(decoded.reason == "Created")
    #expect(decoded.headers == [HeaderField(name: "X-A", value: "1")])
    #expect(decoded.body == "{\"ok\":true}")
}

@Test func decodeTrimsHeaderNameAndValue() throws {
    let decoded = try MapLocalMessageCodec.decode("HTTP/1.1 200 OK\n  X-A  :   spaced value  \n\n")
    #expect(decoded.headers == [HeaderField(name: "X-A", value: "spaced value")])
}

@Test func decodeKeepsColonsInsideHeaderValues() throws {
    let decoded = try MapLocalMessageCodec.decode("HTTP/1.1 200 OK\nX-Test: a: b\n\n")
    #expect(decoded.headers == [HeaderField(name: "X-Test", value: "a: b")])
}

// MARK: - Encoding

@Test func encodeUsesStandardReasonWhenReasonIsEmpty() {
    let encoded = MapLocalMessageCodec.encode(status: 404, reason: "", headers: [], body: "")
    #expect(encoded.hasPrefix("HTTP/1.1 404 Not Found\n"))
}

@Test func encodeOmitsReasonWhenStatusHasNoStandardPhrase() {
    let encoded = MapLocalMessageCodec.encode(status: 599, reason: "", headers: [], body: "")
    #expect(encoded.hasPrefix("HTTP/1.1 599\n\n"))
}

@Test func encodeWritesHeadersAndBody() {
    let encoded = MapLocalMessageCodec.encode(
        status: 200,
        reason: "OK",
        headers: [HeaderField(name: "X-A", value: "1")],
        body: "hello"
    )
    #expect(encoded == "HTTP/1.1 200 OK\nX-A: 1\n\nhello")
}

// MARK: - FILE_URL directive

@Test func fileURLDirectiveIsExtracted() {
    #expect(MapLocalMessageCodec.fileURL(in: "prefix\n<FILE_URL=\"~/data/file.json\">\nsuffix") == "~/data/file.json")
}

@Test func fileURLDirectiveIgnoresEmptyPaths() {
    #expect(MapLocalMessageCodec.fileURL(in: "<FILE_URL=\"\">") == nil)
    #expect(MapLocalMessageCodec.fileURL(in: "<FILE_URL=\"   \">") == nil)
}

@Test func fileURLDirectiveReturnsNilWhenAbsent() {
    #expect(MapLocalMessageCodec.fileURL(in: "{\"file\":\"x\"}") == nil)
}

// MARK: - JSON body validator

@Test func validateAcceptsEmptyAndValidJSON() {
    #expect(JSONBodyValidator.validate("") == nil)
    #expect(JSONBodyValidator.validate("   ") == nil)
    #expect(JSONBodyValidator.validate("{\"a\":1}") == nil)
    #expect(JSONBodyValidator.validate("[1,2,3]") == nil)
}

@Test func validateRejectsInvalidJSON() {
    #expect(JSONBodyValidator.validate("{\"a\":}") != nil)
}

@Test func looksLikeJSONDetectsObjectsAndArrays() {
    #expect(JSONBodyValidator.looksLikeJSON("  {\"a\":1}"))
    #expect(JSONBodyValidator.looksLikeJSON("[1]"))
    #expect(JSONBodyValidator.looksLikeJSON("plain text") == false)
    #expect(JSONBodyValidator.looksLikeJSON("   ") == false)
}

@Test func formatPrettyPrintsValidJSON() throws {
    let formatted = try #require(JSONBodyValidator.format("{\"a\":1,\"b\":[2,3]}"))
    #expect(formatted.contains("\n"))
    #expect(JSONBodyValidator.format("not json") == nil)
    #expect(JSONBodyValidator.format("   ") == nil)
}
