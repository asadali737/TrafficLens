//
//  MapLocalResponderTests.swift
//  RuleEngineTests
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import Testing
import FlowStore
import RuleEngine

/// Builds a recorded request with the given URL and method.
/// - Parameters:
///   - url: Request URL.
///   - method: HTTP method.
/// - Returns: A recorded request with no headers.
private func makeResponderRequest(_ url: String, method: String = "GET") -> RecordedRequest {
    RecordedRequest(method: method, url: url, protocolVersion: "HTTP/1.1", headers: [])
}

/// Creates a unique temporary directory that the caller removes.
/// - Returns: URL of the created directory.
/// - Throws: An error when the directory cannot be created.
private func makeResponderTempDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("MapLocalResponderTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// Looks up a header value case-insensitively.
/// - Parameters:
///   - name: Header name to find.
///   - headers: Headers to search.
/// - Returns: The first matching header value, or `nil` when absent.
private func responderHeader(_ name: String, in headers: [HeaderField]) -> String? {
    headers.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value
}

// MARK: - Directory source failures

@Test func directorySourceWithMissingFolderReturns502() throws {
    let directory = try makeResponderTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let missing = directory.appendingPathComponent("absent", isDirectory: true)

    let rule = MapLocalRule(
        name: "Missing Folder",
        pattern: "https://example.com/public/*",
        source: .directory,
        directoryPath: missing.path
    )
    let override = MapLocalResponder().respond(
        rule: rule,
        request: makeResponderRequest("https://example.com/public/a.txt")
    )
    #expect(override.status == 502)
    #expect(override.reason == "Bad Gateway")
    let message = String(decoding: override.body, as: UTF8.self)
    #expect(message.contains("could not find the folder"))
    #expect(override.errorMessage?.contains("could not find the folder") == true)
}

@Test func directorySourcePointingAtFileReturns502() throws {
    let directory = try makeResponderTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("not-a-folder.txt")
    try Data("x".utf8).write(to: file)

    let rule = MapLocalRule(
        name: "File As Folder",
        pattern: "https://example.com/public/*",
        source: .directory,
        directoryPath: file.path
    )
    let override = MapLocalResponder().respond(
        rule: rule,
        request: makeResponderRequest("https://example.com/public/a.txt")
    )
    #expect(override.status == 502)
    #expect(override.errorMessage?.contains("could not find the folder") == true)
}

@Test func directorySourceWithoutFolderReturns502() {
    let rule = MapLocalRule(
        name: "No Folder",
        pattern: "https://example.com/public/*",
        source: .directory
    )
    let override = MapLocalResponder().respond(
        rule: rule,
        request: makeResponderRequest("https://example.com/public/a.txt")
    )
    #expect(override.status == 502)
    #expect(override.errorMessage?.contains("has no local folder selected") == true)
}

@Test func directorySourceWithBlankFolderReturns502() {
    let rule = MapLocalRule(
        name: "Blank Folder",
        pattern: "https://example.com/public/*",
        source: .directory,
        directoryPath: "   "
    )
    let override = MapLocalResponder().respond(
        rule: rule,
        request: makeResponderRequest("https://example.com/public/a.txt")
    )
    #expect(override.status == 502)
    #expect(override.errorMessage?.contains("has no local folder selected") == true)
}

@Test func directorySourceWithUnmappableRequestPathReturns502() throws {
    let directory = try makeResponderTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }

    let rule = MapLocalRule(
        name: "Unmappable",
        pattern: "https://example.com/public/*",
        source: .directory,
        directoryPath: directory.path
    )
    // The request URL cannot be parsed into components, so no relative path exists.
    let override = MapLocalResponder().respond(
        rule: rule,
        request: makeResponderRequest("https://exa mple.com/public/a.txt")
    )
    #expect(override.status == 502)
    #expect(override.errorMessage?.contains("could not map the request path") == true)
}

@Test func directorySourceWithUnparsablePrefixFallsBackToRawPrefix() throws {
    let directory = try makeResponderTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    try Data("inside".utf8).write(to: directory.appendingPathComponent("inside.txt"))

    let rule = MapLocalRule(
        name: "Raw Prefix",
        pattern: "https://exa mple.com/public/*",
        source: .directory,
        directoryPath: directory.path
    )
    let override = MapLocalResponder().respond(
        rule: rule,
        request: makeResponderRequest("https://example.com/public/inside.txt")
    )
    #expect(override.status == 502)
    #expect(override.errorMessage?.contains("could not map the request path") == true)
}

@Test func directorySourceServesPercentEncodedRelativePath() throws {
    let directory = try makeResponderTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    try Data("spaced".utf8).write(to: directory.appendingPathComponent("my file.txt"))

    let rule = MapLocalRule(
        name: "Encoded",
        pattern: "https://example.com/public/*",
        source: .directory,
        directoryPath: directory.path
    )
    let override = MapLocalResponder().respond(
        rule: rule,
        request: makeResponderRequest("https://example.com/public/my%20file.txt")
    )
    #expect(override.status == 200)
    #expect(override.body == Data("spaced".utf8))
    #expect(override.errorMessage == nil)
}

@Test func directorySourceFallsBackToRawPathWhenPercentDecodingFails() throws {
    let directory = try makeResponderTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    try Data("percent".utf8).write(to: directory.appendingPathComponent("100%.txt"))

    let rule = MapLocalRule(
        name: "Percent",
        pattern: "https://example.com/public/*",
        source: .directory,
        directoryPath: directory.path
    )
    let override = MapLocalResponder().respond(
        rule: rule,
        request: makeResponderRequest("https://example.com/public/100%25.txt")
    )
    #expect(override.status == 200)
    #expect(override.body == Data("percent".utf8))
}

@Test func directorySourceServesIndexFileForFolderPath() throws {
    let directory = try makeResponderTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let nested = directory.appendingPathComponent("docs", isDirectory: true)
    try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
    try Data("<h1>docs</h1>".utf8).write(to: nested.appendingPathComponent("index.html"))

    let rule = MapLocalRule(
        name: "Docs",
        pattern: "https://example.com/public/*",
        source: .directory,
        directoryPath: directory.path
    )
    let override = MapLocalResponder().respond(
        rule: rule,
        request: makeResponderRequest("https://example.com/public/docs/")
    )
    #expect(override.status == 200)
    #expect(override.body == Data("<h1>docs</h1>".utf8))
    #expect(responderHeader("Content-Type", in: override.headers) == "text/html")
}

@Test func directorySourceBlocksTraversal() throws {
    let root = try makeResponderTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = root.appendingPathComponent("public", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data("secret".utf8).write(to: root.appendingPathComponent("secret.txt"))

    let rule = MapLocalRule(
        name: "Public",
        pattern: "https://example.com/public/*",
        source: .directory,
        directoryPath: folder.path
    )
    let override = MapLocalResponder().respond(
        rule: rule,
        request: makeResponderRequest("https://example.com/public/../secret.txt")
    )
    #expect(override.status == 403)
    #expect(override.errorMessage?.contains("escapes the mapped folder") == true)
}

// MARK: - File source failures

@Test func fileSourceWithMissingFileReturns502() {
    let rule = MapLocalRule(
        name: "Missing",
        pattern: "https://example.com/*",
        source: .file,
        filePath: "/tmp/trafficlens-missing-\(UUID().uuidString).json"
    )
    let override = MapLocalResponder().respond(rule: rule, request: makeResponderRequest("https://example.com/a"))
    #expect(override.status == 502)
    #expect(override.errorMessage?.contains("could not find the file") == true)
}

@Test func fileSourcePointingAtFolderReturns502() throws {
    let directory = try makeResponderTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }

    let rule = MapLocalRule(
        name: "Folder",
        pattern: "https://example.com/*",
        source: .file,
        filePath: directory.path
    )
    let override = MapLocalResponder().respond(rule: rule, request: makeResponderRequest("https://example.com/a"))
    #expect(override.status == 502)
    #expect(override.errorMessage?.contains("expected a file but found a folder") == true)
}

@Test func fileSourceWithUnreadableFileReturns502() throws {
    let directory = try makeResponderTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("secret.txt")
    try Data("hidden".utf8).write(to: file)
    try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path) }

    let rule = MapLocalRule(
        name: "Unreadable",
        pattern: "https://example.com/*",
        source: .file,
        filePath: file.path
    )
    let override = MapLocalResponder().respond(rule: rule, request: makeResponderRequest("https://example.com/a"))
    #expect(override.status == 502)
    #expect(override.errorMessage?.contains("could not read the file") == true)
}

@Test func fileSourceWithoutPathReturns502() {
    let rule = MapLocalRule(name: "No Path", pattern: "https://example.com/*", source: .file)
    let override = MapLocalResponder().respond(rule: rule, request: makeResponderRequest("https://example.com/a"))
    #expect(override.status == 502)
    #expect(override.errorMessage?.contains("has no local file selected") == true)
}

@Test func fileSourceWithBlankPathReturns502() {
    let rule = MapLocalRule(name: "Blank Path", pattern: "https://example.com/*", source: .file, filePath: "  ")
    let override = MapLocalResponder().respond(rule: rule, request: makeResponderRequest("https://example.com/a"))
    #expect(override.status == 502)
    #expect(override.errorMessage?.contains("has no local file selected") == true)
}

// MARK: - MIME types

@Test func unknownExtensionFallsBackToOctetStream() throws {
    let directory = try makeResponderTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("payload.zzz")
    try Data("binary".utf8).write(to: file)

    let rule = MapLocalRule(
        name: "Unknown",
        pattern: "https://example.com/*",
        source: .file,
        filePath: file.path
    )
    let override = MapLocalResponder().respond(rule: rule, request: makeResponderRequest("https://example.com/a"))
    #expect(override.status == 200)
    #expect(responderHeader("Content-Type", in: override.headers) == "application/octet-stream")
}

@Test func fileWithoutExtensionFallsBackToOctetStream() throws {
    let directory = try makeResponderTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("payload")
    try Data("binary".utf8).write(to: file)

    let rule = MapLocalRule(
        name: "No Extension",
        pattern: "https://example.com/*",
        source: .file,
        filePath: file.path
    )
    let override = MapLocalResponder().respond(rule: rule, request: makeResponderRequest("https://example.com/a"))
    #expect(responderHeader("Content-Type", in: override.headers) == "application/octet-stream")
}

@Test func knownExtensionUsesPreferredMIMEType() throws {
    let directory = try makeResponderTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("payload.json")
    try Data("{\"a\":1}".utf8).write(to: file)

    let rule = MapLocalRule(
        name: "JSON",
        pattern: "https://example.com/*",
        source: .file,
        filePath: file.path
    )
    let override = MapLocalResponder().respond(rule: rule, request: makeResponderRequest("https://example.com/a"))
    #expect(responderHeader("Content-Type", in: override.headers) == "application/json")
}

// MARK: - Message source

@Test func messageSourceServesBodyAndDropsFramingHeaders() {
    let rule = MapLocalRule(
        name: "Failure",
        pattern: "https://example.com/*",
        source: .message,
        status: 500,
        headers: [
            HeaderField(name: "Content-Type", value: "application/json"),
            HeaderField(name: "Content-Encoding", value: "gzip"),
            HeaderField(name: "Transfer-Encoding", value: "chunked"),
            HeaderField(name: "Content-Length", value: "999"),
            HeaderField(name: "X-Rule", value: "yes")
        ],
        body: "{\"error\":\"boom\"}"
    )
    let override = MapLocalResponder().respond(rule: rule, request: makeResponderRequest("https://example.com/a"))
    #expect(override.status == 500)
    #expect(override.reason == "Internal Server Error")
    #expect(override.body == Data("{\"error\":\"boom\"}".utf8))
    #expect(responderHeader("Content-Type", in: override.headers) == "application/json")
    #expect(responderHeader("X-Rule", in: override.headers) == "yes")
    #expect(responderHeader("Content-Encoding", in: override.headers) == nil)
    #expect(responderHeader("Transfer-Encoding", in: override.headers) == nil)
    #expect(responderHeader("Content-Length", in: override.headers) == "\(override.body.count)")
    #expect(override.errorMessage == nil)
}

@Test func messageSourceDefaultsContentType() {
    let json = MapLocalResponder().respond(
        rule: MapLocalRule(name: "JSON", pattern: "https://example.com/*", body: "{\"a\":1}"),
        request: makeResponderRequest("https://example.com/a")
    )
    #expect(responderHeader("Content-Type", in: json.headers) == "application/json")

    let text = MapLocalResponder().respond(
        rule: MapLocalRule(name: "Text", pattern: "https://example.com/*", body: "hello"),
        request: makeResponderRequest("https://example.com/a")
    )
    #expect(responderHeader("Content-Type", in: text.headers) == "text/plain; charset=utf-8")
}

@Test func messageSourceServesFileURLDirective() throws {
    let directory = try makeResponderTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("payload.txt")
    try Data("from file".utf8).write(to: file)

    let rule = MapLocalRule(
        name: "Directive",
        pattern: "https://example.com/*",
        status: 202,
        body: "<FILE_URL=\"\(file.path)\">"
    )
    let override = MapLocalResponder().respond(rule: rule, request: makeResponderRequest("https://example.com/a"))
    #expect(override.status == 202)
    #expect(override.body == Data("from file".utf8))
    #expect(responderHeader("Content-Type", in: override.headers) == "text/plain")
    #expect(override.errorMessage == nil)
}

@Test func messageSourceWithMissingDirectiveFileReturns502() {
    let rule = MapLocalRule(
        name: "Broken Directive",
        pattern: "https://example.com/*",
        body: "<FILE_URL=\"/tmp/trafficlens-missing-\(UUID().uuidString).txt\">"
    )
    let override = MapLocalResponder().respond(rule: rule, request: makeResponderRequest("https://example.com/a"))
    #expect(override.status == 502)
    #expect(override.errorMessage?.contains("could not find the file") == true)
}

// MARK: - Status and delay clamping

@Test func statusIsClampedToValidRange() {
    let low = MapLocalResponder().respond(
        rule: MapLocalRule(name: "Low", pattern: "https://example.com/*", status: 42),
        request: makeResponderRequest("https://example.com/a")
    )
    #expect(low.status == 100)

    let high = MapLocalResponder().respond(
        rule: MapLocalRule(name: "High", pattern: "https://example.com/*", status: 900),
        request: makeResponderRequest("https://example.com/a")
    )
    #expect(high.status == 599)
}

@Test func delayIsClampedToZero() {
    let negative = MapLocalResponder().respond(
        rule: MapLocalRule(name: "Negative", pattern: "https://example.com/*", delayMilliseconds: -50),
        request: makeResponderRequest("https://example.com/a")
    )
    #expect(negative.delayMilliseconds == 0)

    let positive = MapLocalResponder().respond(
        rule: MapLocalRule(name: "Positive", pattern: "https://example.com/*", delayMilliseconds: 250),
        request: makeResponderRequest("https://example.com/a")
    )
    #expect(positive.delayMilliseconds == 250)
}

// MARK: - Reason phrases

@Test func reasonPhraseIsEmptyForUnknownStatus() {
    #expect(HTTPReasonPhrase.reason(for: 599) == "")
    #expect(HTTPReasonPhrase.reason(for: 200) == "OK")
    #expect(HTTPReasonPhrase.reason(for: 418) == "I'm a teapot")
}
