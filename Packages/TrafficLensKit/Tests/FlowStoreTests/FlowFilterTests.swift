//
//  FlowFilterTests.swift
//  FlowStoreTests
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import Testing
import FlowStore

/// Builds a flow for filter tests.
/// - Parameters:
///   - id: Flow identifier.
///   - clientApp: Name of the sending app.
///   - state: Lifecycle state.
///   - transport: How the connection reached the proxy.
///   - url: Request URL.
///   - method: HTTP method.
///   - requestHeaders: Request headers.
///   - requestBody: Captured request body.
///   - response: Captured response.
///   - connection: Connection details.
/// - Returns: A flow with the supplied values.
private func makeFilterFlow(
    id: Int = 1,
    clientApp: String = "Safari",
    state: FlowState = .completed,
    transport: FlowTransport = .http,
    url: String = "http://example.com/path",
    method: String = "GET",
    requestHeaders: [HeaderField] = [],
    requestBody: BodyStorage? = nil,
    response: RecordedResponse? = nil,
    connection: ConnectionInfo = ConnectionInfo()
) -> Flow {
    Flow(
        id: id,
        clientApp: clientApp,
        state: state,
        transport: transport,
        request: RecordedRequest(
            method: method,
            url: url,
            protocolVersion: "HTTP/1.1",
            headers: requestHeaders,
            body: requestBody,
            bodySize: requestBody?.size ?? 0
        ),
        response: response,
        timing: FlowTiming(),
        connection: connection
    )
}

/// Builds a response with the given status, headers, and body.
/// - Parameters:
///   - status: HTTP status code.
///   - headers: Response headers.
///   - body: Captured response body.
/// - Returns: A recorded response.
private func makeFilterResponse(
    status: Int = 200,
    headers: [HeaderField] = [],
    body: BodyStorage? = nil
) -> RecordedResponse {
    RecordedResponse(
        status: status,
        reason: "OK",
        protocolVersion: "HTTP/1.1",
        headers: headers,
        body: body,
        bodySize: body?.size ?? 0
    )
}

// MARK: - Field

@Test(arguments: FlowFilter.Field.allCases)
func fieldIdentifierMatchesRawValue(_ field: FlowFilter.Field) {
    #expect(field.id == field.rawValue, "Field id should equal its raw value")
}

@Test(arguments: [
    (FlowFilter.Field.url, "URL"),
    (FlowFilter.Field.method, "Method"),
    (FlowFilter.Field.status, "Status"),
    (FlowFilter.Field.requestHeader, "Request Header"),
    (FlowFilter.Field.responseHeader, "Response Header"),
    (FlowFilter.Field.body, "Body")
])
func fieldTitleMatchesDisplayName(_ pair: (FlowFilter.Field, String)) {
    #expect(pair.0.title == pair.1, "Unexpected title for \(pair.0)")
}

// MARK: - ContentKind

@Test(arguments: FlowFilter.ContentKind.allCases)
func contentKindIdentifierMatchesRawValue(_ kind: FlowFilter.ContentKind) {
    #expect(kind.id == kind.rawValue, "ContentKind id should equal its raw value")
}

@Test(arguments: [
    (FlowFilter.ContentKind.all, "All"),
    (FlowFilter.ContentKind.http, "HTTP"),
    (FlowFilter.ContentKind.https, "HTTPS"),
    (FlowFilter.ContentKind.json, "JSON"),
    (FlowFilter.ContentKind.image, "Image"),
    (FlowFilter.ContentKind.other, "Other")
])
func contentKindTitleMatchesDisplayName(_ pair: (FlowFilter.ContentKind, String)) {
    #expect(pair.0.title == pair.1, "Unexpected title for \(pair.0)")
}

// MARK: - isEmpty

@Test(arguments: [
    (FlowFilter(), true),
    (FlowFilter(text: "   \n\t "), true),
    (FlowFilter(field: .body), true),
    (FlowFilter(text: "users"), false),
    (FlowFilter(contentKind: .json), false),
    (FlowFilter(source: .app("Safari")), false),
    (FlowFilter(source: .savedAll), false),
    (FlowFilter(text: "users", contentKind: .json, source: .all), false)
])
func isEmptyReflectsActiveRestrictions(_ pair: (FlowFilter, Bool)) {
    #expect(pair.0.isEmpty == pair.1, "Unexpected isEmpty for \(pair.0)")
}

// MARK: - Source matching

@Test func sourceAllMatchesEveryFlow() {
    let flow = makeFilterFlow(clientApp: "Safari", url: "http://example.com/path")
    #expect(FlowFilter(source: .all).matches(flow))
}

@Test func sourceSavedAllNeverMatchesLiveFlows() {
    let flow = makeFilterFlow(clientApp: "Safari", url: "http://example.com/path")
    #expect(FlowFilter(source: .savedAll).matches(flow) == false, "Saved calls are shown separately from live flows")
}

@Test func sourceAppMatchesClientAppName() {
    let safari = makeFilterFlow(clientApp: "Safari")
    let curl = makeFilterFlow(clientApp: "curl")
    let filter = FlowFilter(source: .app("Safari"))
    #expect(filter.matches(safari))
    #expect(filter.matches(curl) == false)
}

@Test func sourceDomainMatchesRequestHost() {
    let example = makeFilterFlow(url: "http://example.com/path")
    let other = makeFilterFlow(url: "http://other.test/path")
    let filter = FlowFilter(source: .domain("example.com"))
    #expect(filter.matches(example))
    #expect(filter.matches(other) == false)
}

@Test func sourceDomainFallsBackToConnectionHost() {
    let flow = makeFilterFlow(
        url: "/relative/path",
        connection: ConnectionInfo(remoteHost: "fallback.example.com")
    )
    #expect(FlowFilter(source: .domain("fallback.example.com")).matches(flow))
}

// MARK: - Content kind matching

@Test func contentKindAllMatchesEveryFlow() {
    let flow = makeFilterFlow()
    #expect(FlowFilter(contentKind: .all).matches(flow))
}

@Test func contentKindHTTPMatchesPlainHTTPTransport() {
    let plain = makeFilterFlow(transport: .http)
    let secure = makeFilterFlow(transport: .httpsDecrypted)
    let filter = FlowFilter(contentKind: .http)
    #expect(filter.matches(plain))
    #expect(filter.matches(secure) == false)
}

@Test func contentKindHTTPSMatchesEveryEncryptedTransport() {
    let plain = makeFilterFlow(transport: .http)
    let filter = FlowFilter(contentKind: .https)
    #expect(filter.matches(plain) == false)
    #expect(filter.matches(makeFilterFlow(transport: .httpsDecrypted)))
    #expect(filter.matches(makeFilterFlow(transport: .httpsTunnelled)))
    #expect(filter.matches(makeFilterFlow(transport: .httpsDirect)))
}

@Test func contentKindJSONMatchesJSONContentType() {
    let json = makeFilterFlow(response: makeFilterResponse(headers: [HeaderField(name: "Content-Type", value: "application/json")]))
    let text = makeFilterFlow(response: makeFilterResponse(headers: [HeaderField(name: "Content-Type", value: "text/plain")]))
    let filter = FlowFilter(contentKind: .json)
    #expect(filter.matches(json))
    #expect(filter.matches(text) == false)
}

@Test func contentKindImageMatchesImageContentType() {
    let image = makeFilterFlow(response: makeFilterResponse(headers: [HeaderField(name: "Content-Type", value: "image/png")]))
    let json = makeFilterFlow(response: makeFilterResponse(headers: [HeaderField(name: "Content-Type", value: "application/json")]))
    let filter = FlowFilter(contentKind: .image)
    #expect(filter.matches(image))
    #expect(filter.matches(json) == false)
}

@Test func contentKindOtherMatchesNeitherJSONNorImage() {
    let text = makeFilterFlow(response: makeFilterResponse(headers: [HeaderField(name: "Content-Type", value: "text/plain")]))
    let noType = makeFilterFlow()
    let json = makeFilterFlow(response: makeFilterResponse(headers: [HeaderField(name: "Content-Type", value: "application/json")]))
    let image = makeFilterFlow(response: makeFilterResponse(headers: [HeaderField(name: "Content-Type", value: "image/png")]))
    let filter = FlowFilter(contentKind: .other)
    #expect(filter.matches(text))
    #expect(filter.matches(noType))
    #expect(filter.matches(json) == false)
    #expect(filter.matches(image) == false)
}

// MARK: - Text matching

@Test func emptySearchTextMatchesEveryField() {
    let flow = makeFilterFlow()
    for field in FlowFilter.Field.allCases {
        #expect(FlowFilter(text: "   ", field: field).matches(flow), "Blank text should match \(field)")
    }
}

@Test func urlFieldMatchesRequestURL() {
    let flow = makeFilterFlow(url: "http://api.example.com/users?id=7")
    #expect(FlowFilter(text: "users", field: .url).matches(flow))
    #expect(FlowFilter(text: "USERS", field: .url).matches(flow))
    #expect(FlowFilter(text: "orders", field: .url).matches(flow) == false)
}

@Test func methodFieldMatchesRequestMethod() {
    let flow = makeFilterFlow(method: "POST")
    #expect(FlowFilter(text: "post", field: .method).matches(flow))
    #expect(FlowFilter(text: "GET", field: .method).matches(flow) == false)
}

@Test func statusFieldMatchesResponseStatus() {
    let flow = makeFilterFlow(response: makeFilterResponse(status: 201))
    #expect(FlowFilter(text: "201", field: .status).matches(flow))
    #expect(FlowFilter(text: "404", field: .status).matches(flow) == false)
}

@Test(arguments: [
    (FlowState.pending, "pend"),
    (FlowState.completed, "COMPLETED"),
    (FlowState.failed, "fail")
])
func statusFieldFallsBackToFlowStateWithoutResponse(_ pair: (FlowState, String)) {
    let flow = makeFilterFlow(state: pair.0, response: nil)
    #expect(
        FlowFilter(text: pair.1, field: .status).matches(flow),
        "Status search should fall back to the flow state raw value"
    )
}

@Test func requestHeaderFieldMatchesHeaderLines() {
    let flow = makeFilterFlow(requestHeaders: [HeaderField(name: "X-Token", value: "secret")])
    #expect(FlowFilter(text: "x-token", field: .requestHeader).matches(flow))
    #expect(FlowFilter(text: "secret", field: .requestHeader).matches(flow))
    #expect(FlowFilter(text: "missing", field: .requestHeader).matches(flow) == false)
}

@Test func responseHeaderFieldMatchesHeaderLines() {
    let flow = makeFilterFlow(response: makeFilterResponse(headers: [HeaderField(name: "X-Trace", value: "abc123")]))
    #expect(FlowFilter(text: "x-trace", field: .responseHeader).matches(flow))
    #expect(FlowFilter(text: "abc123", field: .responseHeader).matches(flow))
    #expect(FlowFilter(text: "missing", field: .responseHeader).matches(flow) == false)
}

@Test func responseHeaderFieldDoesNotMatchWhenResponseIsMissing() {
    let flow = makeFilterFlow(response: nil)
    #expect(FlowFilter(text: "anything", field: .responseHeader).matches(flow) == false)
}

@Test func bodyFieldMatchesRequestBodyText() {
    let flow = makeFilterFlow(requestBody: .inline(Data("{\"name\":\"Ada\"}".utf8)))
    #expect(FlowFilter(text: "ada", field: .body).matches(flow))
    #expect(FlowFilter(text: "grace", field: .body).matches(flow) == false)
}

@Test func bodyFieldMatchesResponseBodyText() {
    let flow = makeFilterFlow(response: makeFilterResponse(body: .inline(Data("{\"id\":42}".utf8))))
    #expect(FlowFilter(text: "42", field: .body).matches(flow))
    #expect(FlowFilter(text: "99", field: .body).matches(flow) == false)
}

@Test func bodyFieldMatchesWhenOnlyResponseBodyMatches() {
    let flow = makeFilterFlow(
        requestBody: .inline(Data("request payload".utf8)),
        response: makeFilterResponse(body: .inline(Data("response payload".utf8)))
    )
    #expect(FlowFilter(text: "response", field: .body).matches(flow))
    #expect(FlowFilter(text: "request", field: .body).matches(flow))
    #expect(FlowFilter(text: "absent", field: .body).matches(flow) == false)
}

@Test func bodyFieldDoesNotMatchWhenNoBodiesExist() {
    let flow = makeFilterFlow(requestBody: nil, response: makeFilterResponse(body: nil))
    #expect(FlowFilter(text: "anything", field: .body).matches(flow) == false)
}

@Test func bodyFieldMatchesFileBackedBodies() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("FlowFilterTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let file = directory.appendingPathComponent("body.json")
    try Data("{\"spilled\":true}".utf8).write(to: file)
    let flow = makeFilterFlow(requestBody: .file(file, size: 16))
    #expect(FlowFilter(text: "spilled", field: .body).matches(flow))
}

// MARK: - Combined criteria

@Test func matchesRequiresEveryCriterionToPass() {
    let flow = makeFilterFlow(
        clientApp: "Safari",
        transport: .http,
        url: "http://api.example.com/users",
        response: makeFilterResponse(
            status: 200,
            headers: [HeaderField(name: "Content-Type", value: "application/json")],
            body: .inline(Data("{\"ok\":true}".utf8))
        )
    )
    #expect(FlowFilter(text: "users", field: .url, contentKind: .json, source: .app("Safari")).matches(flow))
    #expect(FlowFilter(text: "users", field: .url, contentKind: .image, source: .app("Safari")).matches(flow) == false)
    #expect(FlowFilter(text: "users", field: .url, contentKind: .json, source: .app("curl")).matches(flow) == false)
    #expect(FlowFilter(text: "orders", field: .url, contentKind: .json, source: .app("Safari")).matches(flow) == false)
}
