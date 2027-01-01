//
//  RequestValidatorTests.swift
//  RequestSenderTests
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import FlowStore
import Testing
@testable import RequestSender

struct RequestValidatorTests {
    // MARK: - RequestValidationError

    @Test func validationErrorDescriptionReturnsMessage() {
        let error = RequestValidationError(field: .url, message: "test message")
        #expect(error.errorDescription == "test message")
    }

    // MARK: - parseRaw

    @Test func parseRawRejectsEmptyRequest() {
        #expect(throws: RequestValidationError.self) {
            try RequestValidator.parseRaw("", originalFlowID: nil)
        }
    }

    @Test func parseRawRejectsRequestWithOnlyOneLine() {
        #expect(throws: RequestValidationError.self) {
            try RequestValidator.parseRaw("GET", originalFlowID: nil)
        }
    }

    @Test func parseRawRejectsInvalidURL() {
        #expect(throws: RequestValidationError.self) {
            try RequestValidator.parseRaw("GET ://bad HTTP/1.1\r\nHost: example.com\r\n\r\n", originalFlowID: nil)
        }
    }

    @Test func parseRawAcceptsValidGET() throws {
        let draft = try RequestValidator.parseRaw(
            "GET http://example.com HTTP/1.1\r\nHost: example.com\r\n\r\n",
            originalFlowID: nil
        )
        #expect(draft.method == "GET")
        #expect(draft.url == "http://example.com")
        #expect(draft.body == nil)
    }

    @Test func parseRawAcceptsValidPOST() throws {
        let draft = try RequestValidator.parseRaw(
            "POST http://example.com/api HTTP/1.1\r\nHost: example.com\r\nContent-Length: 5\r\n\r\nhello",
            originalFlowID: nil
        )
        #expect(draft.method == "POST")
        #expect(draft.body == Data("hello".utf8))
    }

    // MARK: - validate

    @Test func validateRejectsInvalidURL() {
        let draft = makeDraft(url: "not a url")
        #expect(throws: RequestValidationError.self) {
            try RequestValidator.validate(draft)
        }
    }

    @Test func validateRejectsInvalidHeaderName() {
        let draft = makeDraft(headers: [HeaderField(name: "Bad Header", value: "value")])
        #expect(throws: RequestValidationError.self) {
            try RequestValidator.validate(draft)
        }
    }

    @Test func validateRejectsHeaderValueWithLineBreak() {
        let draft = makeDraft(headers: [HeaderField(name: "X-Test", value: "a\r\nb")])
        #expect(throws: RequestValidationError.self) {
            try RequestValidator.validate(draft)
        }
    }

    @Test func validateAcceptsValidDraft() throws {
        let draft = makeDraft(headers: [HeaderField(name: "Host", value: "example.com")])
        try RequestValidator.validate(draft)
    }

    // MARK: - Helpers

    private func makeDraft(
        url: String = "http://example.com",
        headers: [HeaderField] = []
    ) -> RequestDraft {
        RequestDraft(
            method: "GET",
            url: url,
            headers: headers,
            body: nil,
            bodyMode: .none,
            originalFlowID: nil
        )
    }
}
