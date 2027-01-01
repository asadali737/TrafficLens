//
//  ConnectTunnel.swift
//  ProxyCore
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import NIOCore
import NIOPosix
import NIOHTTP1
import FlowStore

/// Handles a CONNECT request by opening a TCP tunnel to the target. In version 1
/// this is the path for HTTPS hosts that are not in the SSL Proxying list.
final class ConnectTunnel: @unchecked Sendable {
    /// Identifier of the flow recorded for this tunnel, if recording is enabled.
    let flowID: Int?
    /// Shared proxy context providing configuration, the flow store, and the thread pool.
    let context: ProxyContext
    /// Channel connected to the proxy client.
    let clientChannel: Channel
    /// Target host name requested by the client.
    let host: String
    /// Target port requested by the client.
    let port: Int
    /// Time at which the CONNECT request was received.
    let startDate: Date

    /// Connection handler that owns this tunnel and receives its lifecycle callbacks.
    private weak var handler: ProxyConnectionHandler?
    /// Event loop on which all tunnel work runs.
    private let eventLoop: EventLoop
    /// Byte counters shared with the relay handlers.
    private let stats = RelayStats()
    /// Channel connected to the origin server once the tunnel is established.
    private var upstreamChannel: Channel?
    /// Whether the tunnel has already completed or failed.
    private var completed = false
    /// Time spent resolving the target host, in seconds.
    private var dnsDuration: TimeInterval?
    /// Time spent establishing the upstream TCP connection, in seconds.
    private var connectDuration: TimeInterval?
    /// Connection details recorded for the flow.
    private var connectionInfo: ConnectionInfo
    /// Start time of the DNS lookup, used to measure its duration.
    private var dnsStartDate: Date?
    /// Start time of the upstream connect attempt, used to measure its duration.
    private var connectStartDate: Date?
    /// Error from the most recent failed connect attempt, used when all addresses fail.
    private var lastConnectError: Error?

    /// Creates a tunnel for a CONNECT request.
    /// - Parameters:
    ///   - context: Shared proxy context.
    ///   - flowID: Identifier of the flow to record, if any.
    ///   - clientChannel: Channel connected to the proxy client.
    ///   - host: Target host name.
    ///   - port: Target port.
    ///   - startDate: Time at which the request was received.
    ///   - handler: Connection handler that owns the tunnel.
    init(
        context: ProxyContext,
        flowID: Int?,
        clientChannel: Channel,
        host: String,
        port: Int,
        startDate: Date,
        handler: ProxyConnectionHandler
    ) {
        self.context = context
        self.flowID = flowID
        self.clientChannel = clientChannel
        self.host = host
        self.port = port
        self.startDate = startDate
        self.handler = handler
        self.eventLoop = clientChannel.eventLoop
        self.connectionInfo = ConnectionInfo(remoteHost: host, remotePort: port)
    }

    /// Resolves the target host and begins connecting to the returned addresses.
    func start() {
        dnsStartDate = Date()
        let host = self.host
        let port = self.port
        context.threadPool.runIfActive(eventLoop: eventLoop) {
            try DNSResolver.resolve(host: host, port: port)
        }.whenComplete { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let error):
                let proxyError = (error as? ProxyError) ?? .dnsFailure(host: host, detail: error.localizedDescription)
                self.fail(proxyError)
            case .success(let addresses):
                self.dnsDuration = Date().timeIntervalSince(self.dnsStartDate ?? Date())
                self.connect(addresses: addresses, index: 0)
            }
        }
    }

    /// Attempts to connect to the address at `index`, falling back to the next
    /// address when the attempt fails.
    /// - Parameters:
    ///   - addresses: Resolved addresses to try in order.
    ///   - index: Index of the address to try.
    private func connect(addresses: [SocketAddress], index: Int) {
        guard index < addresses.count else {
            let error = lastConnectError.map { ProxyError.mapConnectError($0, host: host, port: port) }
                ?? ProxyError.connectionFailed(host: host, port: port, detail: "No addresses to connect to")
            fail(error)
            return
        }
        let address = addresses[index]
        if connectStartDate == nil {
            connectStartDate = Date()
        }
        let bootstrap = ClientBootstrap(group: eventLoop)
            .connectTimeout(context.configuration.connectTimeout)
            .channelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
        bootstrap.connect(to: address).whenComplete { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let channel):
                self.connectDuration = Date().timeIntervalSince(self.connectStartDate ?? Date())
                self.upstreamChannel = channel
                self.connectionInfo.remoteIP = address.ipAddress
                self.connectionInfo.remotePort = address.port ?? self.port
                self.sendEstablished()
            case .failure(let error):
                self.lastConnectError = error
                self.connect(addresses: addresses, index: index + 1)
            }
        }
    }

    /// Sends the `200 Connection Established` response and starts relaying bytes.
    private func sendEstablished() {
        let status = HTTPResponseStatus(statusCode: 200, reasonPhrase: "Connection Established")
        let head = HTTPResponseHead(version: .http1_1, status: status, headers: HTTPHeaders())
        clientChannel.write(HTTPServerResponsePart.head(head), promise: nil)
        clientChannel.writeAndFlush(HTTPServerResponsePart.end(nil)).whenComplete { [weak self] _ in
            guard let self, let upstream = self.upstreamChannel else { return }
            // Let the request decoder finish delivering the CONNECT end part before
            // the HTTP handlers are removed from the client pipeline.
            self.eventLoop.execute {
                self.completeEstablished()
                let flowID = self.flowID
                let store = self.context.store
                let stats = self.stats
                self.handler?.beginTunnelRelay(upstream: upstream, stats: stats, onClose: {
                    guard let flowID else { return }
                    let endDate = Date()
                    let totals = stats.snapshot
                    store.updateFlow(id: flowID) { flow in
                        flow.timing.end = endDate
                        flow.bytesSent = totals.sent
                        flow.bytesReceived = totals.received
                    }
                })
            }
        }
    }

    /// Marks the tunnel as established and records the completed flow.
    private func completeEstablished() {
        guard !completed else { return }
        completed = true
        let endDate = Date()
        let timing = FlowTiming(
            start: startDate,
            dns: dnsDuration,
            connect: connectDuration,
            tls: nil,
            firstByte: nil,
            end: endDate
        )
        if let flowID {
            let response = RecordedResponse(
                status: 200,
                reason: "Connection Established",
                protocolVersion: "HTTP/1.1",
                headers: [],
                cookies: [],
                body: nil,
                bodySize: 0
            )
            context.store.completeFlow(
                id: flowID,
                response: response,
                timing: timing,
                connection: connectionInfo,
                bytesSent: 0,
                bytesReceived: 0
            )
        }
    }

    /// Handles the client closing its connection, failing the tunnel if it is
    /// not yet established.
    func clientDisconnected() {
        if !completed {
            fail(ProxyError.clientDisconnected)
        }
        upstreamChannel?.close(promise: nil)
    }

    /// Reports a failure to the client, records the failed flow, and closes the
    /// tunnel.
    /// - Parameter error: The error that caused the failure.
    func fail(_ error: Error) {
        guard !completed else { return }
        completed = true
        let proxyError = (error as? ProxyError) ?? ProxyError.mapConnectError(error, host: host, port: port)
        let message = proxyError.errorDescription ?? "\(proxyError)"
        let status: HTTPResponseStatus
        if case .connectionTimedOut = proxyError {
            status = .gatewayTimeout
        } else {
            status = .badGateway
        }
        let (head, body) = HTTPUtilities.errorResponse(status: status, message: message, keepAlive: false)
        clientChannel.write(HTTPServerResponsePart.head(head), promise: nil)
        clientChannel.write(HTTPServerResponsePart.body(.byteBuffer(body)), promise: nil)
        clientChannel.writeAndFlush(HTTPServerResponsePart.end(nil)).whenComplete { [weak self] _ in
            self?.clientChannel.close(promise: nil)
        }
        let endDate = Date()
        let timing = FlowTiming(
            start: startDate,
            dns: dnsDuration,
            connect: connectDuration,
            tls: nil,
            firstByte: nil,
            end: endDate
        )
        if let flowID {
            context.store.failFlow(
                id: flowID,
                error: message,
                timing: timing,
                connection: connectionInfo,
                bytesSent: 0,
                bytesReceived: 0
            )
        }
        upstreamChannel?.close(promise: nil)
        handler?.tunnelFinished(self)
    }
}
