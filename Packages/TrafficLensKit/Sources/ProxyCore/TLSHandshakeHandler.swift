//
//  TLSHandshakeHandler.swift
//  ProxyCore
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import NIOCore
import NIOSSL
import NIOTLS
import FlowStore

/// Observes the TLS handshake on an upstream connection and reports the
/// negotiated version and server certificate, or the handshake error.
public final class TLSHandshakeHandler: ChannelInboundHandler, @unchecked Sendable {
    /// Inbound data type handled by this handler.
    public typealias InboundIn = ByteBuffer

    /// Called once with the negotiated version and server certificate.
    private let onComplete: @Sendable (TLSVersion?, NIOSSLCertificate?) -> Void
    /// Called once when the handshake fails.
    private let onFailure: @Sendable (Error) -> Void
    /// Whether a result has already been reported.
    private var finished = false

    /// Creates a handler that reports the outcome of an upstream TLS handshake.
    /// - Parameters:
    ///   - onComplete: Called with the negotiated version and server certificate.
    ///   - onFailure: Called when the handshake fails.
    public init(
        onComplete: @escaping @Sendable (TLSVersion?, NIOSSLCertificate?) -> Void,
        onFailure: @escaping @Sendable (Error) -> Void
    ) {
        self.onComplete = onComplete
        self.onFailure = onFailure
    }

    /// Reports the handshake result when the TLS handshake completes.
    /// - Parameters:
    ///   - context: The handler context.
    ///   - event: The inbound user event.
    public func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        if let tlsEvent = event as? TLSUserEvent, case .handshakeCompleted = tlsEvent, !finished {
            finished = true
            let sync = context.pipeline.syncOperations
            let version = try? sync.nioSSL_tlsVersion()
            let peer = try? sync.nioSSL_peerCertificate()
            onComplete(version ?? nil, peer ?? nil)
        }
        context.fireUserInboundEventTriggered(event)
    }

    /// Reports the error as a handshake failure when no result was reported yet.
    /// - Parameters:
    ///   - context: The handler context.
    ///   - error: The caught error.
    public func errorCaught(context: ChannelHandlerContext, error: Error) {
        if !finished {
            finished = true
            onFailure(error)
        }
        context.fireErrorCaught(error)
    }
}

/// Observes the client-side TLS handshake for a decrypted HTTPS connection.
/// If the client rejects the generated certificate (for example because of
/// certificate pinning), a failed flow is recorded with a clear message.
final class MITMClientHandshakeHandler: ChannelInboundHandler, @unchecked Sendable {
    /// Inbound data type handled by this handler.
    typealias InboundIn = ByteBuffer

    /// Target host name of the decrypted connection.
    private let host: String
    /// Target port of the decrypted connection.
    private let port: Int
    /// Name of the app that opened the connection.
    private let clientApp: String
    /// Store that receives the failed flow.
    private let store: FlowStore
    /// Whether flow recording is currently enabled.
    private let isRecording: () -> Bool
    /// Whether the handshake has already completed or failed.
    private var finished = false

    /// Creates a handler that records client-side handshake failures.
    /// - Parameters:
    ///   - host: Target host name.
    ///   - port: Target port.
    ///   - clientApp: Name of the app that opened the connection.
    ///   - store: Store that receives the failed flow.
    ///   - isRecording: Returns whether flow recording is enabled.
    init(host: String, port: Int, clientApp: String, store: FlowStore, isRecording: @escaping () -> Bool) {
        self.host = host
        self.port = port
        self.clientApp = clientApp
        self.store = store
        self.isRecording = isRecording
    }

    /// Marks the handshake as complete when the TLS handshake finishes.
    /// - Parameters:
    ///   - context: The handler context.
    ///   - event: The inbound user event.
    public func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        if let tlsEvent = event as? TLSUserEvent, case .handshakeCompleted = tlsEvent {
            finished = true
        }
        context.fireUserInboundEventTriggered(event)
    }

    /// Records a failed flow when the handshake errors before completing.
    /// - Parameters:
    ///   - context: The handler context.
    ///   - error: The caught error.
    public func errorCaught(context: ChannelHandlerContext, error: Error) {
        if !finished {
            finished = true
            recordFailure(error)
        }
        context.fireErrorCaught(error)
    }

    /// Records a failed flow when the client closes the connection mid-handshake.
    /// - Parameter context: The handler context.
    func channelInactive(context: ChannelHandlerContext) {
        if !finished {
            finished = true
            recordFailure(nil)
        }
        context.fireChannelInactive()
    }

    /// Stores a failed flow describing the client-side handshake failure.
    /// - Parameter error: The handshake error, or `nil` when the client disconnected.
    private func recordFailure(_ error: Error?) {
        guard isRecording() else { return }
        let detail = error?.localizedDescription ?? "The client closed the connection during the TLS handshake."
        let message = "TLS handshake with the client failed for \(host):\(port). The app may use certificate pinning. \(detail)"
        let request = RecordedRequest(
            method: "CONNECT",
            url: "https://\(host):\(port)",
            protocolVersion: "HTTP/1.1",
            headers: []
        )
        let connection = ConnectionInfo(remoteHost: host, remotePort: port)
        let start = Date()
        let id = store.beginFlow(
            request: request,
            clientApp: clientApp,
            transport: .httpsDecrypted,
            timing: FlowTiming(start: start),
            connection: connection
        )
        store.failFlow(
            id: id,
            error: message,
            timing: FlowTiming(start: start, end: Date()),
            connection: connection,
            bytesSent: 0,
            bytesReceived: 0
        )
    }
}
