//
//  RequestDraft.swift
//  RequestSender
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import FlowStore

public enum RequestBodyMode: String, CaseIterable, Sendable, Identifiable {
    case none
    case json
    case form
    case multipart
    case raw
    case binary

    public var id: String { rawValue }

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

public struct RequestDraft: Sendable, Equatable {
    public var method: String
    public var url: String
    public var headers: [HeaderField]
    public var body: Data?
    public var bodyMode: RequestBodyMode
    public var originalFlowID: Int?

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
