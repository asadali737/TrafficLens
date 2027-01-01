//
//  MapLocalProxyTests.swift
//  ProxyCoreTests
//
//  Created by Asad Ali on 01/01/2027.
//

import XCTest
import NIOCore
import NIOHTTP1
import FlowStore
import os
@testable import ProxyCore

/// Map Local provider that returns a single configurable override for every request.
final class MockMapLocalProvider: MapLocalProviding, @unchecked Sendable {
    /// Lock protecting the configured override.
    private let value = OSAllocatedUnfairLock<MapLocalOverride?>(initialState: nil)

    /// Override returned for every request, or `nil` to let requests through.
    var overrideValue: MapLocalOverride? {
        get { value.withLock { $0 } }
        set { value.withLock { $0 = newValue } }
    }

    /// Returns the configured override regardless of the request.
    /// - Parameter request: Request being matched.
    /// - Returns: The configured override, or `nil` when none is set.
    func override(for request: RecordedRequest) -> MapLocalOverride? {
        value.withLock { $0 }
    }
}

/// Tests for Map Local responses served by the proxy without contacting the origin.
final class MapLocalProxyTests: XCTestCase {
    /// Starts a proxy on an ephemeral port and registers its shutdown as a teardown block.
    /// - Parameters:
    ///   - store: Store that receives captured flows.
    ///   - mapLocal: Provider that supplies Map Local overrides.
    /// - Returns: The started proxy server.
    /// - Throws: An error when the proxy fails to start.
    private func startProxy(store: FlowStore, mapLocal: any MapLocalProviding) async throws -> ProxyServer {
        let server = ProxyServer(
            store: store,
            configuration: ProxyConfiguration(port: 0),
            mapLocal: mapLocal
        )
        _ = try await server.start()
        addTeardownBlock {
            await server.stop()
        }
        return server
    }

    /// Polls the store until the first flow leaves the pending state.
    /// - Parameters:
    ///   - store: Store to poll.
    ///   - timeout: Maximum time to wait in seconds.
    /// - Returns: The first flow in the store.
    /// - Throws: An error when no flow was recorded before the timeout.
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

    /// Builds a Map Local override with text headers and the given body.
    /// - Parameters:
    ///   - ruleName: Name of the rule that produced the override.
    ///   - status: HTTP status code to return.
    ///   - body: Response body text.
    ///   - delay: Artificial delay in milliseconds.
    ///   - errorMessage: Optional error message that flags the flow as failed.
    /// - Returns: A Map Local override ready to serve.
    private func mappedOverride(
        ruleName: String = "Test Rule",
        status: Int = 500,
        body: String = "mapped body",
        delay: Int = 0,
        errorMessage: String? = nil
    ) -> MapLocalOverride {
        let data = Data(body.utf8)
        return MapLocalOverride(
            ruleName: ruleName,
            status: status,
            reason: status == 500 ? "Internal Server Error" : "OK",
            headers: [
                HeaderField(name: "Content-Type", value: "text/plain; charset=utf-8"),
                HeaderField(name: "Content-Length", value: String(data.count)),
                HeaderField(name: "X-Map-Local", value: ruleName)
            ],
            body: data,
            delayMilliseconds: delay,
            errorMessage: errorMessage
        )
    }

    /// Verifies a mapped response is returned from the rule and the origin server is never contacted.
    func testMappedRequestNeverReachesServer() async throws {
        let hits = OSAllocatedUnfairLock(initialState: 0)
        let server = try await TestHTTPServer { _ in
            hits.withLock { $0 += 1 }
            return TestResponse(status: .ok, headers: [("Content-Type", "text/plain")], body: Data("real".utf8))
        }
        addTeardownBlock { await server.shutdown() }

        let provider = MockMapLocalProvider()
        provider.overrideValue = mappedOverride()
        let store = FlowStore()
        let proxy = try await startProxy(store: store, mapLocal: provider)
        let proxyPort = try XCTUnwrap(proxy.port)

        let response = try await TestProxyClient.send(
            proxyPort: proxyPort,
            url: "http://127.0.0.1:\(server.port)/mapped"
        )
        XCTAssertEqual(response.status, 500)
        XCTAssertEqual(response.reason, "Internal Server Error")
        XCTAssertEqual(response.body, Data("mapped body".utf8))
        XCTAssertEqual(response.header("X-Map-Local"), "Test Rule")
        XCTAssertEqual(response.header("Content-Length"), "11")
        XCTAssertEqual(hits.withLock { $0 }, 0)

        let flow = try await waitForCompletedFlow(store: store)
        XCTAssertEqual(flow.state, .completed)
        XCTAssertEqual(flow.appliedRule, "Test Rule")
        XCTAssertEqual(flow.response?.status, 500)
        XCTAssertEqual(flow.response?.body?.text(), "mapped body")
        XCTAssertEqual(flow.bytesSent, 0)
        XCTAssertGreaterThan(flow.bytesReceived, 0)
        XCTAssertNotNil(flow.timing.firstByte)
        XCTAssertNotNil(flow.timing.end)
    }

    /// Verifies clearing the override restores the real origin response and records the applied rule per flow.
    func testDisablingRuleRestoresRealResponse() async throws {
        let server = try await TestHTTPServer { _ in
            TestResponse(status: .ok, headers: [("Content-Type", "text/plain")], body: Data("real".utf8))
        }
        addTeardownBlock { await server.shutdown() }

        let provider = MockMapLocalProvider()
        let store = FlowStore()
        let proxy = try await startProxy(store: store, mapLocal: provider)
        let proxyPort = try XCTUnwrap(proxy.port)
        let url = "http://127.0.0.1:\(server.port)/toggle"

        let real = try await TestProxyClient.send(proxyPort: proxyPort, url: url)
        XCTAssertEqual(real.status, 200)
        XCTAssertEqual(real.body, Data("real".utf8))

        provider.overrideValue = mappedOverride(status: 200, body: "mapped")
        let mapped = try await TestProxyClient.send(proxyPort: proxyPort, url: url)
        XCTAssertEqual(mapped.status, 200)
        XCTAssertEqual(mapped.body, Data("mapped".utf8))

        provider.overrideValue = nil
        let restored = try await TestProxyClient.send(proxyPort: proxyPort, url: url)
        XCTAssertEqual(restored.status, 200)
        XCTAssertEqual(restored.body, Data("real".utf8))

        let flows = store.snapshot()
        XCTAssertEqual(flows.count, 3)
        XCTAssertNil(flows[0].appliedRule)
        XCTAssertEqual(flows[1].appliedRule, "Test Rule")
        XCTAssertNil(flows[2].appliedRule)
    }

    /// Verifies a mapped error response still returns its body and marks the flow as failed.
    func testMappedErrorFlagsFlow() async throws {
        let server = try await TestHTTPServer { _ in
            TestResponse(status: .ok, body: Data("real".utf8))
        }
        addTeardownBlock { await server.shutdown() }

        let provider = MockMapLocalProvider()
        provider.overrideValue = mappedOverride(
            status: 502,
            body: "Map Local could not find the file.",
            errorMessage: "Map Local could not find the file."
        )
        let store = FlowStore()
        let proxy = try await startProxy(store: store, mapLocal: provider)
        let proxyPort = try XCTUnwrap(proxy.port)

        let response = try await TestProxyClient.send(
            proxyPort: proxyPort,
            url: "http://127.0.0.1:\(server.port)/missing"
        )
        XCTAssertEqual(response.status, 502)
        XCTAssertEqual(response.body, Data("Map Local could not find the file.".utf8))

        let flow = try await waitForCompletedFlow(store: store)
        XCTAssertEqual(flow.state, .failed)
        XCTAssertEqual(flow.error, "Map Local could not find the file.")
        XCTAssertEqual(flow.appliedRule, "Test Rule")
        XCTAssertEqual(flow.response?.status, 502)
    }

    /// Verifies a mapped POST records the request body and size on the flow.
    func testMappedPostRecordsRequestBody() async throws {
        let hits = OSAllocatedUnfairLock(initialState: 0)
        let server = try await TestHTTPServer { _ in
            hits.withLock { $0 += 1 }
            return TestResponse(status: .ok, body: Data("real".utf8))
        }
        addTeardownBlock { await server.shutdown() }

        let provider = MockMapLocalProvider()
        provider.overrideValue = mappedOverride(status: 201, body: "{\"created\":true}")
        let store = FlowStore()
        let proxy = try await startProxy(store: store, mapLocal: provider)
        let proxyPort = try XCTUnwrap(proxy.port)
        let payload = Data("{\"name\":\"Ada\"}".utf8)

        let response = try await TestProxyClient.send(
            proxyPort: proxyPort,
            method: "POST",
            url: "http://127.0.0.1:\(server.port)/users",
            headers: [("Content-Type", "application/json")],
            body: payload
        )
        XCTAssertEqual(response.status, 201)
        XCTAssertEqual(response.body, Data("{\"created\":true}".utf8))
        XCTAssertEqual(hits.withLock { $0 }, 0)

        let flow = try await waitForCompletedFlow(store: store)
        XCTAssertEqual(flow.request.method, "POST")
        XCTAssertEqual(flow.request.body?.data(), payload)
        XCTAssertEqual(flow.request.bodySize, payload.count)
        XCTAssertEqual(flow.appliedRule, "Test Rule")
    }

    /// Verifies a mapped HEAD response keeps the Content-Length header but sends no body.
    func testMappedHeadRequestSendsNoBody() async throws {
        let server = try await TestHTTPServer { _ in
            TestResponse(status: .ok, body: Data("real".utf8))
        }
        addTeardownBlock { await server.shutdown() }

        let provider = MockMapLocalProvider()
        provider.overrideValue = mappedOverride(status: 200, body: "mapped body")
        let store = FlowStore()
        let proxy = try await startProxy(store: store, mapLocal: provider)
        let proxyPort = try XCTUnwrap(proxy.port)

        let response = try await TestProxyClient.send(
            proxyPort: proxyPort,
            method: "HEAD",
            url: "http://127.0.0.1:\(server.port)/head"
        )
        XCTAssertEqual(response.status, 200)
        XCTAssertEqual(response.body, Data())
        XCTAssertEqual(response.header("Content-Length"), "11")

        let flow = try await waitForCompletedFlow(store: store)
        XCTAssertEqual(flow.response?.body?.text(), "mapped body")
    }

    /// Verifies the configured Map Local delay is applied before the response is sent.
    func testMappedDelayIsApplied() async throws {
        let server = try await TestHTTPServer { _ in
            TestResponse(status: .ok, body: Data("real".utf8))
        }
        addTeardownBlock { await server.shutdown() }

        let provider = MockMapLocalProvider()
        provider.overrideValue = mappedOverride(status: 200, body: "slow", delay: 150)
        let store = FlowStore()
        let proxy = try await startProxy(store: store, mapLocal: provider)
        let proxyPort = try XCTUnwrap(proxy.port)

        let start = Date()
        let response = try await TestProxyClient.send(
            proxyPort: proxyPort,
            url: "http://127.0.0.1:\(server.port)/slow"
        )
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertEqual(response.status, 200)
        XCTAssertEqual(response.body, Data("slow".utf8))
        XCTAssertGreaterThanOrEqual(elapsed, 0.12)
    }
}
