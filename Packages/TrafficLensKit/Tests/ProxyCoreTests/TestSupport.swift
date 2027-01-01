//
//  TestSupport.swift
//  ProxyCoreTests
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import XCTest
import NIOCore
import NIOPosix
import NIOHTTP1
import Compression
import zlib
import Security
import NIOSSL
import CertificateKit
@testable import ProxyCore

// MARK: - Test HTTP server

/// Request received by the test HTTP server.
struct TestRequest: Sendable {
    /// HTTP method of the request.
    var method: String
    /// Request target as sent on the wire.
    var uri: String
    /// Request headers in arrival order.
    var headers: [(name: String, value: String)]
    /// Request body bytes.
    var body: Data

    /// Looks up a header value case-insensitively.
    /// - Parameter name: Header name to find.
    /// - Returns: The first matching header value, or `nil` when absent.
    func header(_ name: String) -> String? {
        headers.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value
    }
}

/// Response the test HTTP server should send.
struct TestResponse: Sendable {
    /// How the response body is framed on the wire.
    enum Framing: Sendable {
        /// Send a `Content-Length` header.
        case contentLength
        /// Send a chunked transfer encoding.
        case chunked
        /// Close the connection to delimit the body.
        case closeDelimited
    }

    /// HTTP status of the response.
    var status: HTTPResponseStatus = .ok
    /// Response headers to send.
    var headers: [(name: String, value: String)] = []
    /// Response body bytes.
    var body: Data = Data()
    /// Framing used for the response body.
    var framing: Framing = .contentLength

    /// Creates a test response.
    /// - Parameters:
    ///   - status: HTTP status of the response.
    ///   - headers: Response headers to send.
    ///   - body: Response body bytes.
    ///   - framing: Framing used for the response body.
    init(status: HTTPResponseStatus = .ok, headers: [(name: String, value: String)] = [], body: Data = Data(), framing: Framing = .contentLength) {
        self.status = status
        self.headers = headers
        self.body = body
        self.framing = framing
    }
}

/// Channel handler that collects a request and writes the responder's response.
final class TestServerHandler: ChannelInboundHandler, @unchecked Sendable {
    /// Inbound part type decoded by the HTTP request decoder.
    typealias InboundIn = HTTPServerRequestPart
    /// Outbound part type encoded by the HTTP response encoder.
    typealias OutboundOut = HTTPServerResponsePart

    /// Closure that produces the response for each request.
    private let responder: @Sendable (TestRequest) -> TestResponse
    /// Head of the request currently being received.
    private var head: HTTPRequestHead?
    /// Body bytes accumulated for the current request.
    private var body = Data()

    /// Creates a handler that answers requests with the given responder.
    /// - Parameter responder: Closure that produces the response for each request.
    init(responder: @escaping @Sendable (TestRequest) -> TestResponse) {
        self.responder = responder
    }

    /// Accumulates request parts and writes the response once the request ends.
    /// - Parameters:
    ///   - context: Channel handler context.
    ///   - data: Inbound HTTP request part.
    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let part = unwrapInboundIn(data)
        switch part {
        case .head(let head):
            self.head = head
            self.body = Data()
        case .body(let buffer):
            body.append(Data(buffer.readableBytesView))
        case .end:
            guard let head else { return }
            let request = TestRequest(
                method: head.method.rawValue,
                uri: head.uri,
                headers: head.headers.map { ($0.name, $0.value) },
                body: body
            )
            let response = responder(request)
            write(response, for: head, context: context)
        }
    }

    /// Writes a response with the framing requested by the responder.
    /// - Parameters:
    ///   - response: Response to send.
    ///   - requestHead: Head of the request being answered.
    ///   - context: Channel handler context.
    private func write(_ response: TestResponse, for requestHead: HTTPRequestHead, context: ChannelHandlerContext) {
        var headers = HTTPHeaders()
        for (name, value) in response.headers {
            headers.add(name: name, value: value)
        }
        switch response.framing {
        case .contentLength:
            headers.replaceOrAdd(name: "Content-Length", value: String(response.body.count))
        case .chunked:
            headers.replaceOrAdd(name: "Transfer-Encoding", value: "chunked")
        case .closeDelimited:
            headers.replaceOrAdd(name: "Connection", value: "close")
        }
        let head = HTTPResponseHead(version: .http1_1, status: response.status, headers: headers)
        context.write(wrapOutboundOut(.head(head)), promise: nil)
        if !response.body.isEmpty {
            context.write(wrapOutboundOut(.body(.byteBuffer(ByteBuffer(bytes: response.body)))), promise: nil)
        }
        let channel = context.channel
        context.writeAndFlush(wrapOutboundOut(.end(nil))).whenComplete { _ in
            if response.framing == .closeDelimited {
                channel.close(promise: nil)
            }
        }
    }
}

/// Plain HTTP test server bound to a loopback ephemeral port.
final class TestHTTPServer: @unchecked Sendable {
    /// Event loop group serving the server channel.
    private let group: MultiThreadedEventLoopGroup
    /// Listening channel.
    private let channel: Channel
    /// Port the server is listening on.
    let port: Int

    /// Starts a server that answers requests with the given responder.
    /// - Parameter responder: Closure that produces the response for each request.
    /// - Throws: An error when the server cannot bind.
    init(responder: @escaping @Sendable (TestRequest) -> TestResponse) async throws {
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
        self.group = group
        let bootstrap = ServerBootstrap(group: group)
            .serverChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
            .childChannelInitializer { channel in
                let handler = TestServerHandler(responder: responder)
                do {
                    let sync = channel.pipeline.syncOperations
                    try sync.addHandler(ByteToMessageHandler(HTTPRequestDecoder()), name: "decoder")
                    try sync.addHandler(HTTPResponseEncoder(), name: "encoder")
                    try sync.addHandler(handler, name: "handler")
                    return channel.eventLoop.makeSucceededVoidFuture()
                } catch {
                    return channel.eventLoop.makeFailedFuture(error)
                }
            }
        let channel = try await bootstrap.bind(host: "127.0.0.1", port: 0).get()
        self.channel = channel
        self.port = channel.localAddress?.port ?? 0
    }

    /// Closes the listening channel and shuts down the event loop group.
    func shutdown() async {
        try? await channel.close().get()
        try? await group.shutdownGracefully()
    }
}

// MARK: - Test proxy client

/// Response received by the test proxy client.
struct ClientResponse: Sendable {
    /// HTTP status code of the response.
    var status: Int
    /// Reason phrase of the response.
    var reason: String
    /// Response headers in arrival order.
    var headers: [(name: String, value: String)]
    /// Response body bytes.
    var body: Data

    /// Looks up a header value case-insensitively.
    /// - Parameter name: Header name to find.
    /// - Returns: The first matching header value, or `nil` when absent.
    func header(_ name: String) -> String? {
        headers.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value
    }
}

/// Errors raised by the test client and raw socket helpers.
enum TestClientError: Error {
    /// The connection was closed before the expected data arrived.
    case closed
    /// The response did not arrive before the timeout.
    case timeout
}

/// Channel handler that collects a client response and fulfills a promise.
final class ResponseCollector: ChannelInboundHandler, @unchecked Sendable {
    /// Inbound part type decoded by the HTTP response decoder.
    typealias InboundIn = HTTPClientResponsePart

    /// Promise fulfilled with the collected response.
    private let promise: EventLoopPromise<ClientResponse>
    /// Head of the response being received.
    private var head: HTTPResponseHead?
    /// Body bytes accumulated for the response.
    private var body = Data()
    /// Whether the promise has already been completed.
    private var completed = false

    /// Creates a collector that fulfills the given promise.
    /// - Parameter promise: Promise fulfilled with the collected response.
    init(promise: EventLoopPromise<ClientResponse>) {
        self.promise = promise
    }

    /// Accumulates response parts and finishes when the response ends.
    /// - Parameters:
    ///   - context: Channel handler context.
    ///   - data: Inbound HTTP response part.
    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let part = unwrapInboundIn(data)
        switch part {
        case .head(let head):
            if head.status.code == 100 { return }
            self.head = head
        case .body(let buffer):
            body.append(Data(buffer.readableBytesView))
        case .end:
            finish()
        }
    }

    /// Finishes the response when the channel closes.
    /// - Parameter context: Channel handler context.
    func channelInactive(context: ChannelHandlerContext) {
        finish()
    }

    /// Fails the promise with the channel error.
    /// - Parameters:
    ///   - context: Channel handler context.
    ///   - error: Error raised by the channel.
    func errorCaught(context: ChannelHandlerContext, error: Error) {
        guard !completed else { return }
        completed = true
        promise.fail(error)
    }

    /// Succeeds the promise with the collected response, once.
    private func finish() {
        guard !completed, let head else { return }
        completed = true
        promise.succeed(ClientResponse(
            status: Int(head.status.code),
            reason: head.status.reasonPhrase,
            headers: head.headers.map { ($0.name, $0.value) },
            body: body
        ))
    }
}

/// Minimal HTTP client that sends requests through the proxy under test.
enum TestProxyClient {
    /// Sends a request through the proxy and waits for the response.
    /// - Parameters:
    ///   - proxyPort: Port of the proxy to connect to.
    ///   - method: HTTP method of the request.
    ///   - url: Request target to send.
    ///   - headers: Request headers to send.
    ///   - body: Optional request body.
    ///   - timeout: Maximum time to wait for the response.
    /// - Returns: The response received from the proxy.
    /// - Throws: An error when the connection fails or the response times out.
    static func send(
        proxyPort: Int,
        method: String = "GET",
        url: String,
        headers: [(String, String)] = [],
        body: Data? = nil,
        timeout: TimeAmount = .seconds(10)
    ) async throws -> ClientResponse {
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
        defer { group.shutdownGracefully(queue: .global()) { _ in } }
        let bootstrap = ClientBootstrap(group: group)
            .channelInitializer { channel in
                do {
                    let sync = channel.pipeline.syncOperations
                    try sync.addHandler(HTTPRequestEncoder(), name: "encoder")
                    try sync.addHandler(ByteToMessageHandler(HTTPResponseDecoder()), name: "decoder")
                    return channel.eventLoop.makeSucceededVoidFuture()
                } catch {
                    return channel.eventLoop.makeFailedFuture(error)
                }
            }
        let channel = try await bootstrap.connect(host: "127.0.0.1", port: proxyPort).get()
        let promise = channel.eventLoop.makePromise(of: ClientResponse.self)
        try await channel.pipeline.addHandler(ResponseCollector(promise: promise)).get()
        let timeoutTask = channel.eventLoop.scheduleTask(in: timeout) {
            promise.fail(TestClientError.timeout)
        }
        defer { timeoutTask.cancel() }

        var httpHeaders = HTTPHeaders()
        for (name, value) in headers {
            httpHeaders.add(name: name, value: value)
        }
        if let body {
            httpHeaders.replaceOrAdd(name: "Content-Length", value: String(body.count))
        }
        let head = HTTPRequestHead(version: .http1_1, method: HTTPMethod(rawValue: method), uri: url, headers: httpHeaders)
        channel.write(HTTPClientRequestPart.head(head), promise: nil)
        if let body {
            channel.write(HTTPClientRequestPart.body(.byteBuffer(ByteBuffer(bytes: body))), promise: nil)
        }
        try await channel.writeAndFlush(HTTPClientRequestPart.end(nil)).get()
        let response = try await promise.futureResult.get()
        try? await channel.close().get()
        return response
    }
}

// MARK: - Raw socket helpers

/// Blocking TCP socket used to send raw bytes to the proxy.
final class RawSocket {
    /// File descriptor of the connected socket.
    private var fd: Int32

    /// Connects to the given host and port.
    /// - Parameters:
    ///   - host: IPv4 address to connect to.
    ///   - port: Port to connect to.
    ///   - timeout: Receive and send timeout in seconds.
    /// - Throws: `TestClientError.closed` when the socket cannot be created or connected.
    init(host: String = "127.0.0.1", port: Int, timeout: TimeInterval = 5) throws {
        fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw TestClientError.closed }
        var tv = timeval(tv_sec: Int(timeout), tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = UInt16(port).bigEndian
        addr.sin_addr.s_addr = inet_addr(host)
        let result = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard result == 0 else {
            close(fd)
            throw TestClientError.closed
        }
    }

    /// Closes the socket.
    deinit {
        close(fd)
    }

    /// Writes all bytes of the data to the socket.
    /// - Parameter data: Bytes to send.
    /// - Throws: `TestClientError.closed` when the socket stops accepting bytes.
    func write(_ data: Data) throws {
        try data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            var sent = 0
            while sent < data.count {
                let n = send(fd, base + sent, data.count - sent, 0)
                if n <= 0 { throw TestClientError.closed }
                sent += n
            }
        }
    }

    /// Writes the UTF-8 bytes of the string to the socket.
    /// - Parameter string: Text to send.
    /// - Throws: `TestClientError.closed` when the socket stops accepting bytes.
    func write(_ string: String) throws {
        try write(Data(string.utf8))
    }

    /// Reads up to the given number of bytes from the socket.
    /// - Parameter max: Maximum number of bytes to read.
    /// - Returns: The bytes that were read.
    /// - Throws: `TestClientError.closed` when the socket is closed or times out.
    func read(max: Int = 65536) throws -> Data {
        var buffer = [UInt8](repeating: 0, count: max)
        let n = buffer.withUnsafeMutableBytes { raw in
            recv(fd, raw.baseAddress, max, 0)
        }
        if n <= 0 { throw TestClientError.closed }
        return Data(buffer[0..<n])
    }

    /// Reads until the marker appears or the timeout elapses.
    /// - Parameters:
    ///   - marker: Byte sequence that ends the read.
    ///   - timeout: Maximum time to wait in seconds.
    /// - Returns: Everything read, including the marker when it was found.
    /// - Throws: `TestClientError.closed` when the socket is closed or times out.
    func readUntil(_ marker: Data, timeout: TimeInterval = 5) throws -> Data {
        var result = Data()
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if result.range(of: marker) != nil { return result }
            let chunk = try read()
            result.append(chunk)
        }
        return result
    }
}

/// Plain TCP echo server, optionally performing a WebSocket handshake first.
final class EchoServer: @unchecked Sendable {
    /// Port the server is listening on.
    let port: Int
    /// File descriptor of the listening socket.
    private let listenFD: Int32
    /// Queue that accepts connections and handles clients.
    private let queue = DispatchQueue(label: "TrafficLensTests.EchoServer", attributes: .concurrent)
    /// Whether the server performs a WebSocket handshake before echoing.
    private let websocket: Bool
    /// Lock protecting `stopped`.
    private let lock = NSLock()
    /// Whether the accept loop should stop.
    private var stopped = false

    /// Binds the echo server to a loopback ephemeral port and starts accepting.
    /// - Parameter websocket: Whether to answer with a WebSocket handshake first.
    /// - Throws: `TestClientError.closed` when the socket cannot be created or bound.
    init(websocket: Bool = false) throws {
        self.websocket = websocket
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw TestClientError.closed }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bindResult = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard bindResult == 0 else {
            close(fd)
            throw TestClientError.closed
        }
        listen(fd, 8)
        var bound = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &bound) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) }
        }
        self.listenFD = fd
        self.port = Int(UInt16(bigEndian: bound.sin_port))
        startAccepting()
    }

    /// Starts the accept loop on the background queue.
    private func startAccepting() {
        queue.async { [weak self] in
            self?.acceptLoop()
        }
    }

    /// Stops accepting connections and closes the listening socket.
    func stop() {
        lock.lock()
        stopped = true
        lock.unlock()
        close(listenFD)
    }

    /// Accepts connections until the server is stopped.
    private func acceptLoop() {
        while true {
            lock.lock()
            let isStopped = stopped
            lock.unlock()
            if isStopped { return }
            var clientAddr = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let clientFD = withUnsafeMutablePointer(to: &clientAddr) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { accept(listenFD, $0, &length) }
            }
            if clientFD < 0 { return }
            queue.async { [weak self] in
                self?.handle(clientFD: clientFD)
            }
        }
    }

    /// Optionally performs a WebSocket handshake, then echoes every byte back.
    /// - Parameter clientFD: File descriptor of the accepted client socket.
    private func handle(clientFD: Int32) {
        defer { close(clientFD) }
        var tv = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(clientFD, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        if websocket {
            var request = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while request.range(of: Data("\r\n\r\n".utf8)) == nil {
                let n = recv(clientFD, &buffer, buffer.count, 0)
                if n <= 0 { return }
                request.append(contentsOf: buffer[0..<n])
            }
            let response = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n\r\n"
            _ = response.withCString { send(clientFD, $0, strlen($0), 0) }
        }
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let n = recv(clientFD, &buffer, buffer.count, 0)
            if n <= 0 { return }
            var sent = 0
            while sent < n {
                let s = send(clientFD, buffer[sent..<n].withUnsafeBufferPointer { $0.baseAddress }, n - sent, 0)
                if s <= 0 { return }
                sent += s
            }
        }
    }
}

// MARK: - Compression helpers

/// Compresses data with gzip framing.
/// - Parameter data: Uncompressed bytes.
/// - Returns: The gzip-compressed bytes.
func gzipCompress(_ data: Data) -> Data {
    zlibCompress(data, windowBits: 15 + 16)
}

/// Compresses data with zlib using the given window bits.
/// - Parameters:
///   - data: Uncompressed bytes.
///   - windowBits: zlib window bits; negative values select raw deflate.
/// - Returns: The compressed bytes.
func zlibCompress(_ data: Data, windowBits: Int32) -> Data {
    var stream = z_stream()
    deflateInit2_(&stream, Z_DEFAULT_COMPRESSION, Z_DEFLATED, windowBits, 8, Z_DEFAULT_STRATEGY, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
    defer { deflateEnd(&stream) }
    let capacity = Int(deflateBound(&stream, uLong(data.count))) + 64
    var output = Data(count: capacity)
    let written: Int = data.withUnsafeBytes { raw in
        guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return 0 }
        stream.next_in = UnsafeMutablePointer(mutating: base)
        stream.avail_in = uInt(data.count)
        return output.withUnsafeMutableBytes { outRaw in
            stream.next_out = outRaw.bindMemory(to: UInt8.self).baseAddress
            stream.avail_out = uInt(capacity)
            let status = deflate(&stream, Z_FINISH)
            guard status == Z_STREAM_END else { return 0 }
            return capacity - Int(stream.avail_out)
        }
    }
    output.removeSubrange(written..<output.count)
    return output
}

/// Compresses data with Brotli when the platform supports it.
/// - Parameter data: Uncompressed bytes.
/// - Returns: The Brotli-compressed bytes, or `nil` when encoding is unavailable.
func brotliCompress(_ data: Data) -> Data? {
    let capacity = data.count + 1024
    let destination = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
    defer { destination.deallocate() }
    let written: Int = data.withUnsafeBytes { raw in
        guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return 0 }
        return compression_encode_buffer(destination, capacity, base, data.count, nil, COMPRESSION_BROTLI)
    }
    return written > 0 ? Data(bytes: destination, count: written) : nil
}


// MARK: - TLS test server

/// HTTPS test server bound to a loopback ephemeral port.
final class TestTLSServer: @unchecked Sendable {
    /// Event loop group serving the server channel.
    private let group: MultiThreadedEventLoopGroup
    /// Listening channel.
    private let channel: Channel
    /// Port the server is listening on.
    let port: Int

    /// Starts a TLS server with the given certificate and key.
    /// - Parameters:
    ///   - certificateDER: DER-encoded server certificate.
    ///   - privateKeyPEM: PEM-encoded private key for the certificate.
    ///   - responder: Closure that produces the response for each request.
    /// - Throws: An error when the certificate, key, or server cannot be created.
    init(
        certificateDER: Data,
        privateKeyPEM: String,
        responder: @escaping @Sendable (TestRequest) -> TestResponse
    ) async throws {
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
        self.group = group
        let certificate = try NIOSSLCertificate(bytes: [UInt8](certificateDER), format: .der)
        let privateKey = try NIOSSLPrivateKey(bytes: [UInt8](privateKeyPEM.utf8), format: .pem)
        var tlsConfiguration = TLSConfiguration.makeServerConfiguration(
            certificateChain: [.certificate(certificate)],
            privateKey: .privateKey(privateKey)
        )
        tlsConfiguration.applicationProtocols = ["http/1.1"]
        let sslContext = try NIOSSLContext(configuration: tlsConfiguration)
        let bootstrap = ServerBootstrap(group: group)
            .serverChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
            .childChannelInitializer { channel in
                let handler = TestServerHandler(responder: responder)
                do {
                    let sync = channel.pipeline.syncOperations
                    try sync.addHandler(NIOSSLServerHandler(context: sslContext), name: "ssl")
                    try sync.addHandler(ByteToMessageHandler(HTTPRequestDecoder()), name: "decoder")
                    try sync.addHandler(HTTPResponseEncoder(), name: "encoder")
                    try sync.addHandler(handler, name: "handler")
                    return channel.eventLoop.makeSucceededVoidFuture()
                } catch {
                    return channel.eventLoop.makeFailedFuture(error)
                }
            }
        let channel = try await bootstrap.bind(host: "127.0.0.1", port: 0).get()
        self.channel = channel
        self.port = channel.localAddress?.port ?? 0
    }

    /// Closes the listening channel and shuts down the event loop group.
    func shutdown() async {
        try? await channel.close().get()
        try? await group.shutdownGracefully()
    }
}

// MARK: - Temporary keychain

/// Creates a temporary keychain for tests.
/// - Returns: The keychain path and a closure that deletes the keychain and its file.
/// - Throws: An error when the keychain cannot be created.
func makeTemporaryKeychain() throws -> (path: String, cleanup: () -> Void) {
    let path = FileManager.default.temporaryDirectory
        .appendingPathComponent("TrafficLensProxyTests-\(UUID().uuidString).keychain")
        .path
    let password = "trafficlens-test"
    var keychain: SecKeychain?
    let status = password.withCString { pointer in
        SecKeychainCreate(path, UInt32(strlen(pointer)), pointer, false, nil, &keychain)
    }
    guard status == errSecSuccess, let keychain else {
        throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
    }
    return (path, {
        SecKeychainDelete(keychain)
        try? FileManager.default.removeItem(atPath: path)
    })
}

// MARK: - curl helper

/// Result of running the `curl` command-line tool.
struct CurlResult: Sendable {
    /// Process termination status.
    var status: Int32
    /// Standard output captured from the process.
    var output: String
    /// Standard error captured from the process.
    var error: String
}

/// Runs `curl` through the proxy, trusting only the given CA certificate.
/// - Parameters:
///   - proxyPort: Port of the proxy to use.
///   - url: URL to request.
///   - cacertPath: Path of the CA certificate `curl` should trust.
/// - Returns: The termination status and captured output.
/// - Throws: An error when the process cannot be launched.
func runCurl(proxyPort: Int, url: String, cacertPath: String) throws -> CurlResult {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
    process.arguments = [
        "-sS",
        "--noproxy", "",
        "--proxy", "http://127.0.0.1:\(proxyPort)",
        "--cacert", cacertPath,
        url
    ]
    let outPipe = Pipe()
    let errPipe = Pipe()
    process.standardOutput = outPipe
    process.standardError = errPipe
    try process.run()
    process.waitUntilExit()
    let output = String(decoding: outPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    let error = String(decoding: errPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    return CurlResult(status: process.terminationStatus, output: output, error: error)
}
