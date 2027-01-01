//
//  HTTPUtilitiesTests.swift
//  ProxyCoreTests
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import NIOCore
import NIOHTTP1
import Testing
@testable import ProxyCore

struct HTTPUtilitiesTests {
    // MARK: - parseAuthority

    @Test func parseAuthorityReturnsNilForEmptyString() {
        #expect(HTTPUtilities.parseAuthority("", defaultPort: 80) == nil)
    }

    @Test func parseAuthorityReturnsHostAndPort() {
        let result = HTTPUtilities.parseAuthority("example.com:443", defaultPort: 80)
        #expect(result?.host == "example.com")
        #expect(result?.port == 443)
    }

    @Test func parseAuthorityUsesDefaultPortWhenMissing() {
        let result = HTTPUtilities.parseAuthority("example.com", defaultPort: 80)
        #expect(result?.host == "example.com")
        #expect(result?.port == 80)
    }

    @Test func parseAuthorityHandlesBracketedIPv6() {
        let result = HTTPUtilities.parseAuthority("[::1]:8080", defaultPort: 80)
        #expect(result?.host == "::1")
        #expect(result?.port == 8080)
    }

    // MARK: - parseTarget

    @Test func parseTargetThrowsForMissingHostHeader() {
        let head = HTTPRequestHead(version: .http1_1, method: .GET, uri: "/path", headers: HTTPHeaders())
        #expect(throws: ProxyError.self) {
            try HTTPUtilities.parseTarget(head: head)
        }
    }

    @Test func parseTargetThrowsForEmptyHostHeader() {
        let head = HTTPRequestHead(version: .http1_1, method: .GET, uri: "/path", headers: HTTPHeaders([("Host", "")]))
        #expect(throws: ProxyError.self) {
            try HTTPUtilities.parseTarget(head: head)
        }
    }

    @Test func parseTargetParsesAbsoluteURI() throws {
        let head = HTTPRequestHead(
            version: .http1_1,
            method: .GET,
            uri: "http://example.com:8080/path",
            headers: HTTPHeaders([("Host", "other.com")])
        )
        let result = try HTTPUtilities.parseTarget(head: head)
        #expect(result.host == "example.com")
        #expect(result.port == 8080)
    }

    @Test func parseTargetFallsBackToHostHeader() throws {
        let head = HTTPRequestHead(
            version: .http1_1,
            method: .GET,
            uri: "/path",
            headers: HTTPHeaders([("Host", "example.com:443")])
        )
        let result = try HTTPUtilities.parseTarget(head: head)
        #expect(result.host == "example.com")
        #expect(result.port == 443)
    }

    // MARK: - isChunked

    @Test func isChunkedDetectsTransferEncoding() {
        let headers = HTTPHeaders([("Transfer-Encoding", "chunked")])
        #expect(HTTPUtilities.isChunked(headers) == true)
    }

    @Test func isChunkedReturnsFalseWithoutTransferEncoding() {
        let headers = HTTPHeaders([("Content-Length", "100")])
        #expect(HTTPUtilities.isChunked(headers) == false)
    }

    @Test func isChunkedReturnsFalseForIdentityEncoding() {
        let headers = HTTPHeaders([("Transfer-Encoding", "identity")])
        #expect(HTTPUtilities.isChunked(headers) == false)
    }
}
