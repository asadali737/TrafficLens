//
//  MapLocalProviding.swift
//  FlowStore
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation

/// A response produced by Map Local instead of contacting the server.
public struct MapLocalOverride: Sendable {
    public var ruleName: String
    public var status: Int
    public var reason: String
    public var headers: [HeaderField]
    public var body: Data
    public var delayMilliseconds: Int
    /// Set when the rule could not produce a response (missing file, blocked
    /// path). The proxy still sends the response but flags the flow as failed.
    public var errorMessage: String?

    public init(
        ruleName: String,
        status: Int,
        reason: String,
        headers: [HeaderField],
        body: Data,
        delayMilliseconds: Int,
        errorMessage: String? = nil
    ) {
        self.ruleName = ruleName
        self.status = status
        self.reason = reason
        self.headers = headers
        self.body = body
        self.delayMilliseconds = delayMilliseconds
        self.errorMessage = errorMessage
    }
}

public protocol MapLocalProviding: Sendable {
    func override(for request: RecordedRequest) -> MapLocalOverride?
}
