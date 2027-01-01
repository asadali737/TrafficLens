//
//  ProxyServer.swift
//  ProxyCore
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import NIOCore
import NIOPosix
import NIOHTTP1
import NIOSSL
import FlowStore
import CertificateKit
import os

public struct ProxyConfiguration: Sendable {
    /// Always loopback in version 1.
    public var host: String
    public var port: Int
    public var connectTimeout: TimeAmount
    public var bodyMemoryThreshold: Int
    public var isRecording: Bool
    /// When false, HTTPS CONNECT requests are tunnelled without decrypting so
    /// the root CA private key is not used until keychain access is granted.
    public var isDecryptionEnabled: Bool
    /// Overrides the trust roots used to verify upstream TLS servers. `nil` uses
    /// the system roots. Tests pass a temporary CA here.
    public var upstreamTrustRoots: NIOSSLTrustRoots?

    public init(
        host: String = "127.0.0.1",
        port: Int = 9090,
        connectTimeout: TimeAmount = .seconds(30),
        bodyMemoryThreshold: Int = 1_048_576,
        isRecording: Bool = true,
        isDecryptionEnabled: Bool = true,
        upstreamTrustRoots: NIOSSLTrustRoots? = nil
    ) {
        self.host = host
        self.port = port
        self.connectTimeout = connectTimeout
        self.bodyMemoryThreshold = bodyMemoryThreshold
        self.isRecording = isRecording
        self.isDecryptionEnabled = isDecryptionEnabled
        self.upstreamTrustRoots = upstreamTrustRoots
    }
}

/// Shared state for all connections of one running proxy.
final class ProxyContext: @unchecked Sendable {
    let store: FlowStore
    let configuration: ProxyConfiguration
    let threadPool: NIOThreadPool
    let resolver: ClientAppResolver
    let certificateAuthority: CertificateAuthority
    let sslProxying: SSLProxyingRulesStore
    let mapLocal: (any MapLocalProviding)?
    private let recording: OSAllocatedUnfairLock<Bool>
    private let decryption: OSAllocatedUnfairLock<Bool>
    private let portBox = OSAllocatedUnfairLock(initialState: 0)
    private let serverContexts = OSAllocatedUnfairLock(initialState: [String: NIOSSLContext]())
    private let clientContext = OSAllocatedUnfairLock<NIOSSLContext?>(initialState: nil)

    init(
        store: FlowStore,
        configuration: ProxyConfiguration,
        threadPool: NIOThreadPool,
        resolver: ClientAppResolver,
        certificateAuthority: CertificateAuthority,
        sslProxying: SSLProxyingRulesStore,
        mapLocal: (any MapLocalProviding)?
    ) {
        self.store = store
        self.configuration = configuration
        self.threadPool = threadPool
        self.resolver = resolver
        self.certificateAuthority = certificateAuthority
        self.sslProxying = sslProxying
        self.mapLocal = mapLocal
        self.recording = OSAllocatedUnfairLock(initialState: configuration.isRecording)
        self.decryption = OSAllocatedUnfairLock(initialState: configuration.isDecryptionEnabled)
    }

    var isRecording: Bool {
        get { recording.withLock { $0 } }
        set { recording.withLock { $0 = newValue } }
    }

    var isDecryptionEnabled: Bool {
        get { decryption.withLock { $0 } }
        set { decryption.withLock { $0 = newValue } }
    }

    var port: Int {
        get { portBox.withLock { $0 } }
        set { portBox.withLock { $0 = newValue } }
    }

    /// TLS context for terminating a client connection with a generated host
    /// certificate. Cached per host.
    func serverSSLContext(for host: String) throws -> NIOSSLContext {
        let normalized = CertificateAuthority.normalizeHost(host)
        if let cached = serverContexts.withLock({ $0[normalized] }) {
            return cached
        }
        let hostCertificate = try certificateAuthority.hostCertificate(for: normalized)
        let certificate = try NIOSSLCertificate(bytes: [UInt8](hostCertificate.certificateDER), format: .der)
        let privateKey = try NIOSSLPrivateKey(bytes: [UInt8](hostCertificate.privateKeyPEM.utf8), format: .pem)
        var configuration = TLSConfiguration.makeServerConfiguration(
            certificateChain: [.certificate(certificate)],
            privateKey: .privateKey(privateKey)
        )
        configuration.applicationProtocols = ["http/1.1"]
        let context = try NIOSSLContext(configuration: configuration)
        serverContexts.withLock { $0[normalized] = context }
        return context
    }

    /// TLS context for verified upstream connections. ALPN advertises only
    /// HTTP/1.1.
    func clientSSLContext() throws -> NIOSSLContext {
        if let cached = clientContext.withLock({ $0 }) {
            return cached
        }
        var configuration = TLSConfiguration.makeClientConfiguration()
        configuration.certificateVerification = .fullVerification
        configuration.trustRoots = self.configuration.upstreamTrustRoots ?? .default
        configuration.applicationProtocols = ["http/1.1"]
        let context = try NIOSSLContext(configuration: configuration)
        clientContext.withLock { $0 = context }
        return context
    }
}

/// Local HTTP/1.1 proxy server. Listens on 127.0.0.1 only.
public final class ProxyServer: @unchecked Sendable {
    public let store: FlowStore
    private let configuration: ProxyConfiguration
    private let resolver: ClientAppResolver
    private let certificateAuthority: CertificateAuthority
    private let sslProxying: SSLProxyingRulesStore
    private let mapLocal: (any MapLocalProviding)?

    private struct State {
        var group: MultiThreadedEventLoopGroup?
        var threadPool: NIOThreadPool?
        var channel: Channel?
        var context: ProxyContext?
        var port: Int?
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    public init(
        store: FlowStore,
        configuration: ProxyConfiguration = ProxyConfiguration(),
        resolver: ClientAppResolver = .shared,
        certificateAuthority: CertificateAuthority = .shared,
        sslProxying: SSLProxyingRulesStore = SSLProxyingRulesStore(),
        mapLocal: (any MapLocalProviding)? = nil
    ) {
        self.store = store
        self.configuration = configuration
        self.resolver = resolver
        self.certificateAuthority = certificateAuthority
        self.sslProxying = sslProxying
        self.mapLocal = mapLocal
    }

    public var isRecording: Bool {
        get { state.withLock { $0.context?.isRecording ?? configuration.isRecording } }
        set { state.withLock { $0.context?.isRecording = newValue } }
    }

    public var isDecryptionEnabled: Bool {
        get { state.withLock { $0.context?.isDecryptionEnabled ?? configuration.isDecryptionEnabled } }
        set { state.withLock { $0.context?.isDecryptionEnabled = newValue } }
    }

    public var port: Int? {
        state.withLock { $0.port }
    }

    public var isRunning: Bool {
        state.withLock { $0.channel != nil }
    }

    public var listeningAddress: String? {
        guard let port = port else { return nil }
        return "\(configuration.host):\(port)"
    }

    /// Starts listening. Returns the bound port (useful when port 0 is requested).
    public func start() async throws -> Int {
        guard (0...65535).contains(configuration.port) else {
            throw ProxyError.invalidPort(configuration.port)
        }
        guard HTTPUtilities.isLoopback(host: configuration.host) else {
            throw ProxyError.bindFailed("TrafficLens only listens on the loopback address (127.0.0.1 or ::1).")
        }
        if let existing = state.withLock({ $0.port }) {
            return existing
        }

        let group = MultiThreadedEventLoopGroup(numberOfThreads: max(2, System.coreCount))
        let threadPool = NIOThreadPool(numberOfThreads: 2)
        threadPool.start()
        let context = ProxyContext(
            store: store,
            configuration: configuration,
            threadPool: threadPool,
            resolver: resolver,
            certificateAuthority: certificateAuthority,
            sslProxying: sslProxying,
            mapLocal: mapLocal
        )

        let bootstrap = ServerBootstrap(group: group)
            .serverChannelOption(ChannelOptions.backlog, value: 256)
            .serverChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
            .childChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
            .childChannelOption(ChannelOptions.maxMessagesPerRead, value: 16)
            .childChannelInitializer { channel in
                let handler = ProxyConnectionHandler(context: context)
                let decoder = ByteToMessageHandler(HTTPRequestDecoder(leftOverBytesStrategy: .forwardBytes))
                var encoderConfiguration = HTTPResponseEncoder.Configuration()
                encoderConfiguration.automaticallySetFramingHeaders = false
                let encoder = HTTPResponseEncoder(configuration: encoderConfiguration)
                do {
                    let sync = channel.pipeline.syncOperations
                    try sync.addHandler(decoder, name: "httpDecoder")
                    try sync.addHandler(encoder, name: "httpEncoder")
                    try sync.addHandler(handler, name: "proxyHandler")
                    return channel.eventLoop.makeSucceededVoidFuture()
                } catch {
                    return channel.eventLoop.makeFailedFuture(error)
                }
            }

        do {
            let channel = try await bootstrap.bind(host: configuration.host, port: configuration.port).get()
            let boundPort = channel.localAddress?.port ?? configuration.port
            context.port = boundPort
            state.withLock { state in
                state.group = group
                state.threadPool = threadPool
                state.channel = channel
                state.context = context
                state.port = boundPort
            }
            return boundPort
        } catch {
            try? await group.shutdownGracefully()
            try? await threadPool.shutdownGracefully()
            if let ioError = error as? IOError {
                switch ioError.errnoCode {
                case EADDRINUSE:
                    throw ProxyError.portInUse(configuration.port)
                case EACCES:
                    throw ProxyError.permissionDenied(configuration.port)
                default:
                    throw ProxyError.bindFailed(ioError.localizedDescription)
                }
            }
            throw ProxyError.bindFailed(error.localizedDescription)
        }
    }

    public func stop() async {
        let snapshot = state.withLock { state -> (Channel?, MultiThreadedEventLoopGroup?, NIOThreadPool?) in
            let result = (state.channel, state.group, state.threadPool)
            state.channel = nil
            state.group = nil
            state.threadPool = nil
            state.context = nil
            state.port = nil
            return result
        }
        if let channel = snapshot.0 {
            try? await channel.close().get()
        }
        if let group = snapshot.1 {
            try? await group.shutdownGracefully()
        }
        if let pool = snapshot.2 {
            try? await pool.shutdownGracefully()
        }
    }
}
