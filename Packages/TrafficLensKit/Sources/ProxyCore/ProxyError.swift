//
//  ProxyError.swift
//  ProxyCore
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import NIOCore

/// Errors reported by the proxy engine, each with a user-facing description.
public enum ProxyError: Error, LocalizedError, Sendable, Equatable {
    /// The requested listen port is outside the valid range.
    case invalidPort(Int)
    /// Another process is already listening on the port.
    case portInUse(Int)
    /// The process lacks permission to bind the port.
    case permissionDenied(Int)
    /// The listener could not be started for another reason.
    case bindFailed(String)
    /// The proxy has been stopped.
    case stopped
    /// The client sent a malformed request.
    case invalidRequest(String)
    /// The request would route back into TrafficLens itself.
    case loopDetected(host: String, port: Int)
    /// The target host could not be resolved.
    case dnsFailure(host: String, detail: String)
    /// The origin server refused the connection.
    case connectionRefused(host: String, port: Int)
    /// The connection attempt to the origin server timed out.
    case connectionTimedOut(host: String, port: Int)
    /// The connection to the origin server failed for another reason.
    case connectionFailed(host: String, port: Int, detail: String)
    /// A TLS handshake or certificate operation failed.
    case tlsFailure(String)
    /// The client closed the connection before the response finished.
    case clientDisconnected
    /// The origin server closed the connection before sending a response.
    case upstreamClosed

    /// Human-readable description of the error.
    public var errorDescription: String? {
        switch self {
        case .invalidPort(let port):
            return "Port \(port) is not valid. Use a port between 1 and 65535."
        case .portInUse(let port):
            return "Port \(port) is already in use. Choose another port."
        case .permissionDenied(let port):
            return "Permission denied for port \(port). Choose a port above 1024."
        case .bindFailed(let detail):
            return "Could not start the proxy: \(detail)"
        case .stopped:
            return "The proxy is stopped."
        case .invalidRequest(let detail):
            return "Invalid request: \(detail)"
        case .loopDetected(let host, let port):
            return "Refused a request that would loop back to TrafficLens (\(host):\(port))."
        case .dnsFailure(let host, let detail):
            return "DNS lookup failed for \(host): \(detail)"
        case .connectionRefused(let host, let port):
            return "Connection refused by \(host):\(port)."
        case .connectionTimedOut(let host, let port):
            return "Connection to \(host):\(port) timed out."
        case .connectionFailed(let host, let port, let detail):
            return "Could not connect to \(host):\(port): \(detail)"
        case .tlsFailure(let detail):
            return "TLS error: \(detail)"
        case .clientDisconnected:
            return "The client closed the connection before the response finished."
        case .upstreamClosed:
            return "The server closed the connection before sending a response."
        }
    }

    /// Maps a low-level connect error to a readable proxy error.
    /// - Parameters:
    ///   - error: The underlying error to classify.
    ///   - host: Target host name of the failed connection.
    ///   - port: Target port of the failed connection.
    /// - Returns: A proxy error describing the failure.
    public static func mapConnectError(_ error: Error, host: String, port: Int) -> ProxyError {
        if let proxyError = error as? ProxyError {
            return proxyError
        }
        if let ioError = error as? IOError {
            switch ioError.errnoCode {
            case ECONNREFUSED:
                return .connectionRefused(host: host, port: port)
            case ETIMEDOUT:
                return .connectionTimedOut(host: host, port: port)
            default:
                return .connectionFailed(host: host, port: port, detail: ioError.localizedDescription)
            }
        }
        if let channelError = error as? ChannelError {
            switch channelError {
            case .connectTimeout:
                return .connectionTimedOut(host: host, port: port)
            default:
                return .connectionFailed(host: host, port: port, detail: String(describing: channelError))
            }
        }
        return .connectionFailed(host: host, port: port, detail: error.localizedDescription)
    }
}
