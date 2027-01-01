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
    public typealias InboundIn = ByteBuffer

    private let onComplete: @Sendable (TLSVersion?, NIOSSLCertificate?) -> Void
    private let onFailure: @Sendable (Error) -> Void
    private var finished = false

    public init(
        onComplete: @escaping @Sendable (TLSVersion?, NIOSSLCertificate?) -> Void,
        onFailure: @escaping @Sendable (Error) -> Void
    ) {
        self.onComplete = onComplete
        self.onFailure = onFailure
    }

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
    typealias InboundIn = ByteBuffer

    private let host: String
    private let port: Int
    private let clientApp: String
    private let store: FlowStore
    private let isRecording: () -> Bool
    private var finished = false

    init(host: String, port: Int, clientApp: String, store: FlowStore, isRecording: @escaping () -> Bool) {
        self.host = host
        self.port = port
        self.clientApp = clientApp
        self.store = store
        self.isRecording = isRecording
    }

    public func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        if let tlsEvent = event as? TLSUserEvent, case .handshakeCompleted = tlsEvent {
            finished = true
        }
        context.fireUserInboundEventTriggered(event)
    }

    public func errorCaught(context: ChannelHandlerContext, error: Error) {
        if !finished {
            finished = true
            recordFailure(error)
        }
        context.fireErrorCaught(error)
    }

    func channelInactive(context: ChannelHandlerContext) {
        if !finished {
            finished = true
            recordFailure(nil)
        }
        context.fireChannelInactive()
    }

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
