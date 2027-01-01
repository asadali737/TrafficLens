//
//  FlowModelTests.swift
//  FlowStoreTests
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import Testing
import FlowStore

/// Builds a flow for model tests.
/// - Parameters:
///   - url: Request URL.
///   - transport: How the connection reached the proxy.
///   - requestHeaders: Request headers.
///   - response: Captured response.
///   - connection: Connection details.
/// - Returns: A flow with the supplied values.
private func makeModelFlow(
    url: String = "https://api.example.com/v1/users",
    transport: FlowTransport = .httpsDecrypted,
    requestHeaders: [HeaderField] = [],
    response: RecordedResponse? = nil,
    connection: ConnectionInfo = ConnectionInfo()
) -> Flow {
    Flow(
        id: 1,
        clientApp: "Safari",
        state: .completed,
        transport: transport,
        request: RecordedRequest(
            method: "GET",
            url: url,
            protocolVersion: "HTTP/1.1",
            headers: requestHeaders
        ),
        response: response,
        timing: FlowTiming(),
        connection: connection
    )
}

// MARK: - host

@Test func hostComesFromRequestURL() {
    let flow = makeModelFlow(url: "https://api.example.com/v1/users")
    #expect(flow.host == "api.example.com")
}

@Test func hostFallsBackToConnectionRemoteHost() {
    let flow = makeModelFlow(
        url: "/relative/path",
        connection: ConnectionInfo(remoteHost: "fallback.example.com")
    )
    #expect(flow.host == "fallback.example.com", "Host should fall back to the connection remote host")
}

@Test func hostIsEmptyWhenNeitherURLNorConnectionHasHost() {
    let flow = makeModelFlow(url: "/relative/path", connection: ConnectionInfo())
    #expect(flow.host == "")
}

// MARK: - scheme

@Test func schemeComesFromRequestURL() {
    let flow = makeModelFlow(url: "https://api.example.com/v1/users")
    #expect(flow.scheme == "https")
}

@Test func schemeIsLowercased() {
    let flow = makeModelFlow(url: "HTTPS://API.EXAMPLE.COM/v1/users")
    #expect(flow.scheme == "https")
}

@Test func schemeFallsBackToHTTPForPlainTransport() {
    let flow = makeModelFlow(url: "api.example.com/v1/users", transport: .http)
    #expect(flow.scheme == "http", "A URL without a scheme should default from the transport")
}

@Test(arguments: [FlowTransport.httpsDecrypted, .httpsTunnelled, .httpsDirect])
func schemeFallsBackToHTTPSForEncryptedTransports(_ transport: FlowTransport) {
    let flow = makeModelFlow(url: "api.example.com/v1/users", transport: transport)
    #expect(flow.scheme == "https")
}

// MARK: - path

@Test func pathIsSlashWhenURLHasNoPath() {
    let flow = makeModelFlow(url: "https://api.example.com")
    #expect(flow.path == "/")
}

@Test func pathIsEmptyWhenURLCannotBeParsed() {
    let flow = makeModelFlow(url: "https://exa mple.com/v1/users")
    #expect(flow.path == "")
}

// MARK: - statusCode

@Test func statusCodeIsNilWithoutResponse() {
    let flow = makeModelFlow(response: nil)
    #expect(flow.statusCode == nil)
}

@Test func statusCodeComesFromResponse() {
    let flow = makeModelFlow(
        response: RecordedResponse(status: 404, reason: "Not Found", protocolVersion: "HTTP/1.1", headers: [])
    )
    #expect(flow.statusCode == 404)
}

// MARK: - contentType

@Test func contentTypePrefersResponseHeader() {
    let flow = makeModelFlow(
        requestHeaders: [HeaderField(name: "Content-Type", value: "text/plain")],
        response: RecordedResponse(
            status: 200,
            reason: "OK",
            protocolVersion: "HTTP/1.1",
            headers: [HeaderField(name: "Content-Type", value: "application/json")]
        )
    )
    #expect(flow.contentType == "application/json")
}

@Test func contentTypeFallsBackToRequestHeader() {
    let flow = makeModelFlow(
        requestHeaders: [HeaderField(name: "Content-Type", value: "application/json")],
        response: RecordedResponse(status: 200, reason: "OK", protocolVersion: "HTTP/1.1", headers: [])
    )
    #expect(flow.contentType == "application/json", "Content type should fall back to the request header")
}

@Test func contentTypeIsNilWhenNeitherSideSetsIt() {
    let flow = makeModelFlow(response: RecordedResponse(status: 200, reason: "OK", protocolVersion: "HTTP/1.1", headers: []))
    #expect(flow.contentType == nil)
}

@Test func contentTypeLookupIgnoresHeaderCase() {
    let flow = makeModelFlow(
        response: RecordedResponse(
            status: 200,
            reason: "OK",
            protocolVersion: "HTTP/1.1",
            headers: [HeaderField(name: "content-type", value: "image/png")]
        )
    )
    #expect(flow.contentType == "image/png")
}

// MARK: - displayURL

@Test func displayURLIsTheRequestURL() {
    let url = "https://api.example.com/v1/users?page=2"
    let flow = makeModelFlow(url: url)
    #expect(flow.displayURL == url)
}

// MARK: - Cookie parsing branches

@Test func requestCookiesAcceptPairsWithoutValue() {
    let cookies = Cookie.requestCookies(from: [HeaderField(name: "Cookie", value: "session=abc; flag; theme=dark")])
    #expect(cookies.map(\.name) == ["session", "flag", "theme"])
    #expect(cookies.map(\.value) == ["abc", "", "dark"])
    #expect(cookies[1].raw == "flag")
}

@Test func requestCookiesIgnoreEmptySegments() {
    let cookies = Cookie.requestCookies(from: [HeaderField(name: "Cookie", value: "a=1;;  ;b=2")])
    #expect(cookies.map(\.name) == ["a", "b"])
}

@Test func requestCookiesIgnoreOtherHeaders() {
    let cookies = Cookie.requestCookies(from: [HeaderField(name: "X-Other", value: "a=1")])
    #expect(cookies.isEmpty)
}

@Test func setCookiesSkipEmptyHeaders() {
    let cookies = Cookie.setCookies(from: [HeaderField(name: "Set-Cookie", value: "   ")])
    #expect(cookies.isEmpty)
}

@Test func setCookiesAcceptBareName() {
    let cookies = Cookie.setCookies(from: [HeaderField(name: "Set-Cookie", value: "flag; Path=/")])
    #expect(cookies.count == 1)
    #expect(cookies[0].name == "flag")
    #expect(cookies[0].value == "")
    #expect(cookies[0].attributes["Path"] == "/")
}

// MARK: - Timing and duration

@Test func durationIsNilWhileInFlight() {
    let flow = makeModelFlow()
    #expect(flow.duration == nil)
}

@Test func durationIsElapsedTimeWhenEnded() throws {
    let start = Date(timeIntervalSince1970: 1_000)
    let flow = Flow(
        id: 1,
        clientApp: "Safari",
        state: .completed,
        transport: .http,
        request: RecordedRequest(method: "GET", url: "http://example.com/", protocolVersion: "HTTP/1.1", headers: []),
        timing: FlowTiming(start: start, end: start.addingTimeInterval(0.5)),
        connection: ConnectionInfo()
    )
    let duration = try #require(flow.duration)
    #expect(abs(duration - 0.5) < 0.0001)
}
