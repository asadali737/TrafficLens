//
//  Flow.swift
//  FlowStore
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation

/// A single HTTP header name/value pair.
public struct HeaderField: Sendable, Hashable, Codable {
    /// Header name as sent on the wire.
    public var name: String
    /// Header value with surrounding whitespace trimmed.
    public var value: String

    /// Creates a header field.
    /// - Parameters:
    ///   - name: Header name.
    ///   - value: Header value.
    public init(name: String, value: String) {
        self.name = name
        self.value = value
    }

    /// The field rendered in `Name: Value` form.
    public var line: String { "\(name): \(value)" }
}

/// A parsed URL query parameter.
public struct QueryItem: Sendable, Hashable, Codable {
    /// Parameter name.
    public var name: String
    /// Parameter value.
    public var value: String

    /// Creates a query item.
    /// - Parameters:
    ///   - name: Parameter name.
    ///   - value: Parameter value.
    public init(name: String, value: String) {
        self.name = name
        self.value = value
    }
}

/// A parsed cookie from a request or response header.
public struct Cookie: Sendable, Hashable, Codable {
    /// Cookie name.
    public var name: String
    /// Cookie value.
    public var value: String
    /// Attributes for Set-Cookie (Path, Domain, Expires, HttpOnly, ...).
    public var attributes: [String: String]
    /// Original header text the cookie was parsed from.
    public var raw: String

    /// Creates a cookie.
    /// - Parameters:
    ///   - name: Cookie name.
    ///   - value: Cookie value.
    ///   - attributes: Set-Cookie attributes keyed by attribute name.
    ///   - raw: Original header text.
    public init(name: String, value: String, attributes: [String: String] = [:], raw: String = "") {
        self.name = name
        self.value = value
        self.attributes = attributes
        self.raw = raw
    }

    /// Parses `Cookie: a=b; c=d` request headers.
    /// - Parameter headers: Request headers to scan for `Cookie` fields.
    /// - Returns: One cookie per `;`-separated pair across all matching headers.
    public static func requestCookies(from headers: [HeaderField]) -> [Cookie] {
        var result: [Cookie] = []
        for header in headers where header.name.caseInsensitiveCompare("Cookie") == .orderedSame {
            for part in header.value.split(separator: ";") {
                let trimmed = part.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty else { continue }
                if let eq = trimmed.firstIndex(of: "=") {
                    let name = String(trimmed[..<eq]).trimmingCharacters(in: .whitespaces)
                    let value = String(trimmed[trimmed.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
                    result.append(Cookie(name: name, value: value, raw: trimmed))
                } else {
                    result.append(Cookie(name: trimmed, value: "", raw: trimmed))
                }
            }
        }
        return result
    }

    /// Parses `Set-Cookie` response headers, keeping attributes.
    /// - Parameter headers: Response headers to scan for `Set-Cookie` fields.
    /// - Returns: One cookie per matching header with its attributes populated.
    public static func setCookies(from headers: [HeaderField]) -> [Cookie] {
        var result: [Cookie] = []
        for header in headers where header.name.caseInsensitiveCompare("Set-Cookie") == .orderedSame {
            let parts = header.value.split(separator: ";", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard let first = parts.first, !first.isEmpty else { continue }
            var name = first
            var value = ""
            if let eq = first.firstIndex(of: "=") {
                name = String(first[..<eq]).trimmingCharacters(in: .whitespaces)
                value = String(first[first.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
            }
            var attributes: [String: String] = [:]
            for attribute in parts.dropFirst() where !attribute.isEmpty {
                if let eq = attribute.firstIndex(of: "=") {
                    let key = String(attribute[..<eq]).trimmingCharacters(in: .whitespaces)
                    let val = String(attribute[attribute.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
                    attributes[key] = val
                } else {
                    attributes[attribute] = ""
                }
            }
            result.append(Cookie(name: name, value: value, attributes: attributes, raw: header.value))
        }
        return result
    }
}

/// Lifecycle stage of a captured flow.
public enum FlowState: String, Sendable, Codable {
    /// The request was captured and a response has not finished yet.
    case pending
    /// The response completed successfully.
    case completed
    /// The exchange failed; `Flow.error` describes why.
    case failed
}

/// How the captured connection reached the proxy layer.
public enum FlowTransport: String, Sendable, Codable {
    /// Plain HTTP, no TLS involved.
    case http
    /// HTTPS terminated by the proxy with a generated host certificate.
    case httpsDecrypted
    /// HTTPS tunnelled untouched through CONNECT.
    case httpsTunnelled
    /// HTTPS sent directly by TrafficLens (Edit and Repeat).
    case httpsDirect
}

/// Timestamps and phase durations for a flow.
public struct FlowTiming: Sendable, Codable, Hashable {
    /// When the request started.
    public var start: Date
    /// Duration of the DNS lookup, in seconds.
    public var dns: TimeInterval?
    /// Duration of the TCP connect, in seconds.
    public var connect: TimeInterval?
    /// Duration of the TLS handshake, in seconds.
    public var tls: TimeInterval?
    /// Time from `start` until the first response byte, in seconds.
    public var firstByte: TimeInterval?
    /// When the exchange ended, or `nil` while still in flight.
    public var end: Date?

    /// Creates a timing record.
    /// - Parameters:
    ///   - start: When the request started.
    ///   - dns: DNS lookup duration in seconds.
    ///   - connect: TCP connect duration in seconds.
    ///   - tls: TLS handshake duration in seconds.
    ///   - firstByte: Time to first response byte in seconds.
    ///   - end: When the exchange ended.
    public init(start: Date = Date(), dns: TimeInterval? = nil, connect: TimeInterval? = nil, tls: TimeInterval? = nil, firstByte: TimeInterval? = nil, end: Date? = nil) {
        self.start = start
        self.dns = dns
        self.connect = connect
        self.tls = tls
        self.firstByte = firstByte
        self.end = end
    }

    /// Total elapsed time in seconds, or `nil` when the exchange has not ended.
    public var duration: TimeInterval? {
        end.map { $0.timeIntervalSince(start) }
    }
}

/// Network and TLS details observed for the server connection of a flow.
public struct ConnectionInfo: Sendable, Codable, Hashable {
    /// Host name of the server, when known.
    public var remoteHost: String?
    /// Resolved IP address of the server, when known.
    public var remoteIP: String?
    /// TCP port connected to.
    public var remotePort: Int?
    /// Negotiated TLS version, for encrypted connections.
    public var tlsVersion: String?
    /// Negotiated TLS cipher suite.
    public var cipherSuite: String?
    /// Subject of the server certificate.
    public var certificateSubject: String?
    /// Expiry date of the server certificate.
    public var certificateExpiry: Date?

    /// Creates connection details.
    /// - Parameters:
    ///   - remoteHost: Server host name.
    ///   - remoteIP: Resolved server IP address.
    ///   - remotePort: TCP port.
    ///   - tlsVersion: Negotiated TLS version.
    ///   - cipherSuite: Negotiated TLS cipher suite.
    ///   - certificateSubject: Server certificate subject.
    ///   - certificateExpiry: Server certificate expiry date.
    public init(remoteHost: String? = nil, remoteIP: String? = nil, remotePort: Int? = nil, tlsVersion: String? = nil, cipherSuite: String? = nil, certificateSubject: String? = nil, certificateExpiry: Date? = nil) {
        self.remoteHost = remoteHost
        self.remoteIP = remoteIP
        self.remotePort = remotePort
        self.tlsVersion = tlsVersion
        self.cipherSuite = cipherSuite
        self.certificateSubject = certificateSubject
        self.certificateExpiry = certificateExpiry
    }
}

/// The captured HTTP request of a flow.
public struct RecordedRequest: Sendable, Codable {
    /// HTTP method, such as `GET` or `POST`.
    public var method: String
    /// Full request URL as text.
    public var url: String
    /// HTTP version string from the request line.
    public var protocolVersion: String
    /// Request headers in wire order.
    public var headers: [HeaderField]
    /// Parsed query parameters from the URL.
    public var queryItems: [QueryItem]
    /// Cookies sent with the request.
    public var cookies: [Cookie]
    /// Captured request body, if any.
    public var body: BodyStorage?
    /// Size of the request body in bytes.
    public var bodySize: Int

    /// Creates a recorded request.
    /// - Parameters:
    ///   - method: HTTP method.
    ///   - url: Full request URL.
    ///   - protocolVersion: HTTP version string.
    ///   - headers: Request headers.
    ///   - queryItems: Parsed query parameters.
    ///   - cookies: Cookies sent with the request.
    ///   - body: Captured request body.
    ///   - bodySize: Body size in bytes.
    public init(method: String, url: String, protocolVersion: String, headers: [HeaderField], queryItems: [QueryItem] = [], cookies: [Cookie] = [], body: BodyStorage? = nil, bodySize: Int = 0) {
        self.method = method
        self.url = url
        self.protocolVersion = protocolVersion
        self.headers = headers
        self.queryItems = queryItems
        self.cookies = cookies
        self.body = body
        self.bodySize = bodySize
    }

    /// Looks up a header value, ignoring case.
    /// - Parameter name: Header name to find.
    /// - Returns: The first matching header value, or `nil` when absent.
    public func header(_ name: String) -> String? {
        headers.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value
    }
}

/// The captured HTTP response of a flow.
public struct RecordedResponse: Sendable, Codable {
    /// HTTP status code.
    public var status: Int
    /// Reason phrase from the status line.
    public var reason: String
    /// HTTP version string from the status line.
    public var protocolVersion: String
    /// Response headers in wire order.
    public var headers: [HeaderField]
    /// Cookies set by the response.
    public var cookies: [Cookie]
    /// Captured response body, if any.
    public var body: BodyStorage?
    /// Size of the response body in bytes.
    public var bodySize: Int

    /// Creates a recorded response.
    /// - Parameters:
    ///   - status: HTTP status code.
    ///   - reason: Reason phrase.
    ///   - protocolVersion: HTTP version string.
    ///   - headers: Response headers.
    ///   - cookies: Cookies set by the response.
    ///   - body: Captured response body.
    ///   - bodySize: Body size in bytes.
    public init(status: Int, reason: String, protocolVersion: String, headers: [HeaderField], cookies: [Cookie] = [], body: BodyStorage? = nil, bodySize: Int = 0) {
        self.status = status
        self.reason = reason
        self.protocolVersion = protocolVersion
        self.headers = headers
        self.cookies = cookies
        self.body = body
        self.bodySize = bodySize
    }

    /// Looks up a header value, ignoring case.
    /// - Parameter name: Header name to find.
    /// - Returns: The first matching header value, or `nil` when absent.
    public func header(_ name: String) -> String? {
        headers.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value
    }
}

/// A single captured HTTP exchange shown in the flow list.
public struct Flow: Identifiable, Sendable, Codable {
    /// Stable identifier assigned by the store.
    public let id: Int
    /// Name of the app that sent the request.
    public var clientApp: String
    /// Current lifecycle state of the exchange.
    public var state: FlowState
    /// Failure description when the exchange failed.
    public var error: String?
    /// How the connection reached the proxy.
    public var transport: FlowTransport
    /// Name of the rule that modified this flow, if any.
    public var appliedRule: String?
    /// Identifier of the flow this one was repeated from.
    public var originalFlowID: Int?
    /// Captured request.
    public var request: RecordedRequest
    /// Captured response, available once the exchange completes.
    public var response: RecordedResponse?
    /// Timing measurements.
    public var timing: FlowTiming
    /// Connection details.
    public var connection: ConnectionInfo
    /// Number of request body bytes sent to the server.
    public var bytesSent: Int
    /// Number of response body bytes received from the server.
    public var bytesReceived: Int
    /// Whether the flow was created by Edit and Repeat.
    public var isResent: Bool

    /// Creates a flow.
    /// - Parameters:
    ///   - id: Stable identifier.
    ///   - clientApp: Name of the sending app.
    ///   - state: Initial lifecycle state.
    ///   - error: Failure description, if any.
    ///   - transport: How the connection reached the proxy.
    ///   - appliedRule: Name of the rule that modified the flow.
    ///   - originalFlowID: Identifier of the flow this one was repeated from.
    ///   - request: Captured request.
    ///   - response: Captured response.
    ///   - timing: Timing measurements.
    ///   - connection: Connection details.
    ///   - bytesSent: Request body bytes sent.
    ///   - bytesReceived: Response body bytes received.
    ///   - isResent: Whether the flow came from Edit and Repeat.
    public init(id: Int, clientApp: String, state: FlowState, error: String? = nil, transport: FlowTransport, appliedRule: String? = nil, originalFlowID: Int? = nil, request: RecordedRequest, response: RecordedResponse? = nil, timing: FlowTiming, connection: ConnectionInfo, bytesSent: Int = 0, bytesReceived: Int = 0, isResent: Bool = false) {
        self.id = id
        self.clientApp = clientApp
        self.state = state
        self.error = error
        self.transport = transport
        self.appliedRule = appliedRule
        self.originalFlowID = originalFlowID
        self.request = request
        self.response = response
        self.timing = timing
        self.connection = connection
        self.bytesSent = bytesSent
        self.bytesReceived = bytesReceived
        self.isResent = isResent
    }

    /// Request host, falling back to the server host from the connection details.
    public var host: String {
        if let host = URLComponents(string: request.url)?.host {
            return host
        }
        return connection.remoteHost ?? ""
    }

    /// Request URL scheme, defaulting from the transport when the URL has none.
    public var scheme: String {
        URLComponents(string: request.url)?.scheme?.lowercased() ?? (transport == .http ? "http" : "https")
    }

    /// Request URL path, or `/` when the URL carries no path.
    public var path: String {
        guard let components = URLComponents(string: request.url) else { return "" }
        return components.path.isEmpty ? "/" : components.path
    }

    /// HTTP status code of the response, when one has been captured.
    public var statusCode: Int? { response?.status }

    /// Content type from the response, falling back to the request.
    public var contentType: String? {
        response?.header("Content-Type") ?? request.header("Content-Type")
    }

    /// Whether the content type indicates JSON.
    public var isJSON: Bool {
        guard let type = contentType?.lowercased() else { return false }
        return type.contains("json")
    }

    /// Whether the content type indicates an image.
    public var isImage: Bool {
        guard let type = contentType?.lowercased() else { return false }
        return type.hasPrefix("image/")
    }

    /// Total elapsed time in seconds, or `nil` while the exchange is in flight.
    public var duration: TimeInterval? {
        timing.duration
    }

    /// URL text shown for the flow in the list.
    public var displayURL: String {
        request.url
    }
}
