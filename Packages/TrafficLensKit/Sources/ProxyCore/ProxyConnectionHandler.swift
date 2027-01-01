//
//  ProxyConnectionHandler.swift
//  ProxyCore
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import NIOCore
import NIOHTTP1
import NIOSSL
import FlowStore

/// Context for a connection that was decrypted with a generated host
/// certificate. The client speaks HTTP/1.1 over TLS to the proxy.
struct MITMContext: Sendable {
    /// Host the client believes it is talking to.
    var host: String
    /// Port the client believes it is talking to.
    var port: Int
    /// Name of the app that opened the connection.
    var clientApp: String
}

/// Handles one client connection: parses requests, starts exchanges or tunnels,
/// terminates TLS for decrypted HTTPS, and switches the pipeline to a raw relay
/// for CONNECT and WebSocket upgrades.
final class ProxyConnectionHandler: ChannelInboundHandler, RemovableChannelHandler, @unchecked Sendable {
    /// Inbound message type handled by this handler.
    typealias InboundIn = HTTPServerRequestPart
    /// Outbound message type written by this handler.
    typealias OutboundOut = HTTPServerResponsePart

    /// Shared proxy services and configuration.
    private let context: ProxyContext
    /// Decryption context when the connection was intercepted with a generated certificate.
    private let mitm: MITMContext?
    /// Channel connected to the client.
    private var clientChannel: Channel?
    /// Active request exchange, if one is in progress.
    private var exchange: RequestExchange?
    /// Active CONNECT tunnel, if one is in progress.
    private var tunnel: ConnectTunnel?

    /// Creates a handler for one client connection.
    /// - Parameters:
    ///   - context: Shared proxy services and configuration.
    ///   - mitm: Decryption context for an intercepted connection, or `nil` for a plain connection.
    init(context: ProxyContext, mitm: MITMContext? = nil) {
        self.context = context
        self.mitm = mitm
    }

    /// Captures the client channel when the handler is added to the pipeline.
    /// - Parameter context: The handler context for this handler.
    func handlerAdded(context: ChannelHandlerContext) {
        clientChannel = context.channel
    }

    /// Routes each inbound HTTP part to the active exchange.
    /// - Parameters:
    ///   - context: The handler context for this handler.
    ///   - data: The inbound request part.
    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let part = unwrapInboundIn(data)
        switch part {
        case .head(let head):
            handleHead(head, context: context)
        case .body(let buffer):
            exchange?.receiveRequestBody(buffer)
        case .end(let trailers):
            exchange?.receiveRequestEnd(trailers)
        }
    }

    /// Notifies the active exchange or tunnel that the client disconnected.
    /// - Parameter context: The handler context for this handler.
    func channelInactive(context: ChannelHandlerContext) {
        exchange?.clientDisconnected()
        tunnel?.clientDisconnected()
        exchange = nil
        tunnel = nil
    }

    /// Fails the active exchange or tunnel and closes the client connection.
    /// - Parameters:
    ///   - context: The handler context for this handler.
    ///   - error: The error that occurred in the pipeline.
    func errorCaught(context: ChannelHandlerContext, error: Error) {
        exchange?.fail(error: error)
        tunnel?.fail(error)
        context.close(promise: nil)
    }

    // MARK: - Requests

    /// Dispatches a request head to CONNECT or plain request handling.
    /// - Parameters:
    ///   - head: The request head received from the client.
    ///   - ctx: The handler context for this handler.
    private func handleHead(_ head: HTTPRequestHead, context ctx: ChannelHandlerContext) {
        if exchange != nil || tunnel != nil {
            sendError(
                status: .badRequest,
                message: "TrafficLens does not support pipelined requests on one connection.",
                on: ctx.channel,
                keepAlive: false
            )
            return
        }
        if head.method == .CONNECT {
            handleConnect(head, context: ctx)
        } else {
            handleRequest(head, context: ctx)
        }
    }

    /// Validates a plain HTTP request, records it, and starts an exchange.
    /// - Parameters:
    ///   - head: The request head received from the client.
    ///   - ctx: The handler context for this handler.
    private func handleRequest(_ head: HTTPRequestHead, context ctx: ChannelHandlerContext) {
        let channel = ctx.channel
        let startDate = Date()
        let target: RequestTarget
        if let mitm {
            let path = head.uri.hasPrefix("/") ? head.uri : "/" + head.uri
            target = RequestTarget(
                host: mitm.host,
                port: mitm.port,
                originForm: path,
                absoluteURL: "https://\(mitm.host):\(mitm.port)\(path)",
                scheme: "https"
            )
        } else {
            do {
                target = try HTTPUtilities.parseTarget(head: head)
            } catch {
                let message = (error as? ProxyError)?.errorDescription ?? error.localizedDescription
                sendError(status: .badRequest, message: message, on: channel, keepAlive: false)
                return
            }
            if target.scheme != "http" {
                sendError(
                    status: .badRequest,
                    message: "TrafficLens handles plain HTTP on this path. HTTPS uses CONNECT.",
                    on: channel,
                    keepAlive: false
                )
                return
            }
        }
        if HTTPUtilities.isLoopback(host: target.host) && target.port == context.port {
            let message = ProxyError.loopDetected(host: target.host, port: target.port).errorDescription ?? "Loop detected"
            recordRejectedRequest(head: head, target: target, startDate: startDate, message: message, channel: channel)
            sendError(status: .badRequest, message: message, on: channel, keepAlive: false)
            return
        }

        let headers = HTTPUtilities.headerFields(from: head.headers)
        let request = RecordedRequest(
            method: head.method.rawValue,
            url: target.absoluteURL,
            protocolVersion: HTTPUtilities.versionString(head.version),
            headers: headers,
            queryItems: HTTPUtilities.queryItems(from: target.originForm),
            cookies: Cookie.requestCookies(from: headers)
        )
        let app: (name: String, needsResolution: Bool)
        if let mitm {
            app = (mitm.clientApp, false)
        } else {
            app = resolveClientApp(channel: channel)
        }
        let transport: FlowTransport = mitm == nil ? .http : .httpsDecrypted
        var flowID: Int?
        if context.isRecording {
            flowID = context.store.beginFlow(
                request: request,
                clientApp: app.name,
                transport: transport,
                timing: FlowTiming(start: startDate),
                connection: ConnectionInfo(remoteHost: target.host, remotePort: target.port)
            )
            if let id = flowID, app.needsResolution {
                scheduleAppResolution(flowID: id, channel: channel)
            }
        }

        let mapLocalOverride = context.mapLocal?.override(for: request)
        let exchange = RequestExchange(
            context: context,
            flowID: flowID,
            clientChannel: channel,
            requestHead: head,
            target: target,
            startDate: startDate,
            isUpgrade: HTTPUtilities.isUpgradeRequest(head),
            isHeadRequest: head.method == .HEAD,
            mapLocalOverride: mapLocalOverride,
            handler: self
        )
        self.exchange = exchange
        exchange.start()
    }

    // MARK: - CONNECT

    /// Validates a CONNECT request and decides between decryption and tunnelling.
    /// - Parameters:
    ///   - head: The CONNECT request head received from the client.
    ///   - ctx: The handler context for this handler.
    private func handleConnect(_ head: HTTPRequestHead, context ctx: ChannelHandlerContext) {
        let channel = ctx.channel
        let startDate = Date()
        guard let (host, port) = HTTPUtilities.parseAuthority(head.uri, defaultPort: 443) else {
            sendError(status: .badRequest, message: "Invalid CONNECT target: \(head.uri)", on: channel, keepAlive: false)
            return
        }
        if HTTPUtilities.isLoopback(host: host) && port == context.port {
            let message = ProxyError.loopDetected(host: host, port: port).errorDescription ?? "Loop detected"
            recordRejectedConnect(head: head, host: host, port: port, startDate: startDate, message: message, channel: channel)
            sendError(status: .badRequest, message: message, on: channel, keepAlive: false)
            return
        }

        let app = resolveClientApp(channel: channel)
        let decide: @Sendable (String) -> Void = { [weak self] appName in
            guard let self else { return }
            if self.context.isDecryptionEnabled,
               self.context.sslProxying.shouldDecrypt(host: host, clientApp: appName) {
                self.handleMITMConnect(head: head, host: host, port: port, clientApp: appName, channel: channel)
            } else {
                self.startTunnel(head: head, host: host, port: port, clientApp: appName, startDate: startDate, channel: channel)
            }
        }

        if app.needsResolution && context.sslProxying.configuration.hasAppRules {
            resolveAppForConnect(channel: channel) { appName in
                channel.eventLoop.execute {
                    decide(appName)
                }
            }
        } else {
            decide(app.name)
        }
    }

    /// Records the CONNECT flow and starts an opaque tunnel to the server.
    /// - Parameters:
    ///   - head: The CONNECT request head received from the client.
    ///   - host: Target host from the CONNECT authority.
    ///   - port: Target port from the CONNECT authority.
    ///   - clientApp: Name of the app that opened the connection.
    ///   - startDate: Time the CONNECT request was received.
    ///   - channel: Channel connected to the client.
    private func startTunnel(head: HTTPRequestHead, host: String, port: Int, clientApp: String, startDate: Date, channel: Channel) {
        let headers = HTTPUtilities.headerFields(from: head.headers)
        let request = RecordedRequest(
            method: "CONNECT",
            url: "https://\(host):\(port)",
            protocolVersion: HTTPUtilities.versionString(head.version),
            headers: headers
        )
        var flowID: Int?
        if context.isRecording {
            flowID = context.store.beginFlow(
                request: request,
                clientApp: clientApp,
                transport: .httpsTunnelled,
                timing: FlowTiming(start: startDate),
                connection: ConnectionInfo(remoteHost: host, remotePort: port)
            )
        }
        let tunnel = ConnectTunnel(
            context: context,
            flowID: flowID,
            clientChannel: channel,
            host: host,
            port: port,
            startDate: startDate,
            handler: self
        )
        self.tunnel = tunnel
        tunnel.start()
    }

    /// Accepts the CONNECT request and switches the pipeline to TLS interception.
    /// - Parameters:
    ///   - head: The CONNECT request head received from the client.
    ///   - host: Target host from the CONNECT authority.
    ///   - port: Target port from the CONNECT authority.
    ///   - clientApp: Name of the app that opened the connection.
    ///   - channel: Channel connected to the client.
    private func handleMITMConnect(head: HTTPRequestHead, host: String, port: Int, clientApp: String, channel: Channel) {
        let status = HTTPResponseStatus(statusCode: 200, reasonPhrase: "Connection Established")
        let responseHead = HTTPResponseHead(version: .http1_1, status: status, headers: HTTPHeaders())
        channel.write(HTTPServerResponsePart.head(responseHead), promise: nil)
        channel.writeAndFlush(HTTPServerResponsePart.end(nil)).whenComplete { [weak self] _ in
            guard let self else { return }
            channel.eventLoop.execute {
                self.switchToMITM(host: host, port: port, clientApp: clientApp, channel: channel)
            }
        }
    }

    /// Replaces the HTTP handlers with a TLS server handler and a fresh handler for the decrypted connection.
    /// - Parameters:
    ///   - host: Host the client believes it is talking to.
    ///   - port: Port the client believes it is talking to.
    ///   - clientApp: Name of the app that opened the connection.
    ///   - channel: Channel connected to the client.
    private func switchToMITM(host: String, port: Int, clientApp: String, channel: Channel) {
        do {
            let sslContext = try context.serverSSLContext(for: host)
            let sslHandler = NIOSSLServerHandler(context: sslContext)
            let handshakeHandler = MITMClientHandshakeHandler(
                host: host,
                port: port,
                clientApp: clientApp,
                store: context.store,
                isRecording: { [context] in context.isRecording }
            )
            let newHandler = ProxyConnectionHandler(
                context: context,
                mitm: MITMContext(host: host, port: port, clientApp: clientApp)
            )
            let decoder = ByteToMessageHandler(HTTPRequestDecoder(leftOverBytesStrategy: .forwardBytes))
            var encoderConfiguration = HTTPResponseEncoder.Configuration()
            encoderConfiguration.automaticallySetFramingHeaders = false
            let encoder = HTTPResponseEncoder(configuration: encoderConfiguration)

            let sync = channel.pipeline.syncOperations
            _ = sync.removeHandler(name: "httpEncoder")
            _ = sync.removeHandler(name: "httpDecoder")
            _ = sync.removeHandler(name: "proxyHandler")
            try sync.addHandler(sslHandler, name: "sslHandler", position: .first)
            try sync.addHandler(handshakeHandler, name: "mitmHandshake")
            try sync.addHandler(decoder, name: "httpDecoder")
            try sync.addHandler(encoder, name: "httpEncoder")
            try sync.addHandler(newHandler, name: "proxyHandler")
        } catch {
            recordMITMFailure(host: host, port: port, clientApp: clientApp, error: error)
            channel.close(promise: nil)
        }
    }

    /// Records a failed decryption setup as a failed flow.
    /// - Parameters:
    ///   - host: Host the client believes it is talking to.
    ///   - port: Port the client believes it is talking to.
    ///   - clientApp: Name of the app that opened the connection.
    ///   - error: The error that prevented decryption.
    private func recordMITMFailure(host: String, port: Int, clientApp: String, error: Error) {
        guard context.isRecording else { return }
        let message = "Could not decrypt HTTPS for \(host):\(port): \(error.localizedDescription)"
        let request = RecordedRequest(
            method: "CONNECT",
            url: "https://\(host):\(port)",
            protocolVersion: "HTTP/1.1",
            headers: []
        )
        let connection = ConnectionInfo(remoteHost: host, remotePort: port)
        let start = Date()
        let id = context.store.beginFlow(
            request: request,
            clientApp: clientApp,
            transport: .httpsDecrypted,
            timing: FlowTiming(start: start),
            connection: connection
        )
        context.store.failFlow(
            id: id,
            error: message,
            timing: FlowTiming(start: start, end: Date()),
            connection: connection,
            bytesSent: 0,
            bytesReceived: 0
        )
    }

    // MARK: - Client app

    /// Looks up the client app from the resolver cache.
    /// - Parameter channel: Channel connected to the client.
    /// - Returns: The cached app name, or `"Unknown"` with a flag indicating resolution is still needed.
    private func resolveClientApp(channel: Channel) -> (name: String, needsResolution: Bool) {
        guard let localPort = channel.remoteAddress?.port, localPort > 0, localPort <= 65535 else {
            return ("Unknown", false)
        }
        let remotePort = context.port
        if let info = context.resolver.cachedApp(
            localPort: UInt16(localPort),
            remotePort: UInt16(truncatingIfNeeded: remotePort)
        ) {
            return (info.name, false)
        }
        return ("Unknown", true)
    }

    /// Resolves the client app name for a CONNECT tunnel from the client's local port.
    /// - Parameters:
    ///   - channel: Client channel whose remote address identifies the connection.
    ///   - completion: Called with the app name, or `"Unknown"` when it cannot be resolved.
    private func resolveAppForConnect(channel: Channel, completion: @escaping @Sendable (String) -> Void) {
        guard let localPort = channel.remoteAddress?.port, localPort > 0, localPort <= 65535 else {
            completion("Unknown")
            return
        }
        let remotePort = context.port
        context.resolver.resolve(
            localPort: UInt16(localPort),
            remotePort: UInt16(truncatingIfNeeded: remotePort)
        ) { info in
            completion(info?.name ?? "Unknown")
        }
    }

    /// Resolves the client app name asynchronously and writes it onto the recorded flow.
    /// - Parameters:
    ///   - flowID: Identifier of the flow to update.
    ///   - channel: Client channel whose remote address identifies the connection.
    private func scheduleAppResolution(flowID: Int, channel: Channel) {
        guard let localPort = channel.remoteAddress?.port, localPort > 0, localPort <= 65535 else { return }
        let remotePort = context.port
        let store = context.store
        context.resolver.resolve(
            localPort: UInt16(localPort),
            remotePort: UInt16(truncatingIfNeeded: remotePort)
        ) { info in
            guard let info else { return }
            store.updateFlow(id: flowID) { flow in
                flow.clientApp = info.name
            }
        }
    }

    // MARK: - Rejected requests

    /// Records a flow for a request that was rejected before reaching the server.
    /// - Parameters:
    ///   - head: Request head that was rejected.
    ///   - target: Parsed request target.
    ///   - startDate: When the request was received.
    ///   - message: Reason shown in the recorded response.
    ///   - channel: Client channel the error response is written to.
    private func recordRejectedRequest(head: HTTPRequestHead, target: RequestTarget, startDate: Date, message: String, channel: Channel) {
        guard context.isRecording else { return }
        let headers = HTTPUtilities.headerFields(from: head.headers)
        let request = RecordedRequest(
            method: head.method.rawValue,
            url: target.absoluteURL,
            protocolVersion: HTTPUtilities.versionString(head.version),
            headers: headers,
            queryItems: HTTPUtilities.queryItems(from: target.originForm),
            cookies: Cookie.requestCookies(from: headers)
        )
        let app = resolveClientApp(channel: channel)
        let connection = ConnectionInfo(remoteHost: target.host, remotePort: target.port)
        let id = context.store.beginFlow(
            request: request,
            clientApp: app.name,
            transport: mitm == nil ? .http : .httpsDecrypted,
            timing: FlowTiming(start: startDate),
            connection: connection
        )
        context.store.failFlow(
            id: id,
            error: message,
            timing: FlowTiming(start: startDate, end: Date()),
            connection: connection,
            bytesSent: 0,
            bytesReceived: 0
        )
    }

    /// Records a flow for a CONNECT request that was rejected.
    /// - Parameters:
    ///   - head: CONNECT request head that was rejected.
    ///   - host: Target host from the request.
    ///   - port: Target port from the request.
    ///   - startDate: When the request was received.
    ///   - message: Reason shown in the recorded response.
    ///   - channel: Client channel the error response is written to.
    private func recordRejectedConnect(head: HTTPRequestHead, host: String, port: Int, startDate: Date, message: String, channel: Channel) {
        guard context.isRecording else { return }
        let headers = HTTPUtilities.headerFields(from: head.headers)
        let request = RecordedRequest(
            method: "CONNECT",
            url: "https://\(host):\(port)",
            protocolVersion: HTTPUtilities.versionString(head.version),
            headers: headers
        )
        let app = resolveClientApp(channel: channel)
        let connection = ConnectionInfo(remoteHost: host, remotePort: port)
        let id = context.store.beginFlow(
            request: request,
            clientApp: app.name,
            transport: .httpsTunnelled,
            timing: FlowTiming(start: startDate),
            connection: connection
        )
        context.store.failFlow(
            id: id,
            error: message,
            timing: FlowTiming(start: startDate, end: Date()),
            connection: connection,
            bytesSent: 0,
            bytesReceived: 0
        )
    }

    // MARK: - Relay switching

    /// Clears the active exchange reference once it finishes.
    /// - Parameter exchange: The exchange that finished.
    func exchangeFinished(_ exchange: RequestExchange) {
        if self.exchange === exchange {
            self.exchange = nil
        }
    }

    /// Clears the active tunnel reference once it finishes.
    /// - Parameter tunnel: The tunnel that finished.
    func tunnelFinished(_ tunnel: ConnectTunnel) {
        if self.tunnel === tunnel {
            self.tunnel = nil
        }
    }

    /// Switches both sides of a CONNECT tunnel to raw byte relaying.
    /// - Parameters:
    ///   - upstream: Channel connected to the destination server.
    ///   - stats: Shared byte counters for the tunnel.
    ///   - onClose: Called once when either side closes.
    func beginTunnelRelay(upstream: Channel, stats: RelayStats, onClose: @escaping @Sendable () -> Void) {
        guard let client = clientChannel else { return }
        let clientRelay = RawRelayHandler(peer: upstream, stats: stats, isClientSide: true, onClose: onClose)
        let upstreamRelay = RawRelayHandler(peer: client, stats: stats, isClientSide: false, onClose: onClose)
        do {
            let clientSync = client.pipeline.syncOperations
            let upstreamSync = upstream.pipeline.syncOperations
            try clientSync.addHandler(clientRelay, name: "rawRelay")
            try upstreamSync.addHandler(upstreamRelay, name: "rawRelay")
            _ = clientSync.removeHandler(name: "httpEncoder")
            _ = clientSync.removeHandler(name: "httpDecoder")
            _ = clientSync.removeHandler(name: "proxyHandler")
        } catch {
            client.close(promise: nil)
            upstream.close(promise: nil)
        }
    }

    /// Switches both sides of an upgraded connection to raw byte relaying.
    /// - Parameters:
    ///   - upstream: Channel connected to the destination server.
    ///   - stats: Shared byte counters for the relay.
    ///   - onClose: Called once when either side closes.
    func beginUpgradeRelay(upstream: Channel, stats: RelayStats, onClose: @escaping @Sendable () -> Void) {
        guard let client = clientChannel else { return }
        let clientRelay = RawRelayHandler(peer: upstream, stats: stats, isClientSide: true, onClose: onClose)
        let upstreamRelay = RawRelayHandler(peer: client, stats: stats, isClientSide: false, onClose: onClose)
        do {
            let clientSync = client.pipeline.syncOperations
            let upstreamSync = upstream.pipeline.syncOperations
            try clientSync.addHandler(clientRelay, name: "rawRelay")
            try upstreamSync.addHandler(upstreamRelay, name: "rawRelay")
            _ = clientSync.removeHandler(name: "httpEncoder")
            _ = upstreamSync.removeHandler(name: "upstreamEncoder")
            _ = clientSync.removeHandler(name: "httpDecoder")
            _ = upstreamSync.removeHandler(name: "upstreamDecoder")
            _ = clientSync.removeHandler(name: "proxyHandler")
            _ = upstreamSync.removeHandler(name: "upstreamHandler")
        } catch {
            client.close(promise: nil)
            upstream.close(promise: nil)
        }
    }

    // MARK: - Errors

    /// Writes a plain-text error response to a client channel.
    /// - Parameters:
    ///   - status: HTTP status of the error response.
    ///   - message: Body text describing the error.
    ///   - channel: Channel to write the response to.
    ///   - keepAlive: Whether the connection stays open after the response.
    private func sendError(status: HTTPResponseStatus, message: String, on channel: Channel, keepAlive: Bool) {
        let (head, body) = HTTPUtilities.errorResponse(status: status, message: message, keepAlive: keepAlive)
        channel.write(HTTPServerResponsePart.head(head), promise: nil)
        channel.write(HTTPServerResponsePart.body(.byteBuffer(body)), promise: nil)
        channel.writeAndFlush(HTTPServerResponsePart.end(nil)).whenComplete { _ in
            if !keepAlive {
                channel.close(promise: nil)
            }
        }
    }
}
