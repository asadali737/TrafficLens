//
//  RuleEngineTests.swift
//  RuleEngineTests
//
//  Created by Asad Ali on 01/01/2027.
//

import XCTest
import FlowStore
import RuleEngine

final class RuleEngineTests: XCTestCase {
    // MARK: - Helpers

    private func makeRequest(_ url: String, method: String = "GET") -> RecordedRequest {
        RecordedRequest(method: method, url: url, protocolVersion: "HTTP/1.1", headers: [])
    }

    private func makeTempDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("RuleEngineTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: url)
        }
        return url
    }

    private func header(_ name: String, in headers: [HeaderField]) -> String? {
        headers.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    // MARK: - Matching

    func testWildcardMatching() {
        let rule = MapLocalRule(name: "Users", pattern: "https://api.example.com/v1/*")
        XCTAssertTrue(rule.matches(url: "https://api.example.com/v1/users?page=2", method: "GET"))
        XCTAssertTrue(rule.matches(url: "HTTPS://API.EXAMPLE.COM/v1/users", method: "GET"))
        XCTAssertFalse(rule.matches(url: "https://api.example.com/v2/users", method: "GET"))
        XCTAssertFalse(rule.matches(url: "https://other.example.com/v1/users", method: "GET"))

        let single = MapLocalRule(name: "One", pattern: "https://example.com/item/?")
        XCTAssertTrue(single.matches(url: "https://example.com/item/7", method: "GET"))
        XCTAssertFalse(single.matches(url: "https://example.com/item/77", method: "GET"))
    }

    func testIncludeQueryOption() {
        let withQuery = MapLocalRule(name: "With", pattern: "https://example.com/search?q=swift", includeQuery: true)
        XCTAssertTrue(withQuery.matches(url: "https://example.com/search?q=swift", method: "GET"))
        XCTAssertFalse(withQuery.matches(url: "https://example.com/search?q=swift&page=2", method: "GET"))
        XCTAssertFalse(withQuery.matches(url: "https://example.com/search", method: "GET"))

        let withoutQuery = MapLocalRule(name: "Without", pattern: "https://example.com/search", includeQuery: false)
        XCTAssertTrue(withoutQuery.matches(url: "https://example.com/search?q=swift", method: "GET"))
        XCTAssertTrue(withoutQuery.matches(url: "https://example.com/search", method: "GET"))
    }

    func testRegexMatching() {
        let rule = MapLocalRule(
            name: "Regex",
            pattern: #"^https://api\.example\.com/v[0-9]+/users$"#,
            patternKind: .regex,
            includeQuery: false
        )
        XCTAssertTrue(rule.matches(url: "https://api.example.com/v2/users?x=1", method: "GET"))
        XCTAssertFalse(rule.matches(url: "https://api.example.com/v2/orders", method: "GET"))

        let broken = MapLocalRule(name: "Broken", pattern: "([", patternKind: .regex)
        XCTAssertFalse(broken.matches(url: "https://api.example.com/v2/users", method: "GET"))
    }

    func testMethodFilter() {
        let getOnly = MapLocalRule(name: "GET", pattern: "https://example.com/*", method: "GET")
        XCTAssertTrue(getOnly.matches(url: "https://example.com/a", method: "GET"))
        XCTAssertTrue(getOnly.matches(url: "https://example.com/a", method: "get"))
        XCTAssertFalse(getOnly.matches(url: "https://example.com/a", method: "POST"))

        let any = MapLocalRule(name: "Any", pattern: "https://example.com/*", method: "Any")
        XCTAssertTrue(any.matches(url: "https://example.com/a", method: "DELETE"))
    }

    func testDisabledRuleDoesNotMatch() {
        let rule = MapLocalRule(isEnabled: false, name: "Off", pattern: "https://example.com/*")
        XCTAssertFalse(rule.matches(url: "https://example.com/a", method: "GET"))
    }

    func testHostAndHTTPS() {
        let https = MapLocalRule(name: "HTTPS", pattern: "https://api.example.com/v1/*")
        XCTAssertTrue(https.isHTTPS)
        XCTAssertEqual(https.host, "api.example.com")

        let wildcard = MapLocalRule(name: "Wild", pattern: "https://*.example.com/v1/*")
        XCTAssertTrue(wildcard.isHTTPS)
        XCTAssertNil(wildcard.host)

        let plain = MapLocalRule(name: "HTTP", pattern: "http://example.com/*")
        XCTAssertFalse(plain.isHTTPS)
        XCTAssertEqual(plain.host, "example.com")
    }

    // MARK: - Message source

    func testMessageSourceServesStatusHeadersAndBody() {
        let rule = MapLocalRule(
            name: "Failure",
            pattern: "https://api.example.com/v1/*",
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
        let override = MapLocalResponder().respond(rule: rule, request: makeRequest("https://api.example.com/v1/users"))
        XCTAssertEqual(override.ruleName, "Failure")
        XCTAssertEqual(override.status, 500)
        XCTAssertEqual(override.reason, "Internal Server Error")
        XCTAssertEqual(override.body, Data("{\"error\":\"boom\"}".utf8))
        XCTAssertEqual(header("Content-Type", in: override.headers), "application/json")
        XCTAssertEqual(header("X-Rule", in: override.headers), "yes")
        XCTAssertNil(header("Content-Encoding", in: override.headers))
        XCTAssertNil(header("Transfer-Encoding", in: override.headers))
        XCTAssertEqual(header("Content-Length", in: override.headers), "\(override.body.count)")
        XCTAssertNil(override.errorMessage)
    }

    func testMessageSourceDefaultsContentType() {
        let jsonRule = MapLocalRule(name: "JSON", pattern: "https://example.com/*", body: "{\"a\":1}")
        let json = MapLocalResponder().respond(rule: jsonRule, request: makeRequest("https://example.com/a"))
        XCTAssertEqual(header("Content-Type", in: json.headers), "application/json")

        let textRule = MapLocalRule(name: "Text", pattern: "https://example.com/*", body: "hello")
        let text = MapLocalResponder().respond(rule: textRule, request: makeRequest("https://example.com/a"))
        XCTAssertEqual(header("Content-Type", in: text.headers), "text/plain; charset=utf-8")
    }

    func testContentLengthUsesUTF8ByteCount() {
        let body = "héllo 🌍"
        let rule = MapLocalRule(name: "Unicode", pattern: "https://example.com/*", body: body)
        let override = MapLocalResponder().respond(rule: rule, request: makeRequest("https://example.com/a"))
        XCTAssertEqual(override.body, Data(body.utf8))
        XCTAssertEqual(header("Content-Length", in: override.headers), "\(Data(body.utf8).count)")
        XCTAssertNotEqual(Data(body.utf8).count, body.count)
    }

    func testStatusClamped() {
        let low = MapLocalRule(name: "Low", pattern: "https://example.com/*", status: 42)
        let lowOverride = MapLocalResponder().respond(rule: low, request: makeRequest("https://example.com/a"))
        XCTAssertEqual(lowOverride.status, 100)

        let high = MapLocalRule(name: "High", pattern: "https://example.com/*", status: 900)
        let highOverride = MapLocalResponder().respond(rule: high, request: makeRequest("https://example.com/a"))
        XCTAssertEqual(highOverride.status, 599)
    }

    func testDelayClamped() {
        let negative = MapLocalRule(name: "Negative", pattern: "https://example.com/*", delayMilliseconds: -50)
        let negativeOverride = MapLocalResponder().respond(rule: negative, request: makeRequest("https://example.com/a"))
        XCTAssertEqual(negativeOverride.delayMilliseconds, 0)

        let positive = MapLocalRule(name: "Positive", pattern: "https://example.com/*", delayMilliseconds: 250)
        let positiveOverride = MapLocalResponder().respond(rule: positive, request: makeRequest("https://example.com/a"))
        XCTAssertEqual(positiveOverride.delayMilliseconds, 250)
    }

    // MARK: - File source

    func testFileSourceReadsAtRequestTime() throws {
        let directory = try makeTempDirectory()
        let file = directory.appendingPathComponent("response.json")
        try Data("{\"version\":1}".utf8).write(to: file)

        let rule = MapLocalRule(
            name: "File",
            pattern: "https://example.com/*",
            source: .file,
            status: 201,
            headers: [HeaderField(name: "X-Source", value: "file")],
            filePath: file.path
        )
        let responder = MapLocalResponder()
        let first = responder.respond(rule: rule, request: makeRequest("https://example.com/a"))
        XCTAssertEqual(first.status, 201)
        XCTAssertEqual(first.body, Data("{\"version\":1}".utf8))
        XCTAssertEqual(header("Content-Type", in: first.headers), "application/json")
        XCTAssertEqual(header("X-Source", in: first.headers), "file")

        try Data("{\"version\":2}".utf8).write(to: file)
        let second = responder.respond(rule: rule, request: makeRequest("https://example.com/a"))
        XCTAssertEqual(second.body, Data("{\"version\":2}".utf8))
        XCTAssertEqual(header("Content-Length", in: second.headers), "\(Data("{\"version\":2}".utf8).count)")
    }

    func testFileURLDirective() throws {
        let directory = try makeTempDirectory()
        let file = directory.appendingPathComponent("payload.txt")
        try Data("from file".utf8).write(to: file)

        let rule = MapLocalRule(
            name: "Directive",
            pattern: "https://example.com/*",
            status: 202,
            headers: [HeaderField(name: "X-Directive", value: "yes")],
            body: "<FILE_URL=\"\(file.path)\">"
        )
        let override = MapLocalResponder().respond(rule: rule, request: makeRequest("https://example.com/a"))
        XCTAssertEqual(override.status, 202)
        XCTAssertEqual(override.body, Data("from file".utf8))
        XCTAssertEqual(header("X-Directive", in: override.headers), "yes")
        XCTAssertEqual(header("Content-Type", in: override.headers), "text/plain")
        XCTAssertNil(override.errorMessage)
    }

    func testMissingFileReturns502AndFlagsError() {
        let rule = MapLocalRule(
            name: "Missing",
            pattern: "https://example.com/*",
            source: .file,
            filePath: "/tmp/trafficlens-does-not-exist-\(UUID().uuidString).json"
        )
        let override = MapLocalResponder().respond(rule: rule, request: makeRequest("https://example.com/a"))
        XCTAssertEqual(override.status, 502)
        XCTAssertEqual(override.reason, "Bad Gateway")
        XCTAssertNotNil(override.errorMessage)
        XCTAssertTrue(String(decoding: override.body, as: UTF8.self).contains("could not find"))
        XCTAssertEqual(header("Content-Length", in: override.headers), "\(override.body.count)")
    }

    func testFileSourceWithoutPathReturns502() {
        let rule = MapLocalRule(name: "No Path", pattern: "https://example.com/*", source: .file)
        let override = MapLocalResponder().respond(rule: rule, request: makeRequest("https://example.com/a"))
        XCTAssertEqual(override.status, 502)
        XCTAssertNotNil(override.errorMessage)
    }

    // MARK: - Directory source

    func testDirectorySourceMapsPath() throws {
        let directory = try makeTempDirectory()
        let users = directory.appendingPathComponent("users", isDirectory: true)
        try FileManager.default.createDirectory(at: users, withIntermediateDirectories: true)
        try Data("{\"id\":1}".utf8).write(to: users.appendingPathComponent("1.json"))
        try Data("<h1>home</h1>".utf8).write(to: directory.appendingPathComponent("index.html"))

        let rule = MapLocalRule(
            name: "Assets",
            pattern: "https://example.com/assets/*",
            source: .directory,
            directoryPath: directory.path
        )
        let responder = MapLocalResponder()

        let user = responder.respond(rule: rule, request: makeRequest("https://example.com/assets/users/1.json"))
        XCTAssertEqual(user.status, 200)
        XCTAssertEqual(user.body, Data("{\"id\":1}".utf8))
        XCTAssertEqual(header("Content-Type", in: user.headers), "application/json")
        XCTAssertNil(user.errorMessage)

        let index = responder.respond(rule: rule, request: makeRequest("https://example.com/assets/"))
        XCTAssertEqual(index.body, Data("<h1>home</h1>".utf8))
        XCTAssertEqual(header("Content-Type", in: index.headers), "text/html")

        let missing = responder.respond(rule: rule, request: makeRequest("https://example.com/assets/nope.txt"))
        XCTAssertEqual(missing.status, 502)
        XCTAssertNotNil(missing.errorMessage)
    }

    func testDirectoryBlocksTraversal() throws {
        let root = try makeTempDirectory()
        let folder = root.appendingPathComponent("public", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("secret".utf8).write(to: root.appendingPathComponent("secret.txt"))
        try Data("inside".utf8).write(to: folder.appendingPathComponent("inside.txt"))

        let rule = MapLocalRule(
            name: "Public",
            pattern: "https://example.com/public/*",
            source: .directory,
            directoryPath: folder.path
        )
        let responder = MapLocalResponder()

        let encoded = responder.respond(
            rule: rule,
            request: makeRequest("https://example.com/public/%2e%2e/secret.txt")
        )
        XCTAssertEqual(encoded.status, 403)
        XCTAssertNotNil(encoded.errorMessage)
        XCTAssertFalse(String(decoding: encoded.body, as: UTF8.self).contains("secret\n"))

        let plain = responder.respond(
            rule: rule,
            request: makeRequest("https://example.com/public/../secret.txt")
        )
        XCTAssertEqual(plain.status, 403)
        XCTAssertNotNil(plain.errorMessage)

        let inside = responder.respond(
            rule: rule,
            request: makeRequest("https://example.com/public/inside.txt")
        )
        XCTAssertEqual(inside.status, 200)
        XCTAssertEqual(inside.body, Data("inside".utf8))
    }

    func testDirectoryBlocksSymlinkEscape() throws {
        let root = try makeTempDirectory()
        let folder = root.appendingPathComponent("public", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let outside = root.appendingPathComponent("outside.txt")
        try Data("outside".utf8).write(to: outside)
        try FileManager.default.createSymbolicLink(
            at: folder.appendingPathComponent("link.txt"),
            withDestinationURL: outside
        )

        let rule = MapLocalRule(
            name: "Public",
            pattern: "https://example.com/public/*",
            source: .directory,
            directoryPath: folder.path
        )
        let override = MapLocalResponder().respond(
            rule: rule,
            request: makeRequest("https://example.com/public/link.txt")
        )
        XCTAssertEqual(override.status, 403)
        XCTAssertNotNil(override.errorMessage)
    }

    func testDirectoryWithoutFolderReturns502() {
        let rule = MapLocalRule(
            name: "No Folder",
            pattern: "https://example.com/public/*",
            source: .directory
        )
        let override = MapLocalResponder().respond(rule: rule, request: makeRequest("https://example.com/public/a.txt"))
        XCTAssertEqual(override.status, 502)
        XCTAssertNotNil(override.errorMessage)
    }

    // MARK: - Rule store

    func testFirstEnabledMatchWins() {
        let directory = try? makeTempDirectory()
        let store = RuleStore(
            fileURL: directory?.appendingPathComponent("rules.json"),
            defaultFolder: directory
        )
        let first = MapLocalRule(name: "First", pattern: "https://example.com/*", body: "first")
        let second = MapLocalRule(name: "Second", pattern: "https://example.com/*", body: "second")
        XCTAssertTrue(store.add(first))
        XCTAssertFalse(store.add(second))
        XCTAssertEqual(store.rules.map(\.name), ["First"])

        let request = makeRequest("https://example.com/a")
        XCTAssertEqual(store.override(for: request)?.ruleName, "First")

        store.setEnabled(id: first.id, isEnabled: false)
        XCTAssertNil(store.override(for: request))
    }

    func testDuplicatePatternsAreRejected() throws {
        let directory = try makeTempDirectory()
        let store = RuleStore(
            fileURL: directory.appendingPathComponent("rules.json"),
            defaultFolder: directory
        )
        let first = MapLocalRule(name: "First", pattern: "https://example.com/api/*")
        let duplicate = MapLocalRule(name: "Duplicate", pattern: "  HTTPS://EXAMPLE.COM/API/*  ")
        let other = MapLocalRule(name: "Other", pattern: "https://example.com/other/*")
        XCTAssertTrue(store.add(first))
        XCTAssertFalse(store.add(duplicate))
        XCTAssertTrue(store.add(other))
        XCTAssertEqual(store.rules.map(\.name), ["First", "Other"])

        var edited = other
        edited.pattern = "https://example.com/api/*"
        XCTAssertFalse(store.update(edited))
        XCTAssertEqual(store.rule(id: other.id)?.pattern, "https://example.com/other/*")

        edited.pattern = "https://example.com/other/*"
        XCTAssertTrue(store.update(edited))
    }

    func testLoadDeduplicatesPersistedPatterns() throws {
        let directory = try makeTempDirectory()
        let fileURL = directory.appendingPathComponent("rules.json")
        let disabled = MapLocalRule(isEnabled: false, name: "Disabled", pattern: "https://example.com/api/*")
        let enabled = MapLocalRule(name: "Enabled", pattern: "https://example.com/api/*")
        let persisted = RuleStore.PersistedState(
            isEnabled: true,
            defaultFolder: directory.path,
            rules: [disabled, enabled]
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(persisted).write(to: fileURL)

        let store = RuleStore(fileURL: fileURL, defaultFolder: directory)
        XCTAssertEqual(store.rules.map(\.name), ["Enabled"])
    }

    func testMasterSwitchDisablesAll() {
        let directory = try? makeTempDirectory()
        let store = RuleStore(
            fileURL: directory?.appendingPathComponent("rules.json"),
            defaultFolder: directory
        )
        store.add(MapLocalRule(name: "Rule", pattern: "https://example.com/*", body: "mapped"))
        let request = makeRequest("https://example.com/a")
        XCTAssertNotNil(store.override(for: request))

        store.isEnabled = false
        XCTAssertNil(store.override(for: request))
        XCTAssertNil(store.matchingRule(for: request))

        store.isEnabled = true
        XCTAssertNotNil(store.override(for: request))
    }

    func testPersistenceRoundTrip() throws {
        let directory = try makeTempDirectory()
        let fileURL = directory.appendingPathComponent("rules.json")
        let folder = directory.appendingPathComponent("generated", isDirectory: true)

        let store = RuleStore(fileURL: fileURL, defaultFolder: folder)
        let rule = MapLocalRule(
            name: "Persisted",
            pattern: "https://api.example.com/v1/*",
            patternKind: .wildcard,
            includeQuery: false,
            method: "POST",
            source: .message,
            status: 418,
            headers: [HeaderField(name: "Content-Type", value: "application/json")],
            body: "{\"teapot\":true}",
            delayMilliseconds: 120
        )
        store.add(rule)
        store.isEnabled = false
        store.defaultFolder = folder

        let reloaded = RuleStore(fileURL: fileURL, defaultFolder: directory)
        XCTAssertEqual(reloaded.rules, [rule])
        XCTAssertFalse(reloaded.isEnabled)
        XCTAssertEqual(reloaded.defaultFolder.path, folder.path)
    }

    func testDuplicateReorderDelete() throws {
        let directory = try makeTempDirectory()
        let store = RuleStore(
            fileURL: directory.appendingPathComponent("rules.json"),
            defaultFolder: directory
        )
        let a = MapLocalRule(name: "A", pattern: "https://example.com/a")
        let b = MapLocalRule(name: "B", pattern: "https://example.com/b")
        let c = MapLocalRule(name: "C", pattern: "https://example.com/c")
        store.add(a)
        store.add(b)
        store.add(c)

        store.move(from: 0, to: 2)
        XCTAssertEqual(store.rules.map(\.name), ["B", "C", "A"])

        store.delete(id: b.id)
        XCTAssertEqual(store.rules.map(\.name), ["C", "A"])
    }

    func testDefaultFolderIsCreated() throws {
        let directory = try makeTempDirectory()
        let folder = directory.appendingPathComponent("generated", isDirectory: true)
        let store = RuleStore(
            fileURL: directory.appendingPathComponent("rules.json"),
            defaultFolder: folder
        )
        let created = store.ensureDefaultFolder()
        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: created.path, isDirectory: &isDirectory))
        XCTAssertTrue(isDirectory.boolValue)
    }

    // MARK: - Message codec

    func testMessageCodecRoundTrip() throws {
        let headers = [
            HeaderField(name: "Content-Type", value: "application/json"),
            HeaderField(name: "X-Test", value: "a: b")
        ]
        let encoded = MapLocalMessageCodec.encode(
            status: 201,
            reason: "Created",
            headers: headers,
            body: "{\"ok\":true}"
        )
        XCTAssertTrue(encoded.hasPrefix("HTTP/1.1 201 Created\n"))
        let decoded = try MapLocalMessageCodec.decode(encoded)
        XCTAssertEqual(decoded.status, 201)
        XCTAssertEqual(decoded.reason, "Created")
        XCTAssertEqual(decoded.headers, headers)
        XCTAssertEqual(decoded.body, "{\"ok\":true}")
    }

    func testMessageCodecAcceptsCRLFAndMissingReason() throws {
        let text = "HTTP/1.1 204\r\nX-A: 1\r\n\r\n"
        let decoded = try MapLocalMessageCodec.decode(text)
        XCTAssertEqual(decoded.status, 204)
        XCTAssertEqual(decoded.reason, "No Content")
        XCTAssertEqual(decoded.headers, [HeaderField(name: "X-A", value: "1")])
        XCTAssertEqual(decoded.body, "")
    }

    func testMessageCodecRejectsInvalidMessages() {
        XCTAssertThrowsError(try MapLocalMessageCodec.decode("")) { error in
            XCTAssertEqual(error as? MapLocalMessageError, .missingStatusLine)
        }
        XCTAssertThrowsError(try MapLocalMessageCodec.decode("GET / HTTP/1.1")) { error in
            XCTAssertEqual(error as? MapLocalMessageError, .invalidStatusLine("GET / HTTP/1.1"))
        }
        XCTAssertThrowsError(try MapLocalMessageCodec.decode("HTTP/1.1 999 Nope")) { error in
            XCTAssertEqual(error as? MapLocalMessageError, .invalidStatusCode("999"))
        }
        XCTAssertThrowsError(try MapLocalMessageCodec.decode("HTTP/1.1 200 OK\nNotAHeader\n\nbody")) { error in
            XCTAssertEqual(error as? MapLocalMessageError, .invalidHeader("NotAHeader"))
        }
    }

    func testFileURLDirectiveParsing() {
        XCTAssertEqual(
            MapLocalMessageCodec.fileURL(in: "prefix\n<FILE_URL=\"~/data/file.json\">\nsuffix"),
            "~/data/file.json"
        )
        XCTAssertEqual(
            MapLocalMessageCodec.fileURL(in: "  <FILE_URL=\"/tmp/a b.png\">  "),
            "/tmp/a b.png"
        )
        XCTAssertNil(MapLocalMessageCodec.fileURL(in: "{\"file\":\"x\"}"))
        XCTAssertNil(MapLocalMessageCodec.fileURL(in: "<FILE_URL=\"\">"))
    }

    // MARK: - JSON validation

    func testJSONValidationAndFormatting() {
        XCTAssertNil(JSONBodyValidator.validate(""))
        XCTAssertNil(JSONBodyValidator.validate("{\"a\":1}"))
        XCTAssertNil(JSONBodyValidator.validate("[1,2,3]"))
        XCTAssertNotNil(JSONBodyValidator.validate("{\"a\":}"))
        XCTAssertTrue(JSONBodyValidator.looksLikeJSON("  {\"a\":1}"))
        XCTAssertFalse(JSONBodyValidator.looksLikeJSON("plain text"))

        let formatted = JSONBodyValidator.format("{\"a\":1,\"b\":[2,3]}")
        XCTAssertNotNil(formatted)
        XCTAssertTrue(formatted?.contains("\n") ?? false)
        XCTAssertNil(JSONBodyValidator.format("not json"))
    }
}
