//
//  HTTPUtilities.swift
//  ProxyCore
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import NIOCore
import NIOHTTP1
import FlowStore

/// Destination of an HTTP request, resolved from its request target and headers.
public struct RequestTarget: Sendable, Equatable {
    /// Host name or address of the origin server.
    public var host: String
    /// Port of the origin server.
    public var port: Int
    /// Path and query, as sent to the origin server.
    public var originForm: String
    /// Full URL of the request.
    public var absoluteURL: String
    /// URL scheme, either `http` or `https`.
    public var scheme: String

    /// Creates a request target.
    /// - Parameters:
    ///   - host: Host name or address of the origin server.
    ///   - port: Port of the origin server.
    ///   - originForm: Path and query sent to the origin server.
    ///   - absoluteURL: Full URL of the request.
    ///   - scheme: URL scheme, either `http` or `https`.
    public init(host: String, port: Int, originForm: String, absoluteURL: String, scheme: String) {
        self.host = host
        self.port = port
        self.originForm = originForm
        self.absoluteURL = absoluteURL
        self.scheme = scheme
    }
}

/// Stateless helpers for parsing and rewriting HTTP/1.1 messages.
public enum HTTPUtilities {
    // MARK: - Request target

    /// Resolves the destination of a request from its absolute URL or `Host` header.
    /// - Parameter head: The request head to inspect.
    /// - Returns: The resolved request target.
    /// - Throws: `ProxyError.invalidRequest` when the URL or `Host` header is missing or malformed.
    public static func parseTarget(head: HTTPRequestHead) throws -> RequestTarget {
        let uri = head.uri
        if let schemeRange = uri.range(of: "://") {
            let scheme = String(uri[..<schemeRange.lowerBound]).lowercased()
            let rest = uri[schemeRange.upperBound...]
            let authorityEnd = rest.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) ?? rest.endIndex
            let authority = String(rest[..<authorityEnd])
            var path = String(rest[authorityEnd...])
            if path.isEmpty { path = "/" }
            if path.hasPrefix("?") { path = "/" + path }
            let defaultPort = scheme == "https" ? 443 : 80
            guard let (host, port) = parseAuthority(authority, defaultPort: defaultPort) else {
                throw ProxyError.invalidRequest("Invalid request URL: \(uri)")
            }
            return RequestTarget(host: host, port: port, originForm: path, absoluteURL: uri, scheme: scheme)
        }

        guard let hostHeader = head.headers.first(name: "Host"), !hostHeader.isEmpty else {
            throw ProxyError.invalidRequest("Request has no Host header and no absolute URL.")
        }
        guard let (host, port) = parseAuthority(hostHeader, defaultPort: 80) else {
            throw ProxyError.invalidRequest("Invalid Host header: \(hostHeader)")
        }
        let path = uri.hasPrefix("/") ? uri : "/" + uri
        return RequestTarget(host: host, port: port, originForm: path, absoluteURL: "http://\(hostHeader)\(path)", scheme: "http")
    }

    /// Splits an authority into host and port, handling bracketed IPv6 literals.
    /// - Parameters:
    ///   - authority: Authority text such as `example.com:8080` or `[::1]:8080`.
    ///   - defaultPort: Port used when the authority omits one.
    /// - Returns: The host and port, or `nil` when the authority is malformed.
    public static func parseAuthority(_ authority: String, defaultPort: Int) -> (host: String, port: Int)? {
        var host = authority
        var port = defaultPort
        if authority.hasPrefix("[") {
            guard let close = authority.firstIndex(of: "]") else { return nil }
            host = String(authority[authority.index(after: authority.startIndex)..<close])
            let after = authority[authority.index(after: close)...]
            if after.hasPrefix(":") {
                guard let parsed = Int(after.dropFirst()), (1...65535).contains(parsed) else { return nil }
                port = parsed
            }
        } else if let colon = authority.lastIndex(of: ":"), authority.firstIndex(of: ":") == colon {
            let portString = String(authority[authority.index(after: colon)...])
            if let parsed = Int(portString), (1...65535).contains(parsed) {
                host = String(authority[..<colon])
                port = parsed
            }
        }
        guard !host.isEmpty else { return nil }
        return (host, port)
    }

    /// Checks whether a host refers to the loopback interface.
    /// - Parameter host: Host name or address, optionally wrapped in brackets.
    /// - Returns: `true` for `localhost`, `::1`, and `127.0.0.0/8` addresses.
    public static func isLoopback(host: String) -> Bool {
        let normalized = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if normalized == "localhost" || normalized == "::1" || normalized == "0:0:0:0:0:0:0:1" {
            return true
        }
        if normalized.hasPrefix("127.") {
            return true
        }
        return false
    }

    // MARK: - Query and headers

    /// Parses the query string of an origin-form target into decoded name/value pairs.
    /// - Parameter originForm: Path and query, such as `/search?q=swift`.
    /// - Returns: The decoded query items in their original order.
    public static func queryItems(from originForm: String) -> [QueryItem] {
        guard let questionMark = originForm.firstIndex(of: "?") else { return [] }
        let query = originForm[originForm.index(after: questionMark)...]
        guard !query.isEmpty else { return [] }
        var items: [QueryItem] = []
        for pair in query.split(separator: "&", omittingEmptySubsequences: false) {
            let text = String(pair)
            if let equals = text.firstIndex(of: "=") {
                let rawName = String(text[..<equals])
                let rawValue = String(text[text.index(after: equals)...])
                items.append(QueryItem(name: decodeQueryComponent(rawName), value: decodeQueryComponent(rawValue)))
            } else if !text.isEmpty {
                items.append(QueryItem(name: decodeQueryComponent(text), value: ""))
            }
        }
        return items
    }

    /// Decodes one query component, treating `+` as a space.
    /// - Parameter value: The raw component text.
    /// - Returns: The percent-decoded text, or the input with `+` replaced when decoding fails.
    private static func decodeQueryComponent(_ value: String) -> String {
        let spaced = value.replacingOccurrences(of: "+", with: " ")
        return spaced.removingPercentEncoding ?? spaced
    }

    /// Converts NIO headers into the recorded header representation.
    /// - Parameter headers: The headers to convert.
    /// - Returns: The headers in their original order.
    public static func headerFields(from headers: HTTPHeaders) -> [HeaderField] {
        headers.map { HeaderField(name: $0.name, value: $0.value) }
    }

    /// Checks whether a request asks to upgrade the connection, as WebSocket handshakes do.
    /// - Parameter head: The request head to inspect.
    /// - Returns: `true` when an `Upgrade` header is present.
    public static func isUpgradeRequest(_ head: HTTPRequestHead) -> Bool {
        head.headers.first(name: "Upgrade") != nil
    }

    /// Removes proxy and hop-by-hop headers before forwarding to the origin server.
    /// - Parameters:
    ///   - headers: The client's request headers.
    ///   - isUpgrade: Whether to keep `Connection` and `Upgrade` for a protocol upgrade.
    /// - Returns: The headers to send upstream.
    public static func forwardedRequestHeaders(_ headers: HTTPHeaders, isUpgrade: Bool) -> HTTPHeaders {
        var connectionTokens = Set<String>()
        for value in headers["Connection"] {
            for token in value.split(separator: ",") {
                connectionTokens.insert(token.trimmingCharacters(in: .whitespaces).lowercased())
            }
        }
        var result = HTTPHeaders()
        for (name, value) in headers {
            let lower = name.lowercased()
            if lower == "proxy-connection" || lower == "proxy-authorization" || lower == "proxy-authenticate" {
                continue
            }
            if lower == "keep-alive" {
                continue
            }
            if lower == "connection" {
                if isUpgrade {
                    result.add(name: name, value: value)
                }
                continue
            }
            if lower == "upgrade" {
                if isUpgrade {
                    result.add(name: name, value: value)
                }
                continue
            }
            if connectionTokens.contains(lower) {
                continue
            }
            result.add(name: name, value: value)
        }
        return result
    }

    /// Removes hop-by-hop headers from a response before forwarding to the client.
    /// - Parameters:
    ///   - headers: The origin server's response headers.
    ///   - closeDelimited: Whether the body is delimited by connection close, which
    ///     forces a `Connection: close` header.
    /// - Returns: The headers to send to the client.
    public static func forwardedResponseHeaders(_ headers: HTTPHeaders, closeDelimited: Bool) -> HTTPHeaders {
        var result = HTTPHeaders()
        for (name, value) in headers {
            let lower = name.lowercased()
            if lower == "connection" || lower == "keep-alive" || lower == "proxy-connection" {
                continue
            }
            result.add(name: name, value: value)
        }
        if closeDelimited {
            result.replaceOrAdd(name: "Connection", value: "close")
        }
        return result
    }

    // MARK: - Sizes

    /// Computes the wire size of a request head, including the terminating blank line.
    /// - Parameters:
    ///   - method: Request method.
    ///   - target: Request target as sent on the wire.
    ///   - version: HTTP version string.
    ///   - headers: Request headers.
    /// - Returns: The size in bytes.
    public static func requestHeadSize(method: String, target: String, version: String, headers: HTTPHeaders) -> Int {
        var size = method.count + 1 + target.count + 1 + version.count + 2
        for (name, value) in headers {
            size += name.count + 2 + value.count + 2
        }
        return size + 2
    }

    /// Computes the wire size of a response head, including the terminating blank line.
    /// - Parameters:
    ///   - version: HTTP version string.
    ///   - status: Numeric status code.
    ///   - reason: Reason phrase.
    ///   - headers: Response headers.
    /// - Returns: The size in bytes.
    public static func responseHeadSize(version: String, status: Int, reason: String, headers: HTTPHeaders) -> Int {
        var size = version.count + 1 + String(status).count + 1 + reason.count + 2
        for (name, value) in headers {
            size += name.count + 2 + value.count + 2
        }
        return size + 2
    }

    // MARK: - Response framing

    /// Checks whether a status code may carry a response body.
    /// - Parameter status: Numeric status code.
    /// - Returns: `false` for 1xx, 204, and 304 responses, `true` otherwise.
    public static func statusAllowsBody(_ status: Int) -> Bool {
        if (100...199).contains(status) { return false }
        if status == 204 || status == 304 { return false }
        return true
    }

    /// Checks whether a message uses chunked transfer encoding.
    /// - Parameter headers: The message headers.
    /// - Returns: `true` when `Transfer-Encoding` contains `chunked`.
    public static func isChunked(_ headers: HTTPHeaders) -> Bool {
        headers.first(name: "Transfer-Encoding")?.lowercased().contains("chunked") ?? false
    }

    /// Checks whether a message declares a `Content-Length` header.
    /// - Parameter headers: The message headers.
    /// - Returns: `true` when a `Content-Length` header is present.
    public static func hasContentLength(_ headers: HTTPHeaders) -> Bool {
        headers.first(name: "Content-Length") != nil
    }

    /// Builds a plain-text error response generated by the proxy itself.
    /// - Parameters:
    ///   - status: Status code of the response.
    ///   - message: Body text describing the error.
    ///   - keepAlive: Whether the connection should stay open after the response.
    /// - Returns: The response head and its body buffer.
    public static func errorResponse(status: HTTPResponseStatus, message: String, keepAlive: Bool) -> (HTTPResponseHead, ByteBuffer) {
        let body = Data(message.utf8)
        var headers = HTTPHeaders()
        headers.add(name: "Content-Type", value: "text/plain; charset=utf-8")
        headers.add(name: "Content-Length", value: String(body.count))
        headers.add(name: "Connection", value: keepAlive ? "keep-alive" : "close")
        let head = HTTPResponseHead(version: .http1_1, status: status, headers: headers)
        return (head, ByteBuffer(bytes: body))
    }

    /// Formats an HTTP version as it appears on the wire.
    /// - Parameter version: The version to format.
    /// - Returns: A string such as `HTTP/1.1`.
    public static func versionString(_ version: HTTPVersion) -> String {
        "HTTP/\(version.major).\(version.minor)"
    }
}
