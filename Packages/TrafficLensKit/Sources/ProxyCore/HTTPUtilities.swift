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

public struct RequestTarget: Sendable, Equatable {
    public var host: String
    public var port: Int
    /// Path and query, as sent to the origin server.
    public var originForm: String
    public var absoluteURL: String
    public var scheme: String

    public init(host: String, port: Int, originForm: String, absoluteURL: String, scheme: String) {
        self.host = host
        self.port = port
        self.originForm = originForm
        self.absoluteURL = absoluteURL
        self.scheme = scheme
    }
}

public enum HTTPUtilities {
    // MARK: - Request target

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

    private static func decodeQueryComponent(_ value: String) -> String {
        let spaced = value.replacingOccurrences(of: "+", with: " ")
        return spaced.removingPercentEncoding ?? spaced
    }

    public static func headerFields(from headers: HTTPHeaders) -> [HeaderField] {
        headers.map { HeaderField(name: $0.name, value: $0.value) }
    }

    public static func isUpgradeRequest(_ head: HTTPRequestHead) -> Bool {
        head.headers.first(name: "Upgrade") != nil
    }

    /// Removes proxy and hop-by-hop headers before forwarding to the origin server.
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

    public static func requestHeadSize(method: String, target: String, version: String, headers: HTTPHeaders) -> Int {
        var size = method.count + 1 + target.count + 1 + version.count + 2
        for (name, value) in headers {
            size += name.count + 2 + value.count + 2
        }
        return size + 2
    }

    public static func responseHeadSize(version: String, status: Int, reason: String, headers: HTTPHeaders) -> Int {
        var size = version.count + 1 + String(status).count + 1 + reason.count + 2
        for (name, value) in headers {
            size += name.count + 2 + value.count + 2
        }
        return size + 2
    }

    // MARK: - Response framing

    public static func statusAllowsBody(_ status: Int) -> Bool {
        if (100...199).contains(status) { return false }
        if status == 204 || status == 304 { return false }
        return true
    }

    public static func isChunked(_ headers: HTTPHeaders) -> Bool {
        headers.first(name: "Transfer-Encoding")?.lowercased().contains("chunked") ?? false
    }

    public static func hasContentLength(_ headers: HTTPHeaders) -> Bool {
        headers.first(name: "Content-Length") != nil
    }

    public static func errorResponse(status: HTTPResponseStatus, message: String, keepAlive: Bool) -> (HTTPResponseHead, ByteBuffer) {
        let body = Data(message.utf8)
        var headers = HTTPHeaders()
        headers.add(name: "Content-Type", value: "text/plain; charset=utf-8")
        headers.add(name: "Content-Length", value: String(body.count))
        headers.add(name: "Connection", value: keepAlive ? "keep-alive" : "close")
        let head = HTTPResponseHead(version: .http1_1, status: status, headers: headers)
        return (head, ByteBuffer(bytes: body))
    }

    public static func versionString(_ version: HTTPVersion) -> String {
        "HTTP/\(version.major).\(version.minor)"
    }
}
