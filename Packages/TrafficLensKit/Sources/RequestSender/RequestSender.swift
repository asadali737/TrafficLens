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

public struct MapLocalResponse: Sendable {
    public var ruleName: String
    public var status: Int
    public var reason: String
    public var headers: [HeaderField]
    public var body: Data
    public var delayMilliseconds: Int
    /// Set when the rule could not produce a response (missing file, blocked
    /// path). The flow is still recorded with the response but flagged failed.
    public var errorMessage: String?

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
    public typealias MapLocalHandler = @Sendable (RecordedRequest) -> MapLocalResponse?

    private let store: FlowStore
    private let group: MultiThreadedEventLoopGroup
    private let threadPool: NIOThreadPool
    private let sslContext: NIOSSLContext?
    private let timeout: TimeAmount
    public var mapLocalHandler: MapLocalHandler?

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

    deinit {
        group.shutdownGracefully(queue: .global()) { _ in }
        threadPool.shutdownGracefully { _ in }
    }

    public func send(_ draft: RequestDraft) async throws -> Flow {
        try RequestValidator.validate(draft)
        let prepared = try PreparedRequest(draft: draft)
        if let mapLocalHandler, let local = mapLocalHandler(prepared.recordedRequest) {
            return await sendMapLocal(local, prepared: prepared, draft: draft)
        }
        return await sendOverNetwork(prepared, draft: draft)
    }

    // MARK: - Network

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
            return store.flow(id: flowID)!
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
        return store.flow(id: flowID)!
    }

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
            return store.flow(id: flowID)!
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
            return store.flow(id: flowID)!
        }
    }

    // MARK: - Map Local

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
        return store.flow(id: flowID)!
    }
}

// MARK: - Prepared request

struct PreparedRequest: Sendable {
    let method: String
    let url: String
    let scheme: String
    let host: String
    let port: Int
    let originForm: String
    let headers: [HeaderField]
    let body: Data?
    let recordedRequest: RecordedRequest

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

struct SenderResponse: Sendable {
    var head: HTTPResponseHead
    var body: Data
}

final class SenderResponseCollector: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = HTTPClientResponsePart

    private let promise: EventLoopPromise<SenderResponse>
    private let onFirstByte: @Sendable () -> Void
    private var head: HTTPResponseHead?
    private var body = Data()
    private var completed = false

    init(promise: EventLoopPromise<SenderResponse>, onFirstByte: @escaping @Sendable () -> Void) {
        self.promise = promise
        self.onFirstByte = onFirstByte
    }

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

    func channelInactive(context: ChannelHandlerContext) {
        finish()
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        guard !completed else { return }
        completed = true
        promise.fail(error)
    }

    private func finish() {
        guard !completed, let head else { return }
        completed = true
        promise.succeed(SenderResponse(head: head, body: body))
    }
}
