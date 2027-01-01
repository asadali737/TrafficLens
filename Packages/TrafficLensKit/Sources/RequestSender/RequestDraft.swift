//
//  RequestDraft.swift
//  RequestSender
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import FlowStore

/// How the body of a request draft is edited in the composer.
public enum RequestBodyMode: String, CaseIterable, Sendable, Identifiable {
    /// No body.
    case none
    /// JSON body.
    case json
    /// URL-encoded form body.
    case form
    /// Multipart form body.
    case multipart
    /// Plain text body.
    case raw
    /// Body loaded from a binary file.
    case binary

    /// The raw value, used as the identifier.
    public var id: String { rawValue }

    /// Display name shown in the body mode picker.
    public var title: String {
        switch self {
        case .none: return "None"
        case .json: return "JSON"
        case .form: return "Form"
        case .multipart: return "Multipart"
        case .raw: return "Raw"
        case .binary: return "Binary File"
        }
    }
}

/// An editable request built in the composer before it is sent.
public struct RequestDraft: Sendable, Equatable {
    /// HTTP method, as typed by the user.
    public var method: String
    /// Absolute request URL.
    public var url: String
    /// Headers to send.
    public var headers: [HeaderField]
    /// Body bytes, if any.
    public var body: Data?
    /// How the body is edited in the composer.
    public var bodyMode: RequestBodyMode
    /// Identifier of the flow this draft was created from, if any.
    public var originalFlowID: Int?

    /// Creates a draft.
    /// - Parameters:
    ///   - method: HTTP method, as typed by the user.
    ///   - url: Absolute request URL.
    ///   - headers: Headers to send.
    ///   - body: Body bytes, if any.
    ///   - bodyMode: How the body is edited in the composer.
    ///   - originalFlowID: Identifier of the flow this draft was created from, if any.
    public init(
        method: String,
        url: String,
        headers: [HeaderField],
        body: Data?,
        bodyMode: RequestBodyMode,
        originalFlowID: Int?
    ) {
        self.method = method
        self.url = url
        self.headers = headers
        self.body = body
        self.bodyMode = bodyMode
        self.originalFlowID = originalFlowID
    }

    /// Builds a draft from a captured flow. The original flow is never changed.
    /// - Parameter flow: The captured flow to copy.
    /// - Returns: A draft with the flow's request and a body mode inferred from
    ///   its `Content-Type` and body bytes.
    public static func from(flow: Flow) -> RequestDraft {
        let contentType = flow.request.header("Content-Type")?.lowercased() ?? ""
        let body = flow.request.body?.data()
        let mode: RequestBodyMode
        if body == nil || (body?.isEmpty ?? true) {
            mode = .none
        } else if contentType.contains("json") {
            mode = .json
        } else if contentType.contains("x-www-form-urlencoded") {
            mode = .form
        } else if contentType.contains("multipart/form-data") {
            mode = .multipart
        } else if let body, String(data: body, encoding: .utf8) != nil {
            mode = .raw
        } else {
            mode = .binary
        }
        return RequestDraft(
            method: flow.request.method,
            url: flow.request.url,
            headers: flow.request.headers,
            body: body,
            bodyMode: mode,
            originalFlowID: flow.id
        )
    }
}
