//
//  RequestSenderTests.swift
//  RequestSenderTests
//
//  Created by Asad Ali on 01/01/2027.
//

import XCTest
import os
import NIOCore
import NIOPosix
import NIOHTTP1
import NIOSSL
import Crypto
import FlowStore
import ProxyCore
@testable import RequestSender

// MARK: - Test server

/// HTTP test server that records every request it receives.
final class SenderTestServer: @unchecked Sendable {
    /// Request received by the test server.
    struct CapturedRequest: Sendable {
        /// HTTP method of the request.
        var method: String
        /// Request target as sent on the wire.
        var uri: String
        /// Request headers in arrival order.
        var headers: [(name: String, value: String)]
        /// Request body bytes.
        var body: Data

        /// Looks up a header value case-insensitively.
        /// - Parameter name: Header name to find.
        /// - Returns: The first matching header value, or `nil` when absent.
        func header(_ name: String) -> String? {
            headers.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value
        }
    }

    /// Event loop group serving the server channel.
    private let group: MultiThreadedEventLoopGroup
    /// Listening channel.
    private let channel: Channel
    /// Requests captured so far.
    private let captured = OSAllocatedUnfairLock(initialState: [CapturedRequest]())
    /// Port the server is listening on.
    let port: Int

    /// Requests captured so far.
    var requests: [CapturedRequest] {
        captured.withLock { $0 }
    }

    /// Starts a server that records requests and answers with the given responder.
    /// - Parameter responder: Closure returning status, headers, and body for each request.
    /// - Throws: An error when the server cannot bind.
    init(responder: @escaping @Sendable (CapturedRequest) -> (HTTPResponseStatus, [(String, String)], Data)) async throws {
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
        self.group = group
        let captured = self.captured
        let bootstrap = ServerBootstrap(group: group)
            .serverChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
            .childChannelInitializer { channel in
                let handler = SenderTestHandler(captured: captured, responder: responder)
                do {
                    let sync = channel.pipeline.syncOperations
                    try sync.addHandler(ByteToMessageHandler(HTTPRequestDecoder()), name: "decoder")
                    try sync.addHandler(HTTPResponseEncoder(), name: "encoder")
                    try sync.addHandler(handler, name: "handler")
                    return channel.eventLoop.makeSucceededVoidFuture()
                } catch {
                    return channel.eventLoop.makeFailedFuture(error)
                }
            }
        let channel = try await bootstrap.bind(host: "127.0.0.1", port: 0).get()
        self.channel = channel
        self.port = channel.localAddress?.port ?? 0
    }

    /// Closes the listening channel and shuts down the event loop group.
    func shutdown() async {
        try? await channel.close().get()
        try? await group.shutdownGracefully()
    }
}

/// Channel handler that records each request and writes the responder's response.
final class SenderTestHandler: ChannelInboundHandler, @unchecked Sendable {
    /// Inbound part type decoded by the HTTP request decoder.
    typealias InboundIn = HTTPServerRequestPart
    /// Outbound part type encoded by the HTTP response encoder.
    typealias OutboundOut = HTTPServerResponsePart

    /// Shared list of captured requests.
    private let captured: OSAllocatedUnfairLock<[SenderTestServer.CapturedRequest]>
    /// Closure returning status, headers, and body for each request.
    private let responder: @Sendable (SenderTestServer.CapturedRequest) -> (HTTPResponseStatus, [(String, String)], Data)
    /// Head of the request currently being received.
    private var head: HTTPRequestHead?
    /// Body bytes accumulated for the current request.
    private var body = Data()

    /// Creates a handler that records requests and answers with the given responder.
    /// - Parameters:
    ///   - captured: Shared list of captured requests.
    ///   - responder: Closure returning status, headers, and body for each request.
    init(
        captured: OSAllocatedUnfairLock<[SenderTestServer.CapturedRequest]>,
        responder: @escaping @Sendable (SenderTestServer.CapturedRequest) -> (HTTPResponseStatus, [(String, String)], Data)
    ) {
        self.captured = captured
        self.responder = responder
    }

    /// Accumulates request parts, records the request, and writes the response.
    /// - Parameters:
    ///   - context: Channel handler context.
    ///   - data: Inbound HTTP request part.
    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let part = unwrapInboundIn(data)
        switch part {
        case .head(let head):
            self.head = head
            self.body = Data()
        case .body(let buffer):
            body.append(Data(buffer.readableBytesView))
        case .end:
            guard let head else { return }
            let request = SenderTestServer.CapturedRequest(
                method: head.method.rawValue,
                uri: head.uri,
                headers: head.headers.map { ($0.name, $0.value) },
                body: body
            )
            captured.withLock { $0.append(request) }
            let (status, headers, responseBody) = responder(request)
            var responseHeaders = HTTPHeaders()
            for (name, value) in headers {
                responseHeaders.add(name: name, value: value)
            }
            responseHeaders.replaceOrAdd(name: "Content-Length", value: String(responseBody.count))
            let responseHead = HTTPResponseHead(version: .http1_1, status: status, headers: responseHeaders)
            context.write(wrapOutboundOut(.head(responseHead)), promise: nil)
            if !responseBody.isEmpty {
                context.write(wrapOutboundOut(.body(.byteBuffer(ByteBuffer(bytes: responseBody)))), promise: nil)
            }
            context.writeAndFlush(wrapOutboundOut(.end(nil)), promise: nil)
        }
    }
}

// MARK: - Tests

/// Tests for request validation, raw editing, and replaying requests through the sender.
final class RequestSenderTests: XCTestCase {
    /// Servers started by the current test, shut down during teardown.
    private var servers: [SenderTestServer] = []

    /// Shuts down every server started by the test.
    override func tearDown() async throws {
        for server in servers {
            await server.shutdown()
        }
        servers.removeAll()
        try await super.tearDown()
    }

    /// Starts a test server and tracks it for teardown.
    /// - Parameter responder: Closure returning status, headers, and body for each request.
    /// - Returns: The started server.
    /// - Throws: An error when the server cannot bind.
    private func startServer(
        responder: @escaping @Sendable (SenderTestServer.CapturedRequest) -> (HTTPResponseStatus, [(String, String)], Data)
    ) async throws -> SenderTestServer {
        let server = try await SenderTestServer(responder: responder)
        servers.append(server)
        return server
    }

    /// Polls the store until the flow with the given identifier leaves the pending state.
    /// - Parameters:
    ///   - store: Store to poll.
    ///   - id: Identifier of the flow to wait for.
    ///   - timeout: Maximum time to wait in seconds.
    /// - Returns: The flow once it is no longer pending.
    /// - Throws: An error when the flow was not recorded before the timeout.
    private func waitForFlow(store: FlowStore, id: Int, timeout: TimeInterval = 3) async throws -> Flow {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let flow = store.flow(id: id), flow.state != .pending {
                return flow
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        return try XCTUnwrap(store.flow(id: id))
    }

    // MARK: - Validation

    /// Verifies URL, header name, header value, and raw message validation reject invalid input.
    func testValidation() {
        XCTAssertThrowsError(try RequestValidator.validateURL("not a url"))
        XCTAssertThrowsError(try RequestValidator.validateURL("ftp://example.com"))
        XCTAssertThrowsError(try RequestValidator.validateURL("http://"))
        XCTAssertNoThrow(try RequestValidator.validateURL("https://example.com/path?x=1"))

        XCTAssertThrowsError(try RequestValidator.validateHeaderName(""))
        XCTAssertThrowsError(try RequestValidator.validateHeaderName("Bad Name"))
        XCTAssertThrowsError(try RequestValidator.validateHeaderName("Bad:Name"))
        XCTAssertNoThrow(try RequestValidator.validateHeaderName("X-Test_1"))

        XCTAssertThrowsError(try RequestValidator.validateHeaderValue("line1\r\nline2"))
        XCTAssertNoThrow(try RequestValidator.validateHeaderValue("ok value"))

        XCTAssertThrowsError(try RequestValidator.parseRaw("", originalFlowID: nil))
        XCTAssertThrowsError(try RequestValidator.parseRaw("GET /only-path HTTP/1.1\r\n\r\n", originalFlowID: nil))
        XCTAssertThrowsError(try RequestValidator.parseRaw("GET http://example.com/ HTTP/1.1\r\nBad Header\r\n\r\n", originalFlowID: nil))
    }

    /// Verifies a draft rendered as raw text parses back into the same request.
    func testRawRoundTrip() throws {
        let draft = RequestDraft(
            method: "POST",
            url: "http://example.com/items?limit=10",
            headers: [
                HeaderField(name: "Content-Type", value: "application/json"),
                HeaderField(name: "X-Test", value: "value")
            ],
            body: Data("{\"name\":\"Ada\"}".utf8),
            bodyMode: .json,
            originalFlowID: 7
        )
        let raw = RequestValidator.rawString(for: draft)
        let parsed = try RequestValidator.parseRaw(raw, originalFlowID: 7)
        XCTAssertEqual(parsed.method, "POST")
        XCTAssertEqual(parsed.url, "http://example.com/items?limit=10")
        XCTAssertEqual(parsed.headers, draft.headers)
        XCTAssertEqual(parsed.body, draft.body)
        XCTAssertEqual(parsed.originalFlowID, 7)
    }

    // MARK: - Sending

    /// Verifies edited query, header, and JSON body reach the server and are recorded as a resent flow.
    func testEditedQueryHeaderAndJSONReachServer() async throws {
        let server = try await startServer { request in
            let echo = "{\"method\":\"\(request.method)\",\"uri\":\"\(request.uri)\",\"header\":\"\(request.header("X-Test") ?? "")\",\"body\":\(String(decoding: request.body, as: UTF8.self))}"
            return (.ok, [("Content-Type", "application/json")], Data(echo.utf8))
        }
        let store = FlowStore()
        let sender = RequestSender(store: store)

        let draft = RequestDraft(
            method: "POST",
            url: "http://127.0.0.1:\(server.port)/items?limit=20",
            headers: [
                HeaderField(name: "Content-Type", value: "application/json"),
                HeaderField(name: "X-Test", value: "new")
            ],
            body: Data("{\"name\":\"Grace\"}".utf8),
            bodyMode: .json,
            originalFlowID: 42
        )
        let flow = try await sender.send(draft)
        let completed = try await waitForFlow(store: store, id: flow.id)

        XCTAssertEqual(completed.state, .completed)
        XCTAssertTrue(completed.isResent)
        XCTAssertEqual(completed.originalFlowID, 42)
        XCTAssertEqual(completed.clientApp, "TrafficLens")
        XCTAssertEqual(completed.response?.status, 200)
        XCTAssertEqual(completed.request.url, "http://127.0.0.1:\(server.port)/items?limit=20")
        XCTAssertEqual(completed.request.body?.text(), "{\"name\":\"Grace\"}")

        let received = try XCTUnwrap(server.requests.first)
        XCTAssertEqual(received.method, "POST")
        XCTAssertEqual(received.uri, "/items?limit=20")
        XCTAssertEqual(received.header("X-Test"), "new")
        XCTAssertEqual(received.body, Data("{\"name\":\"Grace\"}".utf8))
        XCTAssertTrue(String(decoding: completed.response?.body?.data() ?? Data(), as: UTF8.self).contains("\"name\":\"Grace\""))
    }

    /// Verifies sending the same binary draft twice uploads identical bytes both times.
    func testRepeatedUploadIdenticalChecksum() async throws {
        let server = try await startServer { request in
            let digest = SHA256.hash(data: request.body).map { String(format: "%02x", $0) }.joined()
            return (.ok, [("Content-Type", "text/plain")], Data(digest.utf8))
        }
        let store = FlowStore()
        let sender = RequestSender(store: store)
        let payload = Data((0..<(64 * 1024)).map { UInt8(($0 * 31) % 251) })
        let expected = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()

        let draft = RequestDraft(
            method: "POST",
            url: "http://127.0.0.1:\(server.port)/upload",
            headers: [HeaderField(name: "Content-Type", value: "application/octet-stream")],
            body: payload,
            bodyMode: .binary,
            originalFlowID: nil
        )
        let first = try await sender.send(draft)
        let second = try await sender.send(draft)
        let firstFlow = try await waitForFlow(store: store, id: first.id)
        let secondFlow = try await waitForFlow(store: store, id: second.id)

        XCTAssertEqual(firstFlow.response?.body?.text(), expected)
        XCTAssertEqual(secondFlow.response?.body?.text(), expected)
        XCTAssertEqual(firstFlow.request.body?.data(), payload)
        XCTAssertEqual(secondFlow.request.body?.data(), payload)
        XCTAssertEqual(server.requests.count, 2)
        XCTAssertEqual(server.requests[0].body, payload)
        XCTAssertEqual(server.requests[1].body, payload)
    }

    /// Verifies a redirect response is recorded as-is without following the Location header.
    func testDoesNotFollowRedirects() async throws {
        let server = try await startServer { _ in
            (.found, [("Location", "http://127.0.0.1/other")], Data())
        }
        let store = FlowStore()
        let sender = RequestSender(store: store)
        let draft = RequestDraft(
            method: "GET",
            url: "http://127.0.0.1:\(server.port)/redirect",
            headers: [],
            body: nil,
            bodyMode: .none,
            originalFlowID: nil
        )
        let flow = try await sender.send(draft)
        let completed = try await waitForFlow(store: store, id: flow.id)
        XCTAssertEqual(completed.response?.status, 302)
        XCTAssertEqual(completed.response?.header("Location"), "http://127.0.0.1/other")
        XCTAssertEqual(server.requests.count, 1)
    }

    /// Verifies Host and Content-Length are recalculated and proxy hop-by-hop headers are dropped.
    func testRecalculatesContentLengthHostAndDropsProxyHeaders() async throws {
        let server = try await startServer { _ in
            (.ok, [], Data("ok".utf8))
        }
        let store = FlowStore()
        let sender = RequestSender(store: store)
        let draft = RequestDraft(
            method: "POST",
            url: "http://127.0.0.1:\(server.port)/headers",
            headers: [
                HeaderField(name: "Host", value: "wrong.example.com"),
                HeaderField(name: "Content-Length", value: "999"),
                HeaderField(name: "Proxy-Connection", value: "keep-alive"),
                HeaderField(name: "Connection", value: "keep-alive, X-Hop"),
                HeaderField(name: "X-Hop", value: "drop"),
                HeaderField(name: "X-Keep", value: "yes")
            ],
            body: Data("hello".utf8),
            bodyMode: .raw,
            originalFlowID: nil
        )
        let flow = try await sender.send(draft)
        _ = try await waitForFlow(store: store, id: flow.id)

        let received = try XCTUnwrap(server.requests.first)
        XCTAssertEqual(received.header("Host"), "127.0.0.1:\(server.port)")
        XCTAssertEqual(received.header("Content-Length"), "5")
        XCTAssertNil(received.header("Proxy-Connection"))
        XCTAssertNil(received.header("X-Hop"))
        XCTAssertNil(received.header("Connection"))
        XCTAssertEqual(received.header("X-Keep"), "yes")
        XCTAssertEqual(received.body, Data("hello".utf8))
    }

    /// Verifies a Map Local handler answers the request without contacting the server.
    func testMapLocalHookSkipsServer() async throws {
        let server = try await startServer { _ in
            (.ok, [], Data("server".utf8))
        }
        let store = FlowStore()
        let sender = RequestSender(store: store)
        sender.mapLocalHandler = { _ in
            MapLocalResponse(
                ruleName: "Test Rule",
                status: 201,
                reason: "Created",
                headers: [HeaderField(name: "Content-Type", value: "application/json")],
                body: Data("{\"local\":true}".utf8),
                delayMilliseconds: 0
            )
        }
        let draft = RequestDraft(
            method: "GET",
            url: "http://127.0.0.1:\(server.port)/mapped",
            headers: [],
            body: nil,
            bodyMode: .none,
            originalFlowID: 3
        )
        let flow = try await sender.send(draft)
        let completed = try await waitForFlow(store: store, id: flow.id)
        XCTAssertEqual(completed.response?.status, 201)
        XCTAssertEqual(completed.response?.body?.text(), "{\"local\":true}")
        XCTAssertEqual(completed.appliedRule, "Test Rule")
        XCTAssertTrue(completed.isResent)
        XCTAssertEqual(completed.originalFlowID, 3)
        XCTAssertTrue(server.requests.isEmpty)
    }

    /// Verifies a refused connection records a failed flow with the connection error.
    func testConnectionRefusedRecordsFailedFlow() async throws {
        let probe = try await startServer { _ in (.ok, [], Data()) }
        let closedPort = probe.port
        await probe.shutdown()
        servers.removeAll { $0 === probe }
        try await Task.sleep(nanoseconds: 100_000_000)

        let store = FlowStore()
        let sender = RequestSender(store: store)
        let draft = RequestDraft(
            method: "GET",
            url: "http://127.0.0.1:\(closedPort)/nope",
            headers: [],
            body: nil,
            bodyMode: .none,
            originalFlowID: nil
        )
        let flow = try await sender.send(draft)
        let completed = try await waitForFlow(store: store, id: flow.id)
        XCTAssertEqual(completed.state, .failed)
        XCTAssertTrue(completed.error?.contains("Connection refused") ?? false, "Unexpected error: \(completed.error ?? "nil")")
    }
}
