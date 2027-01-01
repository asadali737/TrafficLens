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

/// Settings that control how the proxy listens and records traffic.
public struct ProxyConfiguration: Sendable {
    /// Always loopback in version 1.
    public var host: String
    /// Port to listen on; `0` asks the system for an ephemeral port.
    public var port: Int
    /// Timeout applied to upstream connection attempts.
    public var connectTimeout: TimeAmount
    /// Bodies larger than this many bytes are stored on disk instead of memory.
    public var bodyMemoryThreshold: Int
    /// Whether captured flows are recorded into the store.
    public var isRecording: Bool
    /// When false, HTTPS CONNECT requests are tunnelled without decrypting so
    /// the root CA private key is not used until keychain access is granted.
    public var isDecryptionEnabled: Bool
    /// Overrides the trust roots used to verify upstream TLS servers. `nil` uses
    /// the system roots. Tests pass a temporary CA here.
    public var upstreamTrustRoots: NIOSSLTrustRoots?

    /// Creates a configuration with the default loopback endpoint.
    /// - Parameters:
    ///   - host: Loopback address to listen on.
    ///   - port: Port to listen on; `0` requests an ephemeral port.
    ///   - connectTimeout: Timeout for upstream connection attempts.
    ///   - bodyMemoryThreshold: Size in bytes above which a body is stored on disk.
    ///   - isRecording: Whether captured flows are recorded.
    ///   - isDecryptionEnabled: Whether HTTPS traffic is decrypted.
    ///   - upstreamTrustRoots: Trust roots for upstream TLS, or `nil` for the system roots.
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
    /// Store that receives captured flows.
    let store: FlowStore
    /// Configuration the server was started with.
    let configuration: ProxyConfiguration
    /// Thread pool used for blocking file and DNS work.
    let threadPool: NIOThreadPool
    /// Resolver that maps client sockets to application names.
    let resolver: ClientAppResolver
    /// Authority that issues per-host certificates for decrypted connections.
    let certificateAuthority: CertificateAuthority
    /// Rules deciding which hosts are decrypted.
    let sslProxying: SSLProxyingRulesStore
    /// Optional provider for Map Local responses.
    let mapLocal: (any MapLocalProviding)?
    /// Recording flag, mutable while the server runs.
    private let recording: OSAllocatedUnfairLock<Bool>
    /// Decryption flag, mutable while the server runs.
    private let decryption: OSAllocatedUnfairLock<Bool>
    /// Port the server actually bound to.
    private let portBox = OSAllocatedUnfairLock(initialState: 0)
    /// Cached server TLS contexts keyed by normalized host.
    private let serverContexts = OSAllocatedUnfairLock(initialState: [String: NIOSSLContext]())
    /// Cached client TLS context for upstream connections.
    private let clientContext = OSAllocatedUnfairLock<NIOSSLContext?>(initialState: nil)

    /// Creates the shared context for a running server.
    /// - Parameters:
    ///   - store: Store that receives captured flows.
    ///   - configuration: Configuration the server was started with.
    ///   - threadPool: Thread pool for blocking work.
    ///   - resolver: Resolver that maps client sockets to application names.
    ///   - certificateAuthority: Authority that issues per-host certificates.
    ///   - sslProxying: Rules deciding which hosts are decrypted.
    ///   - mapLocal: Optional provider for Map Local responses.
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

    /// Whether captured flows are currently recorded.
    var isRecording: Bool {
        get { recording.withLock { $0 } }
        set { recording.withLock { $0 = newValue } }
    }

    /// Whether HTTPS traffic is currently decrypted.
    var isDecryptionEnabled: Bool {
        get { decryption.withLock { $0 } }
        set { decryption.withLock { $0 = newValue } }
    }

    /// Port the server actually bound to.
    var port: Int {
        get { portBox.withLock { $0 } }
        set { portBox.withLock { $0 = newValue } }
    }

    /// TLS context for terminating a client connection with a generated host
    /// certificate. Cached per host.
    /// - Parameter host: Host name the client connected to.
    /// - Returns: A server TLS context presenting a certificate for the host.
    /// - Throws: An error when the host certificate cannot be issued or the context cannot be created.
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
    /// - Returns: A client TLS context that verifies upstream certificates.
    /// - Throws: An error when the context cannot be created.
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
    /// Store that receives captured flows.
    public let store: FlowStore
    /// Configuration the server was created with.
    private let configuration: ProxyConfiguration
    /// Resolver that maps client sockets to application names.
    private let resolver: ClientAppResolver
    /// Authority that issues per-host certificates for decrypted connections.
    private let certificateAuthority: CertificateAuthority
    /// Rules deciding which hosts are decrypted.
    private let sslProxying: SSLProxyingRulesStore
    /// Optional provider for Map Local responses.
    private let mapLocal: (any MapLocalProviding)?

    /// Resources owned by a running server.
    private struct State {
        /// Event loop group serving connections.
        var group: MultiThreadedEventLoopGroup?
        /// Thread pool for blocking work.
        var threadPool: NIOThreadPool?
        /// Listening channel, non-`nil` while the server runs.
        var channel: Channel?
        /// Shared context handed to connection handlers.
        var context: ProxyContext?
        /// Port the server bound to.
        var port: Int?
    }

    /// Lock protecting the running state.
    private let state = OSAllocatedUnfairLock(initialState: State())

    /// Creates a server without starting it.
    /// - Parameters:
    ///   - store: Store that receives captured flows.
    ///   - configuration: Listening and recording settings.
    ///   - resolver: Resolver that maps client sockets to application names.
    ///   - certificateAuthority: Authority that issues per-host certificates.
    ///   - sslProxying: Rules deciding which hosts are decrypted.
    ///   - mapLocal: Optional provider for Map Local responses.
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

    /// Whether captured flows are recorded. Changes apply to the running server
    /// and fall back to the configuration when it is stopped.
    public var isRecording: Bool {
        get { state.withLock { $0.context?.isRecording ?? configuration.isRecording } }
        set { state.withLock { $0.context?.isRecording = newValue } }
    }

    /// Whether HTTPS traffic is decrypted. Changes apply to the running server
    /// and fall back to the configuration when it is stopped.
    public var isDecryptionEnabled: Bool {
        get { state.withLock { $0.context?.isDecryptionEnabled ?? configuration.isDecryptionEnabled } }
        set { state.withLock { $0.context?.isDecryptionEnabled = newValue } }
    }

    /// Port the server is bound to, or `nil` when it is not running.
    public var port: Int? {
        state.withLock { $0.port }
    }

    /// Whether the server is currently listening.
    public var isRunning: Bool {
        state.withLock { $0.channel != nil }
    }

    /// Host and port the server is listening on, or `nil` when it is not running.
    public var listeningAddress: String? {
        guard let port = port else { return nil }
        return "\(configuration.host):\(port)"
    }

    /// Starts listening. Returns the bound port (useful when port 0 is requested).
    /// - Returns: The port the server bound to.
    /// - Throws: `ProxyError.invalidPort` for an out-of-range port,
    ///   `ProxyError.bindFailed` for a non-loopback host or other bind failure,
    ///   `ProxyError.portInUse` when the port is taken, or
    ///   `ProxyError.permissionDenied` when binding requires elevated rights.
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

    /// Stops listening and shuts down the event loop group and thread pool.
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
