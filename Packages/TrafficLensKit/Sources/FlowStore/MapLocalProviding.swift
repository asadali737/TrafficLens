//
//  MapLocalProviding.swift
//  FlowStore
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation

/// A response produced by Map Local instead of contacting the server.
public struct MapLocalOverride: Sendable {
    /// Name of the Map Local rule that produced the response.
    public var ruleName: String
    /// HTTP status code to send.
    public var status: Int
    /// Reason phrase to send.
    public var reason: String
    /// Response headers to send.
    public var headers: [HeaderField]
    /// Response body to send.
    public var body: Data
    /// Artificial delay before responding, in milliseconds.
    public var delayMilliseconds: Int
    /// Set when the rule could not produce a response (missing file, blocked
    /// path). The proxy still sends the response but flags the flow as failed.
    public var errorMessage: String?

    /// Creates an override response.
    /// - Parameters:
    ///   - ruleName: Name of the producing rule.
    ///   - status: HTTP status code.
    ///   - reason: Reason phrase.
    ///   - headers: Response headers.
    ///   - body: Response body.
    ///   - delayMilliseconds: Artificial delay in milliseconds.
    ///   - errorMessage: Error description when the rule could not produce a valid response.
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

/// Supplies locally generated responses for requests matched by Map Local rules.
public protocol MapLocalProviding: Sendable {
    /// Answers a request with a locally generated response when a Map Local rule matches.
    /// - Parameter request: The captured request to match.
    /// - Returns: The override response, or `nil` to let the request reach the server.
    func override(for request: RecordedRequest) -> MapLocalOverride?
}
