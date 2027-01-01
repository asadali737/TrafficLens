//
//  RequestDraftTests.swift
//  RequestSenderTests
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import FlowStore
import Testing
@testable import RequestSender

struct RequestDraftTests {
    // MARK: - RequestBodyMode

    @Test(arguments: [
        (RequestBodyMode.none, "none", "None"),
        (.json, "json", "JSON"),
        (.form, "form", "Form"),
        (.multipart, "multipart", "Multipart"),
        (.raw, "raw", "Raw"),
        (.binary, "binary", "Binary File"),
    ] as [(RequestBodyMode, String, String)])
    func bodyModeHasCorrectIdAndTitle(_ testCase: (mode: RequestBodyMode, id: String, title: String)) {
        #expect(testCase.mode.id == testCase.id)
        #expect(testCase.mode.title == testCase.title)
    }

    // MARK: - RequestDraft.from(flow:)

    @Test func fromFlowWithNoBody() {
        let flow = makeFlow(body: nil, contentType: nil)
        let draft = RequestDraft.from(flow: flow)
        #expect(draft.bodyMode == .none)
        #expect(draft.originalFlowID == flow.id)
    }

    @Test func fromFlowWithEmptyBody() {
        let flow = makeFlow(body: Data(), contentType: nil)
        let draft = RequestDraft.from(flow: flow)
        #expect(draft.bodyMode == .none)
    }

    @Test func fromFlowWithJSONContentType() {
        let flow = makeFlow(body: Data("{}".utf8), contentType: "application/json")
        let draft = RequestDraft.from(flow: flow)
        #expect(draft.bodyMode == .json)
    }

    @Test func fromFlowWithFormContentType() {
        let flow = makeFlow(body: Data("a=1".utf8), contentType: "application/x-www-form-urlencoded")
        let draft = RequestDraft.from(flow: flow)
        #expect(draft.bodyMode == .form)
    }

    @Test func fromFlowWithMultipartContentType() {
        let flow = makeFlow(body: Data("--boundary--".utf8), contentType: "multipart/form-data; boundary=boundary")
        let draft = RequestDraft.from(flow: flow)
        #expect(draft.bodyMode == .multipart)
    }

    @Test func fromFlowWithPlainTextBody() {
        let flow = makeFlow(body: Data("hello".utf8), contentType: "text/plain")
        let draft = RequestDraft.from(flow: flow)
        #expect(draft.bodyMode == .raw)
    }

    @Test func fromFlowWithBinaryBody() {
        let binary = Data([0x00, 0xFF, 0xFE, 0xFD])
        let flow = makeFlow(body: binary, contentType: "application/octet-stream")
        let draft = RequestDraft.from(flow: flow)
        #expect(draft.bodyMode == .binary)
    }

    @Test func fromFlowPreservesMethodAndURL() {
        let flow = makeFlow(body: nil, contentType: nil, method: "POST", url: "https://api.example.com/v1/data")
        let draft = RequestDraft.from(flow: flow)
        #expect(draft.method == "POST")
        #expect(draft.url == "https://api.example.com/v1/data")
    }

    // MARK: - Helpers

    private func makeFlow(body: Data?, contentType: String?, method: String = "GET", url: String = "http://example.com") -> Flow {
        var headers: [HeaderField] = []
        if let contentType {
            headers.append(HeaderField(name: "Content-Type", value: contentType))
        }
        let request = RecordedRequest(
            method: method,
            url: url,
            protocolVersion: "HTTP/1.1",
            headers: headers,
            queryItems: [],
            cookies: [],
            body: body.map { .inline($0) },
            bodySize: body?.count ?? 0
        )
        let store = FlowStore()
        let id = store.beginFlow(
            request: request,
            clientApp: "TestApp",
            transport: .http,
            timing: FlowTiming(start: Date()),
            connection: ConnectionInfo(remoteHost: "example.com", remotePort: 80)
        )
        return store.flow(id: id)!
    }
}
