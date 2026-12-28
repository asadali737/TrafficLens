import Foundation

public struct HeaderField: Sendable, Hashable, Codable {
    public var name: String
    public var value: String

    public init(name: String, value: String) {
        self.name = name
        self.value = value
    }

    public var line: String { "\(name): \(value)" }
}

public struct QueryItem: Sendable, Hashable, Codable {
    public var name: String
    public var value: String

    public init(name: String, value: String) {
        self.name = name
        self.value = value
    }
}

public struct Cookie: Sendable, Hashable, Codable {
    public var name: String
    public var value: String
    /// Attributes for Set-Cookie (Path, Domain, Expires, HttpOnly, ...).
    public var attributes: [String: String]
    public var raw: String

    public init(name: String, value: String, attributes: [String: String] = [:], raw: String = "") {
        self.name = name
        self.value = value
        self.attributes = attributes
        self.raw = raw
    }

    /// Parses `Cookie: a=b; c=d` request headers.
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

public enum FlowState: String, Sendable, Codable {
    case pending
    case completed
    case failed
}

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

public struct FlowTiming: Sendable, Codable, Hashable {
    public var start: Date
    /// Duration of the DNS lookup, in seconds.
    public var dns: TimeInterval?
    /// Duration of the TCP connect, in seconds.
    public var connect: TimeInterval?
    /// Duration of the TLS handshake, in seconds.
    public var tls: TimeInterval?
    /// Time from `start` until the first response byte, in seconds.
    public var firstByte: TimeInterval?
    public var end: Date?

    public init(start: Date = Date(), dns: TimeInterval? = nil, connect: TimeInterval? = nil, tls: TimeInterval? = nil, firstByte: TimeInterval? = nil, end: Date? = nil) {
        self.start = start
        self.dns = dns
        self.connect = connect
        self.tls = tls
        self.firstByte = firstByte
        self.end = end
    }

    public var duration: TimeInterval? {
        end.map { $0.timeIntervalSince(start) }
    }
}

public struct ConnectionInfo: Sendable, Codable, Hashable {
    public var remoteHost: String?
    public var remoteIP: String?
    public var remotePort: Int?
    public var tlsVersion: String?
    public var cipherSuite: String?
    public var certificateSubject: String?
    public var certificateExpiry: Date?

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

public struct RecordedRequest: Sendable, Codable {
    public var method: String
    public var url: String
    public var protocolVersion: String
    public var headers: [HeaderField]
    public var queryItems: [QueryItem]
    public var cookies: [Cookie]
    public var body: BodyStorage?
    public var bodySize: Int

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

    public func header(_ name: String) -> String? {
        headers.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value
    }
}

public struct RecordedResponse: Sendable, Codable {
    public var status: Int
    public var reason: String
    public var protocolVersion: String
    public var headers: [HeaderField]
    public var cookies: [Cookie]
    public var body: BodyStorage?
    public var bodySize: Int

    public init(status: Int, reason: String, protocolVersion: String, headers: [HeaderField], cookies: [Cookie] = [], body: BodyStorage? = nil, bodySize: Int = 0) {
        self.status = status
        self.reason = reason
        self.protocolVersion = protocolVersion
        self.headers = headers
        self.cookies = cookies
        self.body = body
        self.bodySize = bodySize
    }

    public func header(_ name: String) -> String? {
        headers.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value
    }
}

public struct Flow: Identifiable, Sendable, Codable {
    public let id: Int
    public var clientApp: String
    public var state: FlowState
    public var error: String?
    public var transport: FlowTransport
    public var appliedRule: String?
    public var originalFlowID: Int?
    public var request: RecordedRequest
    public var response: RecordedResponse?
    public var timing: FlowTiming
    public var connection: ConnectionInfo
    public var isPinned: Bool
    public var bytesSent: Int
    public var bytesReceived: Int
    public var isResent: Bool

    public init(id: Int, clientApp: String, state: FlowState, error: String? = nil, transport: FlowTransport, appliedRule: String? = nil, originalFlowID: Int? = nil, request: RecordedRequest, response: RecordedResponse? = nil, timing: FlowTiming, connection: ConnectionInfo, isPinned: Bool = false, bytesSent: Int = 0, bytesReceived: Int = 0, isResent: Bool = false) {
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
        self.isPinned = isPinned
        self.bytesSent = bytesSent
        self.bytesReceived = bytesReceived
        self.isResent = isResent
    }

    public var host: String {
        if let host = URLComponents(string: request.url)?.host {
            return host
        }
        return connection.remoteHost ?? ""
    }

    public var scheme: String {
        URLComponents(string: request.url)?.scheme?.lowercased() ?? (transport == .http ? "http" : "https")
    }

    public var path: String {
        guard let components = URLComponents(string: request.url) else { return "" }
        return components.path.isEmpty ? "/" : components.path
    }

    public var statusCode: Int? { response?.status }

    public var contentType: String? {
        response?.header("Content-Type") ?? request.header("Content-Type")
    }

    public var isJSON: Bool {
        guard let type = contentType?.lowercased() else { return false }
        return type.contains("json")
    }

    public var isImage: Bool {
        guard let type = contentType?.lowercased() else { return false }
        return type.hasPrefix("image/")
    }

    public var duration: TimeInterval? {
        timing.duration
    }

    public var displayURL: String {
        request.url
    }
}
