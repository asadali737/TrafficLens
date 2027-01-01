//
//  RequestExchange.swift
//  ProxyCore
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import NIOCore
import NIOPosix
import NIOHTTP1
import NIOSSL
import X509
import FlowStore

/// One plain HTTP request/response exchange. All methods run on the client
/// channel's event loop; the upstream channel is created on the same loop.
final class RequestExchange: @unchecked Sendable {
    /// Identifier of the flow recording this exchange, or `nil` when not recording.
    let flowID: Int?
    /// Shared proxy services and configuration.
    let context: ProxyContext
    /// Channel connected to the client.
    let clientChannel: Channel
    /// Head of the request received from the client.
    let requestHead: HTTPRequestHead
    /// Destination parsed from the request.
    let target: RequestTarget
    /// Time the request head was received.
    let startDate: Date
    /// Whether the request asks to upgrade the connection (for example WebSocket).
    let isUpgrade: Bool
    /// Whether the request uses the `HEAD` method.
    let isHeadRequest: Bool
    /// Map Local rule that answers the request instead of the server, if any.
    let mapLocalOverride: MapLocalOverride?

    /// Owning connection handler, notified when the exchange finishes.
    private weak var handler: ProxyConnectionHandler?
    /// Event loop shared by the client and upstream channels.
    private let eventLoop: EventLoop
    /// Accumulates the request body for recording.
    private let requestAccumulator: BodyAccumulator
    /// Accumulates the response body for recording.
    private let responseAccumulator: BodyAccumulator

    /// Channel connected to the upstream server, once established.
    private var upstreamChannel: Channel?
    /// Whether the upstream connection is ready to receive request parts.
    private var upstreamConnected = false
    /// Request parts buffered until the upstream connection is ready.
    private var pendingRequestParts: [HTTPClientRequestPart] = []
    /// Head of the final response received from the server.
    private var responseHead: HTTPResponseHead?
    /// Whether the response head has been forwarded to the client.
    private var responseStarted = false
    /// Whether the exchange has finished and recorded its outcome.
    private var completed = false
    /// Whether the client connection must be closed after the response ends.
    private var closeClientAfterResponse = false
    /// Whether the pipeline has been switched to a raw relay for an upgrade.
    private var upgradeSwitched = false

    /// Time spent resolving DNS, in seconds.
    private var dnsDuration: TimeInterval?
    /// Time spent connecting to the server, in seconds.
    private var connectDuration: TimeInterval?
    /// Time spent on the TLS handshake, in seconds.
    private var tlsDuration: TimeInterval?
    /// Time from the request start to the first response byte, in seconds.
    private var firstByteTime: TimeInterval?
    /// Number of request bytes sent to the server.
    private var bytesSent = 0
    /// Number of response bytes received from the server.
    private var bytesReceived = 0
    /// Connection details collected for the flow.
    private var connectionInfo: ConnectionInfo
    /// Storage holding the recorded request body.
    private var requestBodyStorage: BodyStorage?
    /// Size of the recorded request body in bytes.
    private var requestBodySize = 0
    /// Storage holding the recorded response body.
    private var responseBodyStorage: BodyStorage?
    /// Size of the recorded response body in bytes.
    private var responseBodySize = 0

    /// Time the DNS lookup started.
    private var dnsStartDate: Date?
    /// Time the upstream connection attempt started.
    private var connectStartDate: Date?
    /// Time the TLS handshake started.
    private var tlsStartDate: Date?
    /// Error from the most recent failed connection attempt.
    private var lastConnectError: Error?

    /// Whether the target scheme requires TLS to the server.
    private var isTLS: Bool { target.scheme == "https" }

    /// Creates an exchange for a single request.
    /// - Parameters:
    ///   - context: Shared proxy services and configuration.
    ///   - flowID: Identifier of the flow to record, or `nil` when not recording.
    ///   - clientChannel: Channel connected to the client.
    ///   - requestHead: Head of the request received from the client.
    ///   - target: Destination parsed from the request.
    ///   - startDate: Time the request head was received.
    ///   - isUpgrade: Whether the request asks to upgrade the connection.
    ///   - isHeadRequest: Whether the request uses the `HEAD` method.
    ///   - mapLocalOverride: Map Local rule that answers the request, if any.
    ///   - handler: Owning connection handler.
    init(
        context: ProxyContext,
        flowID: Int?,
        clientChannel: Channel,
        requestHead: HTTPRequestHead,
        target: RequestTarget,
        startDate: Date,
        isUpgrade: Bool,
        isHeadRequest: Bool,
        mapLocalOverride: MapLocalOverride? = nil,
        handler: ProxyConnectionHandler
    ) {
        self.context = context
        self.flowID = flowID
        self.clientChannel = clientChannel
        self.requestHead = requestHead
        self.target = target
        self.startDate = startDate
        self.isUpgrade = isUpgrade
        self.isHeadRequest = isHeadRequest
        self.mapLocalOverride = mapLocalOverride
        self.handler = handler
        self.eventLoop = clientChannel.eventLoop
        self.requestAccumulator = BodyAccumulator(
            tempDirectory: context.store.temporaryDirectory,
            threshold: context.store.bodyMemoryThreshold
        )
        self.responseAccumulator = BodyAccumulator(
            tempDirectory: context.store.temporaryDirectory,
            threshold: context.store.bodyMemoryThreshold
        )
        self.connectionInfo = ConnectionInfo(remoteHost: target.host, remotePort: target.port)
    }

    // MARK: - Start

    /// Begins the exchange by resolving the target host and connecting upstream.
    func start() {
        // A Map Local rule answers the request itself; the server is never contacted.
        if mapLocalOverride != nil { return }
        dnsStartDate = Date()
        let host = target.host
        let port = target.port
        context.threadPool.runIfActive(eventLoop: eventLoop) {
            try DNSResolver.resolve(host: host, port: port)
        }.whenComplete { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let error):
                let proxyError = (error as? ProxyError) ?? .dnsFailure(host: host, detail: error.localizedDescription)
                self.failBeforeResponse(proxyError)
            case .success(let addresses):
                self.dnsDuration = Date().timeIntervalSince(self.dnsStartDate ?? Date())
                self.connect(addresses: addresses, index: 0)
            }
        }
    }

    /// Connects to the resolved addresses in order, falling back to the next on failure.
    /// - Parameters:
    ///   - addresses: Resolved addresses to try.
    ///   - index: Index of the address to attempt.
    private func connect(addresses: [SocketAddress], index: Int) {
        guard index < addresses.count else {
            let error = lastConnectError.map { ProxyError.mapConnectError($0, host: target.host, port: target.port) }
                ?? ProxyError.connectionFailed(host: target.host, port: target.port, detail: "No addresses to connect to")
            failBeforeResponse(error)
            return
        }
        let address = addresses[index]
        if connectStartDate == nil {
            connectStartDate = Date()
        }
        let bootstrap = ClientBootstrap(group: eventLoop)
            .connectTimeout(context.configuration.connectTimeout)
            .channelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
            .channelInitializer { [weak self] channel in
                guard let self else {
                    return channel.eventLoop.makeFailedFuture(ProxyError.stopped)
                }
                let responseHandler = UpstreamResponseHandler(exchange: self)
                do {
                    let sync = channel.pipeline.syncOperations
                    if self.isTLS {
                        let sslContext = try self.context.clientSSLContext()
                        let sslHandler = try NIOSSLClientHandler(context: sslContext, serverHostname: self.target.host)
                        try sync.addHandler(sslHandler, name: "upstreamSSL")
                        let handshakeHandler = TLSHandshakeHandler(
                            onComplete: { [weak self] version, peer in
                                self?.tlsHandshakeCompleted(version: version, peerCertificate: peer)
                            },
                            onFailure: { [weak self] error in
                                self?.tlsHandshakeFailed(error)
                            }
                        )
                        try sync.addHandler(handshakeHandler, name: "upstreamTLSHandshake")
                    }
                    try sync.addHandler(HTTPRequestEncoder(), name: "upstreamEncoder")
                    try sync.addHandler(
                        ByteToMessageHandler(HTTPResponseDecoder(leftOverBytesStrategy: .forwardBytes, informationalResponseStrategy: .forward)),
                        name: "upstreamDecoder"
                    )
                    try sync.addHandler(responseHandler, name: "upstreamHandler")
                    return channel.eventLoop.makeSucceededVoidFuture()
                } catch {
                    return channel.eventLoop.makeFailedFuture(error)
                }
            }
        bootstrap.connect(to: address).whenComplete { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let channel):
                self.connectDuration = Date().timeIntervalSince(self.connectStartDate ?? Date())
                if self.isTLS {
                    self.tlsStartDate = Date()
                }
                self.upstreamChannel = channel
                self.upstreamConnected = true
                self.connectionInfo.remoteIP = address.ipAddress
                self.connectionInfo.remotePort = address.port ?? self.target.port
                self.sendRequestHeadAndPendingParts()
            case .failure(let error):
                self.lastConnectError = error
                self.connect(addresses: addresses, index: index + 1)
            }
        }
    }

    /// Writes the forwarded request head and any buffered body parts upstream.
    private func sendRequestHeadAndPendingParts() {
        guard let channel = upstreamChannel else { return }
        let headers = HTTPUtilities.forwardedRequestHeaders(requestHead.headers, isUpgrade: isUpgrade)
        let head = HTTPRequestHead(version: requestHead.version, method: requestHead.method, uri: target.originForm, headers: headers)
        bytesSent = HTTPUtilities.requestHeadSize(
            method: requestHead.method.rawValue,
            target: target.originForm,
            version: HTTPUtilities.versionString(requestHead.version),
            headers: headers
        )
        channel.write(HTTPClientRequestPart.head(head), promise: nil)
        for part in pendingRequestParts {
            channel.write(part, promise: nil)
        }
        pendingRequestParts.removeAll()
        channel.flush()
    }

    // MARK: - Request body

    /// Records a request body chunk and forwards it upstream when connected.
    /// - Parameter buffer: The body bytes received from the client.
    func receiveRequestBody(_ buffer: ByteBuffer) {
        guard !completed else { return }
        let data = Data(buffer.readableBytesView)
        requestAccumulator.append(data)
        if mapLocalOverride != nil { return }
        bytesSent += data.count
        let part = HTTPClientRequestPart.body(.byteBuffer(buffer))
        if upstreamConnected, let channel = upstreamChannel {
            channel.writeAndFlush(part, promise: nil)
        } else {
            pendingRequestParts.append(part)
        }
    }

    /// Finishes the request body and either answers it with Map Local or forwards the end upstream.
    /// - Parameter trailers: Trailing headers sent after the body, if any.
    func receiveRequestEnd(_ trailers: HTTPHeaders?) {
        guard !completed else { return }
        if mapLocalOverride != nil {
            finishRequestBody()
            sendMapLocalResponse()
            return
        }
        let part = HTTPClientRequestPart.end(trailers)
        if upstreamConnected, let channel = upstreamChannel {
            channel.writeAndFlush(part, promise: nil)
        } else {
            pendingRequestParts.append(part)
        }
        finishRequestBody()
    }

    /// Stores the accumulated request body on the recorded flow.
    private func finishRequestBody() {
        requestBodyStorage = requestAccumulator.finish()
        requestBodySize = requestBodyStorage?.size ?? 0
        guard let flowID else { return }
        let storage = requestBodyStorage
        let size = requestBodySize
        context.store.updateFlow(id: flowID) { flow in
            flow.request.body = storage
            flow.request.bodySize = size
        }
    }

    // MARK: - Map Local

    /// Answers the request with the Map Local override, honouring its configured delay.
    private func sendMapLocalResponse() {
        guard let override = mapLocalOverride, !completed else { return }
        let delay = max(0, override.delayMilliseconds)
        if delay > 0 {
            eventLoop.scheduleTask(in: .milliseconds(Int64(delay))) { [weak self] in
                self?.writeMapLocalResponse(override)
            }
        } else {
            writeMapLocalResponse(override)
        }
    }

    /// Writes the Map Local response to the client and records the completed flow.
    /// - Parameter override: The Map Local rule supplying the response.
    private func writeMapLocalResponse(_ override: MapLocalOverride) {
        guard !completed else { return }
        completed = true
        let status = HTTPResponseStatus(statusCode: override.status, reasonPhrase: override.reason)
        var headers = HTTPHeaders()
        for header in override.headers {
            headers.add(name: header.name, value: header.value)
        }
        let clientWantsClose = requestHead.headers["connection"].contains { $0.lowercased().contains("close") }
        if clientWantsClose {
            headers.replaceOrAdd(name: "Connection", value: "close")
        }
        let head = HTTPResponseHead(version: .http1_1, status: status, headers: headers)
        let body = override.body
        let headSize = HTTPUtilities.responseHeadSize(
            version: "HTTP/1.1",
            status: override.status,
            reason: override.reason,
            headers: headers
        )
        let firstByte = Date().timeIntervalSince(startDate)
        clientChannel.write(HTTPServerResponsePart.head(head), promise: nil)
        if !isHeadRequest && !body.isEmpty {
            clientChannel.write(HTTPServerResponsePart.body(.byteBuffer(ByteBuffer(bytes: body))), promise: nil)
        }
        clientChannel.writeAndFlush(HTTPServerResponsePart.end(nil)).whenComplete { [weak self] _ in
            guard let self, clientWantsClose else { return }
            self.clientChannel.close(promise: nil)
        }
        let endDate = Date()
        let timing = FlowTiming(start: startDate, firstByte: firstByte, end: endDate)
        if let flowID {
            let headerFields = HTTPUtilities.headerFields(from: headers)
            let response = RecordedResponse(
                status: override.status,
                reason: override.reason,
                protocolVersion: "HTTP/1.1",
                headers: headerFields,
                cookies: Cookie.setCookies(from: headerFields),
                body: body.isEmpty ? nil : .inline(body),
                bodySize: body.count
            )
            context.store.completeFlow(
                id: flowID,
                response: response,
                timing: timing,
                connection: connectionInfo,
                bytesSent: 0,
                bytesReceived: headSize + body.count
            )
            context.store.updateFlow(id: flowID) { flow in
                flow.appliedRule = override.ruleName
                if let error = override.errorMessage {
                    flow.error = error
                    flow.state = .failed
                }
            }
        }
        responseAccumulator.discard()
        handler?.exchangeFinished(self)
    }

    // MARK: - Response

    /// Handles the response head from the server, forwarding informational
    /// responses and starting the final response.
    /// - Parameter head: The response head received from the server.
    func upstreamResponseHead(_ head: HTTPResponseHead) {
        guard !completed else { return }
        let statusCode = Int(head.status.code)

        // 100 Continue and other non-final informational responses are forwarded
        // and the real response head follows.
        if (100..<200).contains(statusCode) && statusCode != 101 {
            if firstByteTime == nil {
                firstByteTime = Date().timeIntervalSince(startDate)
            }
            clientChannel.writeAndFlush(HTTPServerResponsePart.head(head), promise: nil)
            return
        }

        if statusCode == 101 && isUpgrade {
            handleUpgrade(head)
            return
        }

        responseHead = head
        if firstByteTime == nil {
            firstByteTime = Date().timeIntervalSince(startDate)
        }
        responseStarted = true
        bytesReceived += HTTPUtilities.responseHeadSize(
            version: HTTPUtilities.versionString(head.version),
            status: statusCode,
            reason: head.status.reasonPhrase,
            headers: head.headers
        )

        let closeDelimited = HTTPUtilities.statusAllowsBody(statusCode)
            && !HTTPUtilities.hasContentLength(head.headers)
            && !HTTPUtilities.isChunked(head.headers)
            && !isHeadRequest
        closeClientAfterResponse = closeDelimited

        var forwarded = head
        forwarded.headers = HTTPUtilities.forwardedResponseHeaders(head.headers, closeDelimited: closeDelimited)
        clientChannel.writeAndFlush(HTTPServerResponsePart.head(forwarded), promise: nil)

        if isHeadRequest {
            clientChannel.writeAndFlush(HTTPServerResponsePart.end(nil), promise: nil)
            complete(responseBody: nil)
            closeUpstream()
        }
    }

    /// Records a response body chunk and forwards it to the client.
    /// - Parameter buffer: The body bytes received from the server.
    func upstreamResponseBody(_ buffer: ByteBuffer) {
        if upgradeSwitched { return }
        guard !completed else { return }
        let data = Data(buffer.readableBytesView)
        responseAccumulator.append(data)
        bytesReceived += data.count
        clientChannel.writeAndFlush(HTTPServerResponsePart.body(.byteBuffer(buffer)), promise: nil)
    }

    /// Ends the response, completes the flow, and closes the upstream connection.
    /// - Parameter trailers: Trailing headers sent after the body, if any.
    func upstreamResponseEnd(_ trailers: HTTPHeaders?) {
        if upgradeSwitched { return }
        guard !completed else { return }
        let closeClient = closeClientAfterResponse
        clientChannel.writeAndFlush(HTTPServerResponsePart.end(trailers)).whenComplete { [weak self] _ in
            guard let self, closeClient else { return }
            self.clientChannel.close(promise: nil)
        }
        complete(responseBody: responseAccumulator.finish())
        closeUpstream()
    }

    /// Marks the exchange complete and records the response and timings on the flow.
    /// - Parameter responseBody: Storage holding the response body, if any.
    private func complete(responseBody: BodyStorage?) {
        guard !completed else { return }
        completed = true
        responseBodyStorage = responseBody
        responseBodySize = responseBody?.size ?? 0
        let endDate = Date()
        let timing = FlowTiming(
            start: startDate,
            dns: dnsDuration,
            connect: connectDuration,
            tls: tlsDuration,
            firstByte: firstByteTime,
            end: endDate
        )
        if let flowID, let head = responseHead {
            let headers = HTTPUtilities.headerFields(from: head.headers)
            let response = RecordedResponse(
                status: Int(head.status.code),
                reason: head.status.reasonPhrase,
                protocolVersion: HTTPUtilities.versionString(head.version),
                headers: headers,
                cookies: Cookie.setCookies(from: headers),
                body: responseBody,
                bodySize: responseBodySize
            )
            context.store.completeFlow(
                id: flowID,
                response: response,
                timing: timing,
                connection: connectionInfo,
                bytesSent: bytesSent,
                bytesReceived: bytesReceived
            )
        }
        handler?.exchangeFinished(self)
    }

    // MARK: - WebSocket upgrade

    /// Forwards a `101 Switching Protocols` response and switches both pipelines to a raw relay.
    /// - Parameter head: The upgrade response head received from the server.
    private func handleUpgrade(_ head: HTTPResponseHead) {
        guard !upgradeSwitched, let upstream = upstreamChannel else { return }
        upgradeSwitched = true
        responseHead = head
        if firstByteTime == nil {
            firstByteTime = Date().timeIntervalSince(startDate)
        }
        responseStarted = true
        bytesReceived += HTTPUtilities.responseHeadSize(
            version: HTTPUtilities.versionString(head.version),
            status: Int(head.status.code),
            reason: head.status.reasonPhrase,
            headers: head.headers
        )
        var forwarded = head
        forwarded.headers = HTTPUtilities.forwardedResponseHeaders(head.headers, closeDelimited: false)
        clientChannel.write(HTTPServerResponsePart.head(forwarded), promise: nil)
        clientChannel.writeAndFlush(HTTPServerResponsePart.end(nil)).whenComplete { [weak self] _ in
            guard let self else { return }
            // Let the response decoder finish delivering the 101 end part before
            // the HTTP handlers are removed from both pipelines.
            self.eventLoop.execute {
                self.complete(responseBody: nil)
                let flowID = self.flowID
                let store = self.context.store
                let stats = RelayStats()
                self.handler?.beginUpgradeRelay(upstream: upstream, stats: stats, onClose: {
                    guard let flowID else { return }
                    let endDate = Date()
                    let totals = stats.snapshot
                    store.updateFlow(id: flowID) { flow in
                        flow.timing.end = endDate
                        flow.bytesSent += totals.sent
                        flow.bytesReceived += totals.received
                    }
                })
            }
        }
    }

    // MARK: - TLS

    /// Records the negotiated TLS version and peer certificate details.
    /// - Parameters:
    ///   - version: Negotiated TLS version, if known.
    ///   - peerCertificate: Certificate presented by the server, if any.
    func tlsHandshakeCompleted(version: TLSVersion?, peerCertificate: NIOSSLCertificate?) {
        tlsDuration = Date().timeIntervalSince(tlsStartDate ?? connectStartDate ?? startDate)
        if let version {
            connectionInfo.tlsVersion = Self.tlsVersionString(version)
        }
        if let peerCertificate,
           let der = try? peerCertificate.toDERBytes(),
           let certificate = try? Certificate(derEncoded: der) {
            let subject = certificate.subject
                .flatMap { $0 }
                .first { $0.type == .RDNAttributeType.commonName }?
                .value.description ?? certificate.subject.description
            connectionInfo.certificateSubject = subject
            connectionInfo.certificateExpiry = certificate.notValidAfter
        }
    }

    /// Fails the exchange because the TLS handshake did not complete.
    /// - Parameter error: The handshake error.
    func tlsHandshakeFailed(_ error: Error) {
        failBeforeResponse(.tlsFailure(error.localizedDescription))
    }

    /// Returns a display name for a negotiated TLS version.
    /// - Parameter version: The negotiated TLS version.
    /// - Returns: A human-readable version string such as `TLS 1.3`.
    private static func tlsVersionString(_ version: TLSVersion) -> String {
        switch version {
        case .tlsv1: return "TLS 1.0"
        case .tlsv11: return "TLS 1.1"
        case .tlsv12: return "TLS 1.2"
        case .tlsv13: return "TLS 1.3"
        }
    }

    // MARK: - Failure

    /// Fails the exchange, classifying the error and recording it on the flow.
    /// - Parameter error: The error that ended the exchange.
    func fail(error: Error) {
        let proxyError: ProxyError
        if let existing = error as? ProxyError {
            proxyError = existing
        } else if error is NIOSSLError || error is BoringSSLError {
            proxyError = .tlsFailure(error.localizedDescription)
        } else {
            proxyError = ProxyError.mapConnectError(error, host: target.host, port: target.port)
        }
        if responseStarted {
            failAfterResponseStarted(proxyError)
        } else {
            failBeforeResponse(proxyError)
        }
    }

    /// Fails the exchange because the client closed its connection.
    func clientDisconnected() {
        guard !completed else { return }
        if responseStarted {
            failAfterResponseStarted(.clientDisconnected)
        } else {
            failBeforeResponse(.clientDisconnected)
        }
    }

    /// Fails the exchange because the server closed the connection before the response finished.
    func upstreamClosed() {
        if upgradeSwitched { return }
        guard !completed else { return }
        if responseStarted {
            failAfterResponseStarted(.upstreamClosed)
        } else {
            failBeforeResponse(.upstreamClosed)
        }
    }

    /// Fails the exchange before any response was sent, answering the client with an error page.
    /// - Parameter error: The proxy error to report.
    private func failBeforeResponse(_ error: ProxyError) {
        guard !completed else { return }
        completed = true
        let message = error.errorDescription ?? "\(error)"
        let status: HTTPResponseStatus
        switch error {
        case .connectionTimedOut:
            status = .gatewayTimeout
        default:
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
            tls: tlsDuration,
            firstByte: nil,
            end: endDate
        )
        if let flowID {
            context.store.failFlow(
                id: flowID,
                error: message,
                timing: timing,
                connection: connectionInfo,
                bytesSent: bytesSent,
                bytesReceived: bytesReceived
            )
        }
        requestAccumulator.discard()
        responseAccumulator.discard()
        closeUpstream()
        handler?.exchangeFinished(self)
    }

    /// Fails the exchange after the response head was sent, closing the client connection.
    /// - Parameter error: The proxy error to report.
    private func failAfterResponseStarted(_ error: ProxyError) {
        guard !completed else { return }
        completed = true
        let message = error.errorDescription ?? "\(error)"
        clientChannel.close(promise: nil)
        let endDate = Date()
        let timing = FlowTiming(
            start: startDate,
            dns: dnsDuration,
            connect: connectDuration,
            tls: tlsDuration,
            firstByte: firstByteTime,
            end: endDate
        )
        if let flowID {
            context.store.failFlow(
                id: flowID,
                error: message,
                timing: timing,
                connection: connectionInfo,
                bytesSent: bytesSent,
                bytesReceived: bytesReceived
            )
        }
        requestAccumulator.discard()
        responseAccumulator.discard()
        closeUpstream()
        handler?.exchangeFinished(self)
    }

    /// Closes the upstream connection and clears its state.
    private func closeUpstream() {
        upstreamChannel?.close(promise: nil)
        upstreamChannel = nil
        upstreamConnected = false
    }
}
