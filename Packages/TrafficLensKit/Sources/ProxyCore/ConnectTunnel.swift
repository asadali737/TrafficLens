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
    let flowID: Int?
    let context: ProxyContext
    let clientChannel: Channel
    let host: String
    let port: Int
    let startDate: Date

    private weak var handler: ProxyConnectionHandler?
    private let eventLoop: EventLoop
    private let stats = RelayStats()
    private var upstreamChannel: Channel?
    private var completed = false
    private var dnsDuration: TimeInterval?
    private var connectDuration: TimeInterval?
    private var connectionInfo: ConnectionInfo
    private var dnsStartDate: Date?
    private var connectStartDate: Date?
    private var lastConnectError: Error?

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

    func clientDisconnected() {
        if !completed {
            fail(ProxyError.clientDisconnected)
        }
        upstreamChannel?.close(promise: nil)
    }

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
