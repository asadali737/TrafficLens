//
//  ProxyErrorTests.swift
//  ProxyCoreTests
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import NIOCore
import Testing
@testable import ProxyCore

struct ProxyErrorTests {
    // MARK: - errorDescription

    @Test(arguments: [
        (ProxyError.invalidPort(0), "Port 0 is not valid. Use a port between 1 and 65535."),
        (ProxyError.invalidPort(70000), "Port 70000 is not valid. Use a port between 1 and 65535."),
        (.portInUse(8080), "Port 8080 is already in use. Choose another port."),
        (.permissionDenied(80), "Permission denied for port 80. Choose a port above 1024."),
        (.bindFailed("no route"), "Could not start the proxy: no route"),
        (.stopped, "The proxy is stopped."),
        (.invalidRequest("bad method"), "Invalid request: bad method"),
        (.loopDetected(host: "localhost", port: 8080), "Refused a request that would loop back to TrafficLens (localhost:8080)."),
        (.dnsFailure(host: "example.com", detail: "NXDOMAIN"), "DNS lookup failed for example.com: NXDOMAIN"),
        (.connectionRefused(host: "10.0.0.1", port: 443), "Connection refused by 10.0.0.1:443."),
        (.connectionTimedOut(host: "slow.com", port: 80), "Connection to slow.com:80 timed out."),
        (.connectionFailed(host: "bad.com", port: 443, detail: "reset"), "Could not connect to bad.com:443: reset"),
        (.tlsFailure("handshake"), "TLS error: handshake"),
        (.clientDisconnected, "The client closed the connection before the response finished."),
        (.upstreamClosed, "The server closed the connection before sending a response."),
    ] as [(ProxyError, String)])
    func errorDescriptionsAreUserFacing(_ testCase: (error: ProxyError, expected: String)) {
        #expect(testCase.error.errorDescription == testCase.expected)
    }

    // MARK: - mapConnectError

    @Test func mapConnectErrorPassesThroughProxyError() {
        let original = ProxyError.connectionRefused(host: "h", port: 1)
        let mapped = ProxyError.mapConnectError(original, host: "other", port: 999)
        #expect(mapped == original)
    }

    @Test func mapConnectErrorMapsIOErrorConnectionRefused() {
        let ioError = IOError(errnoCode: ECONNREFUSED, reason: "refused")
        let mapped = ProxyError.mapConnectError(ioError, host: "h", port: 80)
        #expect(mapped == .connectionRefused(host: "h", port: 80))
    }

    @Test func mapConnectErrorMapsIOErrorTimedOut() {
        let ioError = IOError(errnoCode: ETIMEDOUT, reason: "timeout")
        let mapped = ProxyError.mapConnectError(ioError, host: "h", port: 443)
        #expect(mapped == .connectionTimedOut(host: "h", port: 443))
    }

    @Test func mapConnectErrorMapsIOErrorOther() {
        let ioError = IOError(errnoCode: EHOSTUNREACH, reason: "unreachable")
        let mapped = ProxyError.mapConnectError(ioError, host: "h", port: 80)
        guard case .connectionFailed(let host, let port, _) = mapped else {
            Issue.record("Expected connectionFailed, got \(mapped)")
            return
        }
        #expect(host == "h")
        #expect(port == 80)
    }

    @Test func mapConnectErrorMapsChannelErrorConnectTimeout() {
        let mapped = ProxyError.mapConnectError(ChannelError.connectTimeout(.zero), host: "h", port: 80)
        #expect(mapped == .connectionTimedOut(host: "h", port: 80))
    }

    @Test func mapConnectErrorMapsChannelErrorOther() {
        let mapped = ProxyError.mapConnectError(ChannelError.ioOnClosedChannel, host: "h", port: 80)
        guard case .connectionFailed(let host, let port, _) = mapped else {
            Issue.record("Expected connectionFailed, got \(mapped)")
            return
        }
        #expect(host == "h")
        #expect(port == 80)
    }

    @Test func mapConnectErrorMapsGenericError() {
        struct DummyError: Error, LocalizedError {
            var errorDescription: String? { "dummy" }
        }
        let mapped = ProxyError.mapConnectError(DummyError(), host: "h", port: 80)
        guard case .connectionFailed(let host, let port, let detail) = mapped else {
            Issue.record("Expected connectionFailed, got \(mapped)")
            return
        }
        #expect(host == "h")
        #expect(port == 80)
        #expect(detail == "dummy")
    }
}
