//
//  ProxyCoreTests.swift
//  ProxyCoreTests
//
//  Created by Asad Ali on 01/01/2027.
//

import XCTest
import NIOCore
import NIOHTTP1
import FlowStore
@testable import ProxyCore

final class ProxyCoreTests: XCTestCase {
    // MARK: - Helpers

    private func startProxy(store: FlowStore, port: Int = 0) async throws -> ProxyServer {
        let server = ProxyServer(store: store, configuration: ProxyConfiguration(port: port))
        _ = try await server.start()
        addTeardownBlock {
            await server.stop()
        }
        return server
    }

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

    private func waitForFlowCount(store: FlowStore, count: Int, timeout: TimeInterval = 3) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if store.count >= count { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    private func waitForCompletedFlow(store: FlowStore, timeout: TimeInterval = 3) async throws -> Flow {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let flow = store.snapshot().first, flow.state != .pending {
                return flow
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        return try XCTUnwrap(store.snapshot().first)
    }

    // MARK: - Plain HTTP

    func testPlainGET() async throws {
        let server = try await TestHTTPServer { request in
            TestResponse(
                status: .ok,
                headers: [("Content-Type", "text/plain"), ("X-Server", "test")],
                body: Data("hello world".utf8)
            )
        }
        addTeardownBlock { await server.shutdown() }

        let store = FlowStore()
        let proxy = try await startProxy(store: store)
        let proxyPort = try XCTUnwrap(proxy.port)

        let response = try await TestProxyClient.send(
            proxyPort: proxyPort,
            method: "GET",
            url: "http://127.0.0.1:\(server.port)/hello?name=ada&x=1",
            headers: [("X-Client", "TrafficLensTests"), ("Accept", "*/*")]
        )
        XCTAssertEqual(response.status, 200)
        XCTAssertEqual(response.body, Data("hello world".utf8))
        XCTAssertEqual(response.header("X-Server"), "test")

        let flow = try await waitForCompletedFlow(store: store)
        XCTAssertEqual(flow.state, .completed)
        XCTAssertEqual(flow.request.method, "GET")
        XCTAssertEqual(flow.request.url, "http://127.0.0.1:\(server.port)/hello?name=ada&x=1")
        XCTAssertEqual(flow.request.protocolVersion, "HTTP/1.1")
        XCTAssertEqual(flow.request.queryItems, [QueryItem(name: "name", value: "ada"), QueryItem(name: "x", value: "1")])
        XCTAssertEqual(flow.request.header("X-Client"), "TrafficLensTests")
        XCTAssertEqual(flow.response?.status, 200)
        XCTAssertEqual(flow.response?.reason, "OK")
        XCTAssertEqual(flow.response?.header("Content-Type"), "text/plain")
        XCTAssertEqual(flow.response?.body?.text(), "hello world")
        XCTAssertEqual(flow.transport, .http)
        XCTAssertNotNil(flow.timing.dns)
        XCTAssertNotNil(flow.timing.connect)
        XCTAssertNotNil(flow.timing.firstByte)
        XCTAssertNotNil(flow.timing.end)
        XCTAssertGreaterThan(flow.bytesSent, 0)
        XCTAssertGreaterThan(flow.bytesReceived, 0)
        XCTAssertEqual(flow.connection.remoteHost, "127.0.0.1")
        XCTAssertEqual(flow.connection.remotePort, server.port)
        XCTAssertEqual(flow.connection.remoteIP, "127.0.0.1")
    }

    func testJSONPOST() async throws {
        let server = try await TestHTTPServer { request in
            let echo = "{\"received\":\(String(data: request.body, encoding: .utf8) ?? "null")}"
            return TestResponse(
                status: .created,
                headers: [("Content-Type", "application/json")],
                body: Data(echo.utf8)
            )
        }
        addTeardownBlock { await server.shutdown() }

        let store = FlowStore()
        let proxy = try await startProxy(store: store)
        let proxyPort = try XCTUnwrap(proxy.port)
        let payload = Data("{\"name\":\"Ada\",\"role\":\"engineer\"}".utf8)

        let response = try await TestProxyClient.send(
            proxyPort: proxyPort,
            method: "POST",
            url: "http://127.0.0.1:\(server.port)/users",
            headers: [("Content-Type", "application/json"), ("Accept", "application/json")],
            body: payload
        )
        XCTAssertEqual(response.status, 201)
        XCTAssertEqual(response.body, Data("{\"received\":{\"name\":\"Ada\",\"role\":\"engineer\"}}".utf8))

        let flow = try await waitForCompletedFlow(store: store)
        XCTAssertEqual(flow.request.method, "POST")
        XCTAssertEqual(flow.request.header("Content-Type"), "application/json")
        XCTAssertEqual(flow.request.body?.data(), payload)
        XCTAssertEqual(flow.request.bodySize, payload.count)
        XCTAssertEqual(flow.response?.status, 201)
        XCTAssertEqual(flow.response?.reason, "Created")
        XCTAssertEqual(flow.response?.body?.text(), "{\"received\":{\"name\":\"Ada\",\"role\":\"engineer\"}}")
        XCTAssertTrue(flow.isJSON)
    }

    func testChunkedResponse() async throws {
        let body = Data(String(repeating: "chunk-", count: 2000).utf8)
        let server = try await TestHTTPServer { _ in
            TestResponse(status: .ok, headers: [("Content-Type", "text/plain")], body: body, framing: .chunked)
        }
        addTeardownBlock { await server.shutdown() }

        let store = FlowStore()
        let proxy = try await startProxy(store: store)
        let proxyPort = try XCTUnwrap(proxy.port)

        let response = try await TestProxyClient.send(
            proxyPort: proxyPort,
            url: "http://127.0.0.1:\(server.port)/chunked"
        )
        XCTAssertEqual(response.status, 200)
        XCTAssertEqual(response.body, body)

        let flow = try await waitForCompletedFlow(store: store)
        XCTAssertEqual(flow.state, .completed)
        XCTAssertEqual(flow.response?.body?.data(), body)
    }

    func testCloseDelimitedResponse() async throws {
        let body = Data("close-delimited-body".utf8)
        let server = try await TestHTTPServer { _ in
            TestResponse(status: .ok, headers: [("Content-Type", "text/plain")], body: body, framing: .closeDelimited)
        }
        addTeardownBlock { await server.shutdown() }

        let store = FlowStore()
        let proxy = try await startProxy(store: store)
        let proxyPort = try XCTUnwrap(proxy.port)

        let response = try await TestProxyClient.send(
            proxyPort: proxyPort,
            url: "http://127.0.0.1:\(server.port)/close"
        )
        XCTAssertEqual(response.status, 200)
        XCTAssertEqual(response.body, body)

        let flow = try await waitForCompletedFlow(store: store)
        XCTAssertEqual(flow.state, .completed)
        XCTAssertEqual(flow.response?.body?.data(), body)
    }

    func testGzipResponseKeepsOriginalBytes() async throws {
        let original = Data(String(repeating: "compress me please ", count: 500).utf8)
        let compressed = gzipCompress(original)
        let server = try await TestHTTPServer { _ in
            TestResponse(
                status: .ok,
                headers: [("Content-Type", "text/plain"), ("Content-Encoding", "gzip")],
                body: compressed
            )
        }
        addTeardownBlock { await server.shutdown() }

        let store = FlowStore()
        let proxy = try await startProxy(store: store)
        let proxyPort = try XCTUnwrap(proxy.port)

        let response = try await TestProxyClient.send(
            proxyPort: proxyPort,
            url: "http://127.0.0.1:\(server.port)/gzip"
        )
        XCTAssertEqual(response.status, 200)
        XCTAssertEqual(response.body, compressed)

        let flow = try await waitForCompletedFlow(store: store)
        XCTAssertEqual(flow.response?.body?.data(), compressed)
        let decoded = BodyDecoder.decode(data: try XCTUnwrap(flow.response?.body?.data()), contentEncoding: "gzip")
        XCTAssertEqual(decoded, original)
    }

    func testLargeBodySpillsToFile() async throws {
        let body = Data((0..<(2 * 1024 * 1024)).map { UInt8($0 % 251) })
        let server = try await TestHTTPServer { _ in
            TestResponse(status: .ok, headers: [("Content-Type", "application/octet-stream")], body: body)
        }
        addTeardownBlock { await server.shutdown() }

        let store = FlowStore()
        let proxy = try await startProxy(store: store)
        let proxyPort = try XCTUnwrap(proxy.port)

        let response = try await TestProxyClient.send(
            proxyPort: proxyPort,
            url: "http://127.0.0.1:\(server.port)/large"
        )
        XCTAssertEqual(response.status, 200)
        XCTAssertEqual(response.body.count, body.count)

        let flow = try await waitForCompletedFlow(store: store)
        let storage = try XCTUnwrap(flow.response?.body)
        XCTAssertTrue(storage.isFileBacked)
        XCTAssertEqual(storage.size, body.count)
        let fileURL = try XCTUnwrap(storage.fileURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))
        XCTAssertEqual(try Data(contentsOf: fileURL), body)

        store.clear()
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
    }

    // MARK: - Errors

    func testRejectsNonLoopbackHost() async {
        let store = FlowStore()
        let server = ProxyServer(
            store: store,
            configuration: ProxyConfiguration(host: "0.0.0.0", port: 0)
        )
        do {
            _ = try await server.start()
            XCTFail("Expected a non-loopback host to be rejected")
        } catch let error as ProxyError {
            if case .bindFailed(let message) = error {
                XCTAssertTrue(message.contains("loopback"))
            } else {
                XCTFail("Unexpected error: \(error)")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testConnectionRefused() async throws {
        // Find a port that is closed.
        let probe = try EchoServer()
        let closedPort = probe.port
        probe.stop()
        try await Task.sleep(nanoseconds: 100_000_000)

        let store = FlowStore()
        let proxy = try await startProxy(store: store)
        let proxyPort = try XCTUnwrap(proxy.port)

        let response = try await TestProxyClient.send(
            proxyPort: proxyPort,
            url: "http://127.0.0.1:\(closedPort)/nope"
        )
        XCTAssertEqual(response.status, 502)
        XCTAssertTrue(String(data: response.body, encoding: .utf8)?.contains("Connection refused") ?? false)

        let flow = try await waitForCompletedFlow(store: store)
        XCTAssertEqual(flow.state, .failed)
        XCTAssertTrue(flow.error?.contains("Connection refused") ?? false)
    }

    func testLoopRejection() async throws {
        let store = FlowStore()
        let proxy = try await startProxy(store: store)
        let proxyPort = try XCTUnwrap(proxy.port)

        let response = try await TestProxyClient.send(
            proxyPort: proxyPort,
            url: "http://127.0.0.1:\(proxyPort)/loop"
        )
        XCTAssertEqual(response.status, 400)
        XCTAssertTrue(String(data: response.body, encoding: .utf8)?.contains("loop back") ?? false)

        let flow = try await waitForCompletedFlow(store: store)
        XCTAssertEqual(flow.state, .failed)
        XCTAssertTrue(flow.error?.contains("loop back") ?? false)
    }

    func testDNSFailure() async throws {
        let store = FlowStore()
        let proxy = try await startProxy(store: store)
        let proxyPort = try XCTUnwrap(proxy.port)

        let response = try await TestProxyClient.send(
            proxyPort: proxyPort,
            url: "http://trafficlens-does-not-exist.invalid/",
            timeout: .seconds(20)
        )
        XCTAssertEqual(response.status, 502)
        XCTAssertTrue(String(data: response.body, encoding: .utf8)?.contains("DNS lookup failed") ?? false)

        let flow = try await waitForCompletedFlow(store: store)
        XCTAssertEqual(flow.state, .failed)
        XCTAssertTrue(flow.error?.contains("DNS lookup failed") ?? false)
    }

    func testPauseStopsRecordingButKeepsForwarding() async throws {
        let server = try await TestHTTPServer { _ in
            TestResponse(status: .ok, body: Data("still here".utf8))
        }
        addTeardownBlock { await server.shutdown() }

        let store = FlowStore()
        let proxy = try await startProxy(store: store)
        let proxyPort = try XCTUnwrap(proxy.port)

        proxy.isRecording = false
        let pausedResponse = try await TestProxyClient.send(
            proxyPort: proxyPort,
            url: "http://127.0.0.1:\(server.port)/paused"
        )
        XCTAssertEqual(pausedResponse.status, 200)
        XCTAssertEqual(pausedResponse.body, Data("still here".utf8))
        XCTAssertEqual(store.count, 0)

        proxy.isRecording = true
        let recordedResponse = try await TestProxyClient.send(
            proxyPort: proxyPort,
            url: "http://127.0.0.1:\(server.port)/recorded"
        )
        XCTAssertEqual(recordedResponse.status, 200)
        try await waitForFlowCount(store: store, count: 1)
        XCTAssertEqual(store.count, 1)
    }

    func testPortInUse() async throws {
        let store = FlowStore()
        let first = try await startProxy(store: store)
        let port = try XCTUnwrap(first.port)

        let second = ProxyServer(store: store, configuration: ProxyConfiguration(port: port))
        do {
            _ = try await second.start()
            XCTFail("Expected portInUse")
        } catch let error as ProxyError {
            XCTAssertEqual(error, .portInUse(port))
        }
    }

    // MARK: - CONNECT and WebSocket

    func testConnectTunnel() async throws {
        let echo = try EchoServer()
        addTeardownBlock { echo.stop() }

        let store = FlowStore()
        let proxy = try await startProxy(store: store)
        let proxyPort = try XCTUnwrap(proxy.port)

        let socket = try RawSocket(port: proxyPort)
        try socket.write("CONNECT 127.0.0.1:\(echo.port) HTTP/1.1\r\nHost: 127.0.0.1:\(echo.port)\r\n\r\n")
        let head = try socket.readUntil(Data("\r\n\r\n".utf8))
        let headText = String(decoding: head, as: UTF8.self)
        XCTAssertTrue(headText.contains("200"), "Expected 200, got: \(headText)")

        try socket.write("ping")
        let echoed = try socket.read()
        XCTAssertEqual(echoed, Data("ping".utf8))

        let flow = try await waitForCompletedFlow(store: store)
        XCTAssertEqual(flow.request.method, "CONNECT")
        XCTAssertEqual(flow.transport, .httpsTunnelled)
        XCTAssertEqual(flow.response?.status, 200)
        XCTAssertEqual(flow.state, .completed)
    }

    func testWebSocketUpgradePassthrough() async throws {
        let echo = try EchoServer(websocket: true)
        addTeardownBlock { echo.stop() }

        let store = FlowStore()
        let proxy = try await startProxy(store: store)
        let proxyPort = try XCTUnwrap(proxy.port)

        let socket = try RawSocket(port: proxyPort)
        let request = "GET http://127.0.0.1:\(echo.port)/ws HTTP/1.1\r\n"
            + "Host: 127.0.0.1:\(echo.port)\r\n"
            + "Upgrade: websocket\r\n"
            + "Connection: Upgrade\r\n"
            + "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n"
            + "Sec-WebSocket-Version: 13\r\n"
            + "\r\n"
        try socket.write(request)
        let head = try socket.readUntil(Data("\r\n\r\n".utf8))
        let headText = String(decoding: head, as: UTF8.self)
        XCTAssertTrue(headText.contains("101"), "Expected 101, got: \(headText)")

        try socket.write("frame-bytes")
        let echoed = try socket.read()
        XCTAssertEqual(echoed, Data("frame-bytes".utf8))

        let flow = try await waitForCompletedFlow(store: store)
        XCTAssertEqual(flow.request.method, "GET")
        XCTAssertEqual(flow.response?.status, 101)
        XCTAssertEqual(flow.state, .completed)
    }

    // MARK: - Decompression

    func testBodyDecoder() throws {
        let original = Data(String(repeating: "TrafficLens decompression test. ", count: 200).utf8)

        let gzip = gzipCompress(original)
        XCTAssertEqual(BodyDecoder.decode(data: gzip, contentEncoding: "gzip"), original)

        let zlibDeflate = zlibCompress(original, windowBits: 15)
        XCTAssertEqual(BodyDecoder.decode(data: zlibDeflate, contentEncoding: "deflate"), original)

        let rawDeflate = zlibCompress(original, windowBits: -15)
        XCTAssertEqual(BodyDecoder.decode(data: rawDeflate, contentEncoding: "deflate"), original)

        if let brotli = brotliCompress(original) {
            XCTAssertEqual(BodyDecoder.decode(data: brotli, contentEncoding: "br"), original)
        } else {
            print("Brotli encoding is not available in this environment; skipping encode/decode check")
        }

        XCTAssertEqual(BodyDecoder.decode(data: original, contentEncoding: "identity"), original)
        XCTAssertNil(BodyDecoder.decode(data: original, contentEncoding: "unknown"))
    }

    // MARK: - Utilities

    func testParseTarget() throws {
        let absolute = HTTPRequestHead(version: .http1_1, method: .GET, uri: "http://example.com:8080/a/b?x=1&y=two%20words", headers: HTTPHeaders())
        let target = try HTTPUtilities.parseTarget(head: absolute)
        XCTAssertEqual(target.host, "example.com")
        XCTAssertEqual(target.port, 8080)
        XCTAssertEqual(target.originForm, "/a/b?x=1&y=two%20words")
        XCTAssertEqual(target.scheme, "http")
        XCTAssertEqual(HTTPUtilities.queryItems(from: target.originForm), [
            QueryItem(name: "x", value: "1"),
            QueryItem(name: "y", value: "two words")
        ])

        var headers = HTTPHeaders()
        headers.add(name: "Host", value: "example.org")
        let origin = HTTPRequestHead(version: .http1_1, method: .GET, uri: "/path", headers: headers)
        let originTarget = try HTTPUtilities.parseTarget(head: origin)
        XCTAssertEqual(originTarget.host, "example.org")
        XCTAssertEqual(originTarget.port, 80)
        XCTAssertEqual(originTarget.absoluteURL, "http://example.org/path")

        let ipv6 = HTTPRequestHead(version: .http1_1, method: .GET, uri: "http://[::1]:9000/x", headers: HTTPHeaders())
        let ipv6Target = try HTTPUtilities.parseTarget(head: ipv6)
        XCTAssertEqual(ipv6Target.host, "::1")
        XCTAssertEqual(ipv6Target.port, 9000)
    }

    func testLoopbackDetection() {
        XCTAssertTrue(HTTPUtilities.isLoopback(host: "localhost"))
        XCTAssertTrue(HTTPUtilities.isLoopback(host: "127.0.0.1"))
        XCTAssertTrue(HTTPUtilities.isLoopback(host: "127.1.2.3"))
        XCTAssertTrue(HTTPUtilities.isLoopback(host: "::1"))
        XCTAssertTrue(HTTPUtilities.isLoopback(host: "[::1]"))
        XCTAssertFalse(HTTPUtilities.isLoopback(host: "example.com"))
        XCTAssertFalse(HTTPUtilities.isLoopback(host: "10.0.0.1"))
    }

    func testHopByHopHeaderStripping() {
        var headers = HTTPHeaders()
        headers.add(name: "Host", value: "example.com")
        headers.add(name: "Proxy-Connection", value: "keep-alive")
        headers.add(name: "Proxy-Authorization", value: "Basic abc")
        headers.add(name: "Connection", value: "keep-alive, X-Custom")
        headers.add(name: "X-Custom", value: "drop-me")
        headers.add(name: "X-Keep", value: "yes")

        let forwarded = HTTPUtilities.forwardedRequestHeaders(headers, isUpgrade: false)
        XCTAssertNil(forwarded.first(name: "Proxy-Connection"))
        XCTAssertNil(forwarded.first(name: "Proxy-Authorization"))
        XCTAssertNil(forwarded.first(name: "Connection"))
        XCTAssertNil(forwarded.first(name: "X-Custom"))
        XCTAssertEqual(forwarded.first(name: "X-Keep"), "yes")
        XCTAssertEqual(forwarded.first(name: "Host"), "example.com")

        var upgradeHeaders = HTTPHeaders()
        upgradeHeaders.add(name: "Upgrade", value: "websocket")
        upgradeHeaders.add(name: "Connection", value: "Upgrade")
        upgradeHeaders.add(name: "Sec-WebSocket-Key", value: "abc")
        let upgradeForwarded = HTTPUtilities.forwardedRequestHeaders(upgradeHeaders, isUpgrade: true)
        XCTAssertEqual(upgradeForwarded.first(name: "Upgrade"), "websocket")
        XCTAssertEqual(upgradeForwarded.first(name: "Connection"), "Upgrade")
        XCTAssertEqual(upgradeForwarded.first(name: "Sec-WebSocket-Key"), "abc")
    }
}
