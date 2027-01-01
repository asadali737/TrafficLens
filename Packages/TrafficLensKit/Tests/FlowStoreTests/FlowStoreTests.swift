//
//  FlowStoreTests.swift
//  FlowStoreTests
//
//  Created by Asad Ali on 01/01/2027.
//

import XCTest
@testable import FlowStore

/// Tests for flow recording, event delivery, body storage, filtering, and saved API calls.
final class FlowStoreTests: XCTestCase {
    /// Builds a recorded request with the given URL, method, and headers.
    /// - Parameters:
    ///   - url: Request URL.
    ///   - method: HTTP method.
    ///   - headers: Request headers.
    /// - Returns: A recorded request with no query items or cookies.
    private func makeRequest(url: String = "http://example.com/path?a=1", method: String = "GET", headers: [HeaderField] = []) -> RecordedRequest {
        RecordedRequest(
            method: method,
            url: url,
            protocolVersion: "HTTP/1.1",
            headers: headers,
            queryItems: [],
            cookies: []
        )
    }

    /// Verifies a flow starts pending and records response, timing, and byte counts when completed.
    func testBeginAndCompleteFlow() {
        let store = FlowStore()
        let start = Date()
        let id = store.beginFlow(
            request: makeRequest(),
            clientApp: "TestApp",
            transport: .http,
            timing: FlowTiming(start: start),
            connection: ConnectionInfo(remoteHost: "example.com", remotePort: 80)
        )
        XCTAssertEqual(id, 1)
        XCTAssertEqual(store.count, 1)
        XCTAssertEqual(store.flow(id: id)?.state, .pending)

        let response = RecordedResponse(
            status: 200,
            reason: "OK",
            protocolVersion: "HTTP/1.1",
            headers: [HeaderField(name: "Content-Type", value: "application/json")],
            body: .inline(Data("{\"ok\":true}".utf8)),
            bodySize: 11
        )
        let end = start.addingTimeInterval(0.25)
        store.completeFlow(
            id: id,
            response: response,
            timing: FlowTiming(start: start, dns: 0.01, connect: 0.02, firstByte: 0.1, end: end),
            connection: ConnectionInfo(remoteHost: "example.com", remoteIP: "93.184.216.34", remotePort: 80),
            bytesSent: 100,
            bytesReceived: 200
        )

        let flow = store.flow(id: id)
        XCTAssertEqual(flow?.state, .completed)
        XCTAssertEqual(flow?.response?.status, 200)
        XCTAssertEqual(flow?.response?.body?.text(), "{\"ok\":true}")
        XCTAssertEqual(flow?.bytesSent, 100)
        XCTAssertEqual(flow?.bytesReceived, 200)
        XCTAssertEqual(flow?.duration ?? 0, 0.25, accuracy: 0.0001)
        XCTAssertEqual(flow?.isJSON, true)
    }

    /// Verifies failing a flow marks it failed and stores the error message.
    func testFailFlow() {
        let store = FlowStore()
        let id = store.beginFlow(
            request: makeRequest(),
            clientApp: "Unknown",
            transport: .http,
            timing: FlowTiming(start: Date()),
            connection: ConnectionInfo()
        )
        store.failFlow(
            id: id,
            error: "Connection refused",
            timing: FlowTiming(start: Date(), end: Date()),
            connection: ConnectionInfo(),
            bytesSent: 0,
            bytesReceived: 0
        )
        let flow = store.flow(id: id)
        XCTAssertEqual(flow?.state, .failed)
        XCTAssertEqual(flow?.error, "Connection refused")
    }

    /// Verifies deleting removes a single flow and clearing removes every flow.
    func testDeleteAndClear() {
        let store = FlowStore()
        let first = store.beginFlow(request: makeRequest(), clientApp: "A", transport: .http, timing: FlowTiming(), connection: ConnectionInfo())
        let second = store.beginFlow(request: makeRequest(), clientApp: "B", transport: .http, timing: FlowTiming(), connection: ConnectionInfo())

        store.delete(ids: [first])
        XCTAssertNil(store.flow(id: first))
        XCTAssertEqual(store.snapshot().map(\.id), [second])

        store.clear()
        XCTAssertEqual(store.count, 0)
        XCTAssertTrue(store.snapshot().isEmpty)
    }

    /// Verifies subscribers receive upsert, remove, and clear events in order.
    func testEvents() async {
        let store = FlowStore()
        let stream = store.events()
        let collector = Task<[FlowStore.Event], Never> {
            var events: [FlowStore.Event] = []
            for await event in stream {
                events.append(event)
                if events.count == 4 { break }
            }
            return events
        }
        // Give the stream a moment to register its continuation.
        try? await Task.sleep(nanoseconds: 50_000_000)

        let id = store.beginFlow(request: makeRequest(), clientApp: "A", transport: .http, timing: FlowTiming(), connection: ConnectionInfo())
        store.completeFlow(
            id: id,
            response: RecordedResponse(
                status: 200,
                reason: "OK",
                protocolVersion: "HTTP/1.1",
                headers: [],
                body: nil,
                bodySize: 0
            ),
            timing: FlowTiming(start: Date(), end: Date()),
            connection: ConnectionInfo(),
            bytesSent: 0,
            bytesReceived: 0
        )
        store.delete(ids: [id])
        store.clear()

        let events = await collector.value
        XCTAssertEqual(events.count, 4)
        if case .upsert(let flow) = events[0] {
            XCTAssertEqual(flow.id, id)
        } else {
            XCTFail("Expected upsert")
        }
        if case .upsert(let flow) = events[1] {
            XCTAssertEqual(flow.state, .completed)
        } else {
            XCTFail("Expected upsert")
        }
        if case .remove(let ids) = events[2] {
            XCTAssertEqual(ids, [id])
        } else {
            XCTFail("Expected remove")
        }
        if case .clear = events[3] {
            // expected
        } else {
            XCTFail("Expected clear")
        }
    }

    /// Verifies bodies above the threshold are written to a file that can be removed.
    func testBodyAccumulatorSpillsToFile() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("TrafficLensTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let accumulator = BodyAccumulator(tempDirectory: directory, threshold: 16)
        let payload = Data((0..<100).map { UInt8($0 % 251) })
        accumulator.append(payload.prefix(10))
        accumulator.append(payload.dropFirst(10))
        let storage = try XCTUnwrap(accumulator.finish())
        guard case .file(let url, let size) = storage else {
            return XCTFail("Expected file-backed body")
        }
        XCTAssertEqual(size, 100)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(try Data(contentsOf: url), payload)
        storage.removingFile()
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    /// Verifies bodies below the threshold stay in memory.
    func testBodyAccumulatorKeepsSmallBodiesInline() throws {
        let accumulator = BodyAccumulator(tempDirectory: FileManager.default.temporaryDirectory, threshold: 1024)
        accumulator.append(Data("hello".utf8))
        let storage = try XCTUnwrap(accumulator.finish())
        guard case .inline(let data) = storage else {
            return XCTFail("Expected inline body")
        }
        XCTAssertEqual(data, Data("hello".utf8))
    }

    /// Verifies inline and file-backed body storage survive a JSON encode/decode round trip.
    func testBodyStorageCodableRoundTrip() throws {
        let inline = BodyStorage.inline(Data([1, 2, 3]))
        let encoded = try JSONEncoder().encode(inline)
        let decoded = try JSONDecoder().decode(BodyStorage.self, from: encoded)
        XCTAssertEqual(decoded, inline)

        let file = BodyStorage.file(URL(fileURLWithPath: "/tmp/example.bin"), size: 42)
        let fileEncoded = try JSONEncoder().encode(file)
        let fileDecoded = try JSONDecoder().decode(BodyStorage.self, from: fileEncoded)
        XCTAssertEqual(fileDecoded, file)
    }

    /// Verifies request cookies and Set-Cookie attributes are parsed from headers.
    func testCookieParsing() {
        let requestHeaders = [
            HeaderField(name: "Cookie", value: "session=abc123; theme=dark"),
            HeaderField(name: "Cookie", value: "extra=1")
        ]
        let cookies = Cookie.requestCookies(from: requestHeaders)
        XCTAssertEqual(cookies.map(\.name), ["session", "theme", "extra"])
        XCTAssertEqual(cookies.map(\.value), ["abc123", "dark", "1"])

        let responseHeaders = [
            HeaderField(name: "Set-Cookie", value: "sid=xyz; Path=/; HttpOnly; Secure; SameSite=Lax")
        ]
        let setCookies = Cookie.setCookies(from: responseHeaders)
        XCTAssertEqual(setCookies.count, 1)
        XCTAssertEqual(setCookies[0].name, "sid")
        XCTAssertEqual(setCookies[0].value, "xyz")
        XCTAssertEqual(setCookies[0].attributes["Path"], "/")
        XCTAssertEqual(setCookies[0].attributes["HttpOnly"], "")
        XCTAssertEqual(setCookies[0].attributes["SameSite"], "Lax")
    }

    /// Verifies filters match flows by text field, content kind, and source.
    func testFilter() {
        let store = FlowStore()
        let jsonID = store.beginFlow(
            request: makeRequest(url: "http://api.example.com/users?id=7", method: "POST", headers: [HeaderField(name: "X-Token", value: "secret")]),
            clientApp: "Safari",
            transport: .http,
            timing: FlowTiming(),
            connection: ConnectionInfo()
        )
        store.completeFlow(
            id: jsonID,
            response: RecordedResponse(
                status: 201,
                reason: "Created",
                protocolVersion: "HTTP/1.1",
                headers: [HeaderField(name: "Content-Type", value: "application/json")],
                body: .inline(Data("{\"name\":\"Ada\"}".utf8)),
                bodySize: 14
            ),
            timing: FlowTiming(),
            connection: ConnectionInfo(),
            bytesSent: 10,
            bytesReceived: 20
        )
        let imageID = store.beginFlow(
            request: makeRequest(url: "https://cdn.example.com/logo.png", method: "GET"),
            clientApp: "curl",
            transport: .httpsTunnelled,
            timing: FlowTiming(),
            connection: ConnectionInfo()
        )
        store.completeFlow(
            id: imageID,
            response: RecordedResponse(
                status: 200,
                reason: "OK",
                protocolVersion: "HTTP/1.1",
                headers: [HeaderField(name: "Content-Type", value: "image/png")],
                body: .inline(Data([0x89, 0x50, 0x4E, 0x47])),
                bodySize: 4
            ),
            timing: FlowTiming(),
            connection: ConnectionInfo(),
            bytesSent: 10,
            bytesReceived: 20
        )
        let flows = store.snapshot()
        XCTAssertEqual(flows.count, 2)

        XCTAssertEqual(flows.filter { FlowFilter(text: "users", field: .url).matches($0) }.map(\.id), [jsonID])
        XCTAssertEqual(flows.filter { FlowFilter(text: "POST", field: .method).matches($0) }.map(\.id), [jsonID])
        XCTAssertEqual(flows.filter { FlowFilter(text: "201", field: .status).matches($0) }.map(\.id), [jsonID])
        XCTAssertEqual(flows.filter { FlowFilter(text: "X-Token", field: .requestHeader).matches($0) }.map(\.id), [jsonID])
        XCTAssertEqual(flows.filter { FlowFilter(text: "application/json", field: .responseHeader).matches($0) }.map(\.id), [jsonID])
        XCTAssertEqual(flows.filter { FlowFilter(text: "Ada", field: .body).matches($0) }.map(\.id), [jsonID])
        XCTAssertEqual(flows.filter { FlowFilter(contentKind: .json).matches($0) }.map(\.id), [jsonID])
        XCTAssertEqual(flows.filter { FlowFilter(contentKind: .image).matches($0) }.map(\.id), [imageID])
        XCTAssertEqual(flows.filter { FlowFilter(contentKind: .http).matches($0) }.map(\.id), [jsonID])
        XCTAssertEqual(flows.filter { FlowFilter(contentKind: .https).matches($0) }.map(\.id), [imageID])
        XCTAssertEqual(flows.filter { FlowFilter(source: .app("Safari")).matches($0) }.map(\.id), [jsonID])
        XCTAssertEqual(flows.filter { FlowFilter(source: .domain("cdn.example.com")).matches($0) }.map(\.id), [imageID])
    }

    /// Verifies recording ten thousand flows stays within the time budget and remains searchable.
    func testTenThousandFlowsStayFast() {
        let store = FlowStore()
        let start = Date()
        for index in 0..<10_000 {
            let id = store.beginFlow(
                request: makeRequest(url: "http://api.example.com/items/\(index)?page=\(index % 10)"),
                clientApp: index % 2 == 0 ? "Safari" : "curl",
                transport: .http,
                timing: FlowTiming(),
                connection: ConnectionInfo(remoteHost: "api.example.com", remotePort: 80)
            )
            store.completeFlow(
                id: id,
                response: RecordedResponse(
                    status: 200,
                    reason: "OK",
                    protocolVersion: "HTTP/1.1",
                    headers: [HeaderField(name: "Content-Type", value: "application/json")],
                    body: .inline(Data("{\"index\":\(index)}".utf8)),
                    bodySize: 12
                ),
                timing: FlowTiming(start: Date(), end: Date()),
                connection: ConnectionInfo(remoteHost: "api.example.com", remotePort: 80),
                bytesSent: 100,
                bytesReceived: 200
            )
        }
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertEqual(store.count, 10_000)
        XCTAssertLessThan(elapsed, 5.0, "Recording 10,000 flows should stay fast")
        XCTAssertEqual(store.snapshot().count, 10_000)
        XCTAssertEqual(store.flow(id: 10_000)?.response?.status, 200)

        let filtered = store.snapshot().filter { FlowFilter(text: "items/9999", field: .url).matches($0) }
        XCTAssertEqual(filtered.count, 1)
        XCTAssertEqual(filtered.first?.id, 10_000)
    }

    // MARK: - Saved API calls

    /// Builds a completed flow for saved API call tests.
    /// - Parameters:
    ///   - id: Flow identifier.
    ///   - body: Optional request body storage.
    /// - Returns: A completed flow with a JSON request and response.
    private func makeFlow(id: Int = 1, body: BodyStorage? = nil) -> Flow {
        Flow(
            id: id,
            clientApp: "Safari",
            state: .completed,
            transport: .httpsDecrypted,
            request: RecordedRequest(
                method: "POST",
                url: "https://api.example.com/v1/orders?page=2",
                protocolVersion: "HTTP/1.1",
                headers: [HeaderField(name: "Content-Type", value: "application/json")],
                body: body,
                bodySize: body?.size ?? 0
            ),
            response: RecordedResponse(
                status: 201,
                reason: "Created",
                protocolVersion: "HTTP/1.1",
                headers: [HeaderField(name: "Content-Type", value: "application/json")],
                body: .inline(Data("{\"id\":42}".utf8)),
                bodySize: 9
            ),
            timing: FlowTiming(start: Date(), end: Date().addingTimeInterval(0.2)),
            connection: ConnectionInfo(remoteHost: "api.example.com", remotePort: 443),
            bytesSent: 120,
            bytesReceived: 240
        )
    }

    /// Verifies a saved API call persists to disk, reloads with its bodies, and deletes cleanly.
    func testSavedAPICallRoundTripAndDelete() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SavedAPICallTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: directory)
        }

        let store = SavedAPICallStore(directory: directory)
        let flow = makeFlow(body: .inline(Data("{\"name\":\"Ada\"}".utf8)))
        let saved = try XCTUnwrap(store.save(flow: flow))
        XCTAssertEqual(saved.name, "POST /v1/orders")
        XCTAssertEqual(store.calls.map(\.id), [saved.id])
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL(for: saved.id).path))

        let reloaded = SavedAPICallStore(directory: directory)
        XCTAssertEqual(reloaded.calls.count, 1)
        let restored = try XCTUnwrap(reloaded.calls.first)
        XCTAssertEqual(restored.id, saved.id)
        XCTAssertEqual(restored.flow.request.url, flow.request.url)
        XCTAssertEqual(restored.flow.request.body?.text(), "{\"name\":\"Ada\"}")
        XCTAssertEqual(restored.flow.response?.status, 201)
        XCTAssertEqual(restored.flow.response?.body?.text(), "{\"id\":42}")

        reloaded.delete(id: saved.id)
        XCTAssertTrue(reloaded.calls.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL(for: saved.id).path))
        XCTAssertTrue(SavedAPICallStore(directory: directory).calls.isEmpty)
    }

    /// Verifies file-backed request bodies are copied inline when a call is saved.
    func testSavedAPICallInlinesFileBackedBodies() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SavedAPICallTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: directory)
        }
        let bodyFile = directory.appendingPathComponent("body.bin")
        try Data("large body".utf8).write(to: bodyFile)

        let store = SavedAPICallStore(directory: directory.appendingPathComponent("saved", isDirectory: true))
        let flow = makeFlow(body: .file(bodyFile, size: 10))
        let saved = try XCTUnwrap(store.save(flow: flow))
        try FileManager.default.removeItem(at: bodyFile)

        let reloaded = SavedAPICallStore(directory: directory.appendingPathComponent("saved", isDirectory: true))
        let restored = try XCTUnwrap(reloaded.calls.first { $0.id == saved.id })
        XCTAssertEqual(restored.flow.request.body?.text(), "large body")
        XCTAssertFalse(restored.flow.request.body?.isFileBacked ?? true)
    }
}
