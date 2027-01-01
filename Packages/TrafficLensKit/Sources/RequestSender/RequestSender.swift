//
//  RequestSender.swift
//  RequestSender
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import NIOCore
import NIOPosix
import NIOHTTP1
import NIOSSL
import NIOTLS
import FlowStore
import ProxyCore
import os

/// The response a Map Local rule produced for a resent request.
public struct MapLocalResponse: Sendable {
    /// Name of the rule that produced the response.
    public var ruleName: String
    /// HTTP status code to return.
    public var status: Int
    /// HTTP reason phrase paired with `status`.
    public var reason: String
    /// Response headers, including a recalculated `Content-Length`.
    public var headers: [HeaderField]
    /// Response body bytes.
    public var body: Data
    /// Artificial delay applied before the response is recorded.
    public var delayMilliseconds: Int
    /// Set when the rule could not produce a response (missing file, blocked
    /// path). The flow is still recorded with the response but flagged failed.
    public var errorMessage: String?

    /// Creates a Map Local response.
    /// - Parameters:
    ///   - ruleName: Name of the rule that produced the response.
    ///   - status: HTTP status code to return.
    ///   - reason: HTTP reason phrase paired with `status`.
    ///   - headers: Response headers to send.
    ///   - body: Response body bytes.
    ///   - delayMilliseconds: Artificial delay applied before the response is recorded.
    ///   - errorMessage: Failure description when the rule could not serve a response.
    public init(
        ruleName: String,
        status: Int,
        reason: String,
        headers: [HeaderField],
        body: Data,
        delayMilliseconds: Int,
        errorMessage: String? = nil
    ) {
        self.ruleName = ruleName
        self.status = status
        self.reason = reason
        self.headers = headers
        self.body = body
        self.delayMilliseconds = delayMilliseconds
        self.errorMessage = errorMessage
    }
}

/// Sends a request through TrafficLens's own engine, never the system proxy.
/// Redirects are not followed. Each send creates a new flow marked Resent.
public final class RequestSender: @unchecked Sendable {
    /// Closure asked for a Map Local response before the request goes to the network.
    public typealias MapLocalHandler = @Sendable (RecordedRequest) -> MapLocalResponse?

    /// Store that receives the flow created for each send.
    private let store: FlowStore
    /// Event loop group used for outbound connections.
    private let group: MultiThreadedEventLoopGroup
    /// Thread pool used for blocking DNS resolution.
    private let threadPool: NIOThreadPool
    /// TLS context used for HTTPS requests, or `nil` when it could not be created.
    private let sslContext: NIOSSLContext?
    /// Maximum time allowed for connecting and for receiving a response.
    private let timeout: TimeAmount
    /// Optional handler that can answer a request locally instead of over the network.
    public var mapLocalHandler: MapLocalHandler?

    /// Creates a sender backed by the given flow store.
    /// - Parameters:
    ///   - store: Store that receives the flow created for each send.
    ///   - trustRoots: Roots used to verify server certificates; defaults to the system roots.
    ///   - timeout: Maximum time allowed for connecting and for receiving a response.
    public init(store: FlowStore, trustRoots: NIOSSLTrustRoots? = nil, timeout: TimeAmount = .seconds(30)) {
        self.store = store
        self.group = MultiThreadedEventLoopGroup(numberOfThreads: 2)
        self.threadPool = NIOThreadPool(numberOfThreads: 1)
        self.threadPool.start()
        self.timeout = timeout
        var configuration = TLSConfiguration.makeClientConfiguration()
        configuration.certificateVerification = .fullVerification
        configuration.trustRoots = trustRoots ?? .default
        configuration.applicationProtocols = ["http/1.1"]
        self.sslContext = try? NIOSSLContext(configuration: configuration)
    }

    /// Shuts down the event loop group and thread pool.
    deinit {
        group.shutdownGracefully(queue: .global()) { _ in }
        threadPool.shutdownGracefully { _ in }
    }

    /// Validates the draft, then sends it either through the Map Local handler or
    /// over the network, recording the result as a new flow.
    /// - Parameter draft: The request to send.
    /// - Returns: The completed or failed flow that was recorded.
    /// - Throws: `RequestValidationError` when the draft is invalid.
    public func send(_ draft: RequestDraft) async throws -> Flow {
        try RequestValidator.validate(draft)
        let prepared = try PreparedRequest(draft: draft)
        if let mapLocalHandler, let local = mapLocalHandler(prepared.recordedRequest) {
            return await sendMapLocal(local, prepared: prepared, draft: draft)
        }
        return await sendOverNetwork(prepared, draft: draft)
    }

    // MARK: - Network

    /// Resolves the host, tries each address in turn and records the outcome.
    /// - Parameters:
    ///   - prepared: The validated request ready to be written to the wire.
    ///   - draft: The original draft, used for the repeated flow's origin.
    /// - Returns: The completed or failed flow that was recorded.
    private func sendOverNetwork(_ prepared: PreparedRequest, draft: RequestDraft) async -> Flow {
        let startDate = Date()
        let transport: FlowTransport = prepared.scheme == "https" ? .httpsDirect : .http
        let flowID = store.beginFlow(
            request: prepared.recordedRequest,
            clientApp: "TrafficLens",
            transport: transport,
            timing: FlowTiming(start: startDate),
            connection: ConnectionInfo(remoteHost: prepared.host, remotePort: prepared.port),
            isResent: true,
            originalFlowID: draft.originalFlowID
        )

        let dnsStart = Date()
        let addresses: [SocketAddress]
        do {
            addresses = try await threadPool.runIfActive {
                try DNSResolver.resolve(host: prepared.host, port: prepared.port)
            }
        } catch {
            let message = (error as? ProxyError)?.errorDescription ?? error.localizedDescription
            store.failFlow(
                id: flowID,
                error: message,
                timing: FlowTiming(start: startDate, end: Date()),
                connection: ConnectionInfo(remoteHost: prepared.host, remotePort: prepared.port),
                bytesSent: 0,
                bytesReceived: 0
            )
            return flowOrFallback(id: flowID, request: prepared.recordedRequest, error: message)
        }
        let dnsDuration = Date().timeIntervalSince(dnsStart)

        var lastError: Error?
        for address in addresses {
            let connectStart = Date()
            do {
                return try await performRequest(
                    address: address,
                    prepared: prepared,
                    flowID: flowID,
                    startDate: startDate,
                    dnsDuration: dnsDuration,
                    connectStart: connectStart
                )
            } catch {
                lastError = error
            }
        }

        let message: String
        if let lastError {
            message = ProxyError.mapConnectError(lastError, host: prepared.host, port: prepared.port).errorDescription
                ?? lastError.localizedDescription
        } else {
            message = "Could not connect to \(prepared.host):\(prepared.port)."
        }
        store.failFlow(
            id: flowID,
            error: message,
            timing: FlowTiming(start: startDate, dns: dnsDuration, end: Date()),
            connection: ConnectionInfo(remoteHost: prepared.host, remotePort: prepared.port),
            bytesSent: 0,
            bytesReceived: 0
        )
        return flowOrFallback(id: flowID, request: prepared.recordedRequest, error: message)
    }

    /// Connects to one address, writes the request and waits for the response.
    /// - Parameters:
    ///   - address: The resolved address to connect to.
    ///   - prepared: The validated request ready to be written to the wire.
    ///   - flowID: Identifier of the flow being recorded.
    ///   - startDate: Time the send began, used for timing measurements.
    ///   - dnsDuration: Time spent resolving the host.
    ///   - connectStart: Time the connection attempt began.
    /// - Returns: The completed or failed flow that was recorded.
    /// - Throws: Any connection, TLS or protocol error raised while sending.
    private func performRequest(
        address: SocketAddress,
        prepared: PreparedRequest,
        flowID: Int,
        startDate: Date,
        dnsDuration: TimeInterval,
        connectStart: Date
    ) async throws -> Flow {
        let eventLoop = group.next()
        let sslContext = prepared.scheme == "https" ? self.sslContext : nil
        let bootstrap = ClientBootstrap(group: eventLoop)
            .connectTimeout(timeout)
            .channelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
            .channelInitializer { channel in
                do {
                    let sync = channel.pipeline.syncOperations
                    if let sslContext {
                        let sslHandler = try NIOSSLClientHandler(context: sslContext, serverHostname: prepared.host)
                        try sync.addHandler(sslHandler, name: "ssl")
                    }
                    try sync.addHandler(HTTPRequestEncoder(), name: "encoder")
                    try sync.addHandler(
                        ByteToMessageHandler(HTTPResponseDecoder(leftOverBytesStrategy: .forwardBytes, informationalResponseStrategy: .forward)),
                        name: "decoder"
                    )
                    return channel.eventLoop.makeSucceededVoidFuture()
                } catch {
                    return channel.eventLoop.makeFailedFuture(error)
                }
            }

        let channel = try await bootstrap.connect(to: address).get()
        let connectDuration = Date().timeIntervalSince(connectStart)
        let promise = channel.eventLoop.makePromise(of: SenderResponse.self)
        let firstByte = OSAllocatedUnfairLock<TimeInterval?>(initialState: nil)
        let collector = SenderResponseCollector(promise: promise) {
            firstByte.withLock { value in
                if value == nil {
                    value = Date().timeIntervalSince(startDate)
                }
            }
        }
        try await channel.pipeline.addHandler(collector).get()
        let timeoutTask = channel.eventLoop.scheduleTask(in: timeout) {
            promise.fail(ProxyError.connectionTimedOut(host: prepared.host, port: prepared.port))
        }
        defer { timeoutTask.cancel() }

        var headers = HTTPHeaders()
        for header in prepared.headers {
            headers.add(name: header.name, value: header.value)
        }
        let head = HTTPRequestHead(
            version: .http1_1,
            method: HTTPMethod(rawValue: prepared.method),
            uri: prepared.originForm,
            headers: headers
        )
        channel.write(HTTPClientRequestPart.head(head), promise: nil)
        if let body = prepared.body, !body.isEmpty {
            channel.write(HTTPClientRequestPart.body(.byteBuffer(ByteBuffer(bytes: body))), promise: nil)
        }
        try await channel.writeAndFlush(HTTPClientRequestPart.end(nil)).get()

        let connection = ConnectionInfo(
            remoteHost: prepared.host,
            remoteIP: address.ipAddress,
            remotePort: address.port ?? prepared.port
        )
        let bytesSent = HTTPUtilities.requestHeadSize(
            method: prepared.method,
            target: prepared.originForm,
            version: "HTTP/1.1",
            headers: headers
        ) + (prepared.body?.count ?? 0)

        do {
            let response = try await promise.futureResult.get()
            let endDate = Date()
            let responseHeaders = response.head.headers.map { HeaderField(name: $0.name, value: $0.value) }
            let recordedResponse = RecordedResponse(
                status: Int(response.head.status.code),
                reason: response.head.status.reasonPhrase,
                protocolVersion: "HTTP/\(response.head.version.major).\(response.head.version.minor)",
                headers: responseHeaders,
                cookies: Cookie.setCookies(from: responseHeaders),
                body: response.body.isEmpty ? nil : .inline(response.body),
                bodySize: response.body.count
            )
            let bytesReceived = HTTPUtilities.responseHeadSize(
                version: "HTTP/1.1",
                status: Int(response.head.status.code),
                reason: response.head.status.reasonPhrase,
                headers: response.head.headers
            ) + response.body.count
            let timing = FlowTiming(
                start: startDate,
                dns: dnsDuration,
                connect: connectDuration,
                tls: nil,
                firstByte: firstByte.withLock { $0 },
                end: endDate
            )
            store.completeFlow(
                id: flowID,
                response: recordedResponse,
                timing: timing,
                connection: connection,
                bytesSent: bytesSent,
                bytesReceived: bytesReceived
            )
            try? await channel.close().get()
            return flowOrFallback(id: flowID, request: prepared.recordedRequest, error: "")
        } catch {
            let message = (error as? ProxyError)?.errorDescription ?? error.localizedDescription
            store.failFlow(
                id: flowID,
                error: message,
                timing: FlowTiming(
                    start: startDate,
                    dns: dnsDuration,
                    connect: connectDuration,
                    tls: nil,
                    firstByte: firstByte.withLock { $0 },
                    end: Date()
                ),
                connection: connection,
                bytesSent: bytesSent,
                bytesReceived: 0
            )
            try? await channel.close().get()
            return flowOrFallback(id: flowID, request: prepared.recordedRequest, error: message)
        }
    }

    // MARK: - Map Local

    /// Records a flow for a locally produced response, applying the rule's delay.
    /// - Parameters:
    ///   - local: The response produced by the Map Local rule.
    ///   - prepared: The validated request the response answers.
    ///   - draft: The original draft, used for the repeated flow's origin.
    /// - Returns: The completed or failed flow that was recorded.
    private func sendMapLocal(_ local: MapLocalResponse, prepared: PreparedRequest, draft: RequestDraft) async -> Flow {
        let startDate = Date()
        let transport: FlowTransport = prepared.scheme == "https" ? .httpsDirect : .http
        let flowID = store.beginFlow(
            request: prepared.recordedRequest,
            clientApp: "TrafficLens",
            transport: transport,
            timing: FlowTiming(start: startDate),
            connection: ConnectionInfo(remoteHost: prepared.host, remotePort: prepared.port),
            isResent: true,
            originalFlowID: draft.originalFlowID
        )
        if local.delayMilliseconds > 0 {
            try? await Task.sleep(for: .milliseconds(local.delayMilliseconds))
        }
        let response = RecordedResponse(
            status: local.status,
            reason: local.reason,
            protocolVersion: "HTTP/1.1",
            headers: local.headers,
            cookies: Cookie.setCookies(from: local.headers),
            body: local.body.isEmpty ? nil : .inline(local.body),
            bodySize: local.body.count
        )
        let endDate = Date()
        store.completeFlow(
            id: flowID,
            response: response,
            timing: FlowTiming(start: startDate, firstByte: 0, end: endDate),
            connection: ConnectionInfo(remoteHost: prepared.host, remotePort: prepared.port),
            bytesSent: 0,
            bytesReceived: local.body.count
        )
        store.updateFlow(id: flowID) { flow in
            flow.appliedRule = local.ruleName
            if let error = local.errorMessage {
                flow.error = error
                flow.state = .failed
            }
        }
        return flowOrFallback(id: flowID, request: prepared.recordedRequest, error: local.errorMessage ?? "")
    }

    /// Returns the flow for `flowID`, or a fallback failed flow when the store
    /// no longer holds it (e.g. after a concurrent clear).
    private func flowOrFallback(id flowID: Int, request: RecordedRequest, error: String) -> Flow {
        store.flow(id: flowID) ?? Flow(
            id: flowID, clientApp: "TrafficLens", state: .failed,
            error: error.isEmpty ? "The flow was removed before the response was recorded." : error,
            transport: .http, request: request,
            timing: FlowTiming(start: Date(), end: Date()),
            connection: ConnectionInfo(), bytesSent: 0, bytesReceived: 0
        )
    }
}

// MARK: - Prepared request

/// A validated draft split into the parts needed to write an HTTP/1.1 request.
struct PreparedRequest: Sendable {
    /// Uppercased HTTP method.
    let method: String
    /// The original URL from the draft.
    let url: String
    /// Lowercased URL scheme, either `http` or `https`.
    let scheme: String
    /// Host name or IP address from the URL.
    let host: String
    /// Explicit or default port for the scheme.
    let port: Int
    /// Path and query as sent on the request line.
    let originForm: String
    /// Headers to send, with hop-by-hop headers removed and `Host` and
    /// `Content-Length` recalculated.
    let headers: [HeaderField]
    /// Request body bytes, if any.
    let body: Data?
    /// The request as it is recorded in the flow store.
    let recordedRequest: RecordedRequest

    /// Parses a draft and prepares its headers for sending.
    /// - Parameter draft: The request to prepare.
    /// - Throws: `RequestValidationError` when the URL is not a valid HTTP or HTTPS URL.
    init(draft: RequestDraft) throws {
        guard let components = URLComponents(string: draft.url),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty else {
            throw RequestValidationError(field: .url, message: "Enter a valid http:// or https:// URL with a host.")
        }
        self.scheme = scheme
        self.host = host
        self.port = components.port ?? (scheme == "https" ? 443 : 80)
        var path = components.percentEncodedPath
        if path.isEmpty { path = "/" }
        if let query = components.percentEncodedQuery {
            path += "?" + query
        }
        self.originForm = path
        self.method = draft.method.uppercased()
        self.url = draft.url
        self.body = draft.body

        var connectionTokens = Set<String>()
        for header in draft.headers where header.name.caseInsensitiveCompare("Connection") == .orderedSame {
            for token in header.value.split(separator: ",") {
                connectionTokens.insert(token.trimmingCharacters(in: .whitespaces).lowercased())
            }
        }
        let dropped: Set<String> = [
            "host", "content-length", "transfer-encoding", "proxy-connection",
            "proxy-authorization", "proxy-authenticate", "keep-alive", "connection",
            "te", "trailer", "upgrade"
        ]
        var headers: [HeaderField] = []
        for header in draft.headers {
            let lower = header.name.lowercased()
            if dropped.contains(lower) || connectionTokens.contains(lower) {
                continue
            }
            headers.append(header)
        }

        let defaultPort = scheme == "https" ? 443 : 80
        let hostValue: String
        if host.contains(":") {
            hostValue = "[\(host)]" + (port == defaultPort ? "" : ":\(port)")
        } else {
            hostValue = host + (port == defaultPort ? "" : ":\(port)")
        }
        headers.insert(HeaderField(name: "Host", value: hostValue), at: 0)

        if let body {
            headers.append(HeaderField(name: "Content-Length", value: String(body.count)))
        } else if ["POST", "PUT", "PATCH"].contains(method) {
            headers.append(HeaderField(name: "Content-Length", value: "0"))
        }
        self.headers = headers

        self.recordedRequest = RecordedRequest(
            method: method,
            url: url,
            protocolVersion: "HTTP/1.1",
            headers: headers,
            queryItems: HTTPUtilities.queryItems(from: originForm),
            cookies: Cookie.requestCookies(from: headers),
            body: body.map { .inline($0) },
            bodySize: body?.count ?? 0
        )
    }
}

// MARK: - Response collector

/// A complete HTTP response received by the sender.
struct SenderResponse: Sendable {
    /// Response status line and headers.
    var head: HTTPResponseHead
    /// Response body bytes.
    var body: Data
}

/// Collects HTTP response parts from the channel and fulfils a promise once the
/// response ends or the connection closes.
final class SenderResponseCollector: ChannelInboundHandler, @unchecked Sendable {
    /// Inbound part type handled by this collector.
    typealias InboundIn = HTTPClientResponsePart

    /// Promise fulfilled with the assembled response.
    private let promise: EventLoopPromise<SenderResponse>
    /// Called once when the first non-informational response head arrives.
    private let onFirstByte: @Sendable () -> Void
    /// Response head received so far.
    private var head: HTTPResponseHead?
    /// Body bytes received so far.
    private var body = Data()
    /// Whether the promise has already been fulfilled.
    private var completed = false

    /// Creates a collector that fulfils the given promise.
    /// - Parameters:
    ///   - promise: Promise fulfilled with the assembled response.
    ///   - onFirstByte: Called once when the first non-informational response head arrives.
    init(promise: EventLoopPromise<SenderResponse>, onFirstByte: @escaping @Sendable () -> Void) {
        self.promise = promise
        self.onFirstByte = onFirstByte
    }

    /// Accumulates response parts, ignoring informational heads.
    /// - Parameters:
    ///   - context: The channel handler context.
    ///   - data: The inbound response part.
    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let part = unwrapInboundIn(data)
        switch part {
        case .head(let head):
            if head.status.code == 100 { return }
            if self.head == nil {
                onFirstByte()
            }
            self.head = head
        case .body(let buffer):
            body.append(Data(buffer.readableBytesView))
        case .end:
            finish()
        }
    }

    /// Finishes the response when the connection closes before the end part.
    /// - Parameter context: The channel handler context.
    func channelInactive(context: ChannelHandlerContext) {
        finish()
    }

    /// Fails the promise with the first error seen on the channel.
    /// - Parameters:
    ///   - context: The channel handler context.
    ///   - error: The error raised by the pipeline.
    func errorCaught(context: ChannelHandlerContext, error: Error) {
        guard !completed else { return }
        completed = true
        promise.fail(error)
    }

    /// Fulfils the promise with the collected response, if a head was received.
    private func finish() {
        guard !completed, let head else { return }
        completed = true
        promise.succeed(SenderResponse(head: head, body: body))
    }
}
