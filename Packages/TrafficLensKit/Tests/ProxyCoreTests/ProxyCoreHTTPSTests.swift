//
//  ProxyCoreHTTPSTests.swift
//  ProxyCoreTests
//
//  Created by Asad Ali on 01/01/2027.
//

import XCTest
import NIOCore
import NIOSSL
import FlowStore
import CertificateKit
@testable import ProxyCore

/// Tests for SSL proxying rule matching and HTTPS decryption through the proxy.
final class ProxyCoreHTTPSTests: XCTestCase {
    /// Cleanup closures run in reverse order after each test.
    private var cleanups: [() -> Void] = []

    /// Runs every registered cleanup closure and clears the list.
    override func tearDown() {
        for cleanup in cleanups.reversed() {
            cleanup()
        }
        cleanups.removeAll()
        super.tearDown()
    }

    /// Creates a certificate authority backed by a temporary keychain that is removed after the test.
    /// - Returns: A certificate authority for the test.
    /// - Throws: An error when the temporary keychain cannot be created.
    private func makeAuthority() throws -> CertificateAuthority {
        let keychain = try makeTemporaryKeychain()
        cleanups.append(keychain.cleanup)
        return CertificateAuthority(keychain: KeychainStore(keychainPath: keychain.path))
    }

    /// Writes PEM text to a temporary file that is removed after the test.
    /// - Parameter pem: PEM-encoded certificate text.
    /// - Returns: Filesystem path of the written file.
    /// - Throws: An error when the file cannot be written.
    private func writePEM(_ pem: String) throws -> String {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("TrafficLensTests-\(UUID().uuidString).pem")
        try pem.write(to: url, atomically: true, encoding: .utf8)
        cleanups.append { try? FileManager.default.removeItem(at: url) }
        return url.path
    }

    /// Polls the store until the first flow leaves the pending state.
    /// - Parameters:
    ///   - store: Store to poll.
    ///   - timeout: Maximum time to wait in seconds.
    /// - Returns: The first flow in the store.
    /// - Throws: An error when no flow was recorded before the timeout.
    private func waitForCompletedFlow(store: FlowStore, timeout: TimeInterval = 5) async throws -> Flow {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let flow = store.snapshot().first, flow.state != .pending {
                return flow
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        return try XCTUnwrap(store.snapshot().first)
    }

    // MARK: - Rule matching

    /// Verifies include, exclude, wildcard, app, disabled, and master-switch rules decide decryption.
    func testSSLProxyingMatcher() {
        let include = SSLProxyingRule(pattern: "example.com")
        let exclude = SSLProxyingRule(pattern: "api.example.com")
        let wildcard = SSLProxyingRule(pattern: "*.example.org")
        let appRule = SSLProxyingRule(pattern: "Safari", isApp: true)
        let disabled = SSLProxyingRule(pattern: "disabled.com", isEnabled: false)

        let configuration = SSLProxyingConfiguration(
            include: [include, wildcard, appRule, disabled],
            exclude: [exclude]
        )

        XCTAssertTrue(SSLProxyingMatcher.shouldDecrypt(host: "example.com", clientApp: "curl", configuration: configuration))
        XCTAssertTrue(SSLProxyingMatcher.shouldDecrypt(host: "www.example.com", clientApp: "curl", configuration: configuration))
        XCTAssertFalse(SSLProxyingMatcher.shouldDecrypt(host: "api.example.com", clientApp: "curl", configuration: configuration))
        XCTAssertFalse(SSLProxyingMatcher.shouldDecrypt(host: "other.com", clientApp: "curl", configuration: configuration))
        XCTAssertTrue(SSLProxyingMatcher.shouldDecrypt(host: "a.example.org", clientApp: "curl", configuration: configuration))
        XCTAssertFalse(SSLProxyingMatcher.shouldDecrypt(host: "example.org", clientApp: "curl", configuration: configuration))
        XCTAssertTrue(SSLProxyingMatcher.shouldDecrypt(host: "anything.com", clientApp: "Safari", configuration: configuration))
        XCTAssertFalse(SSLProxyingMatcher.shouldDecrypt(host: "disabled.com", clientApp: "curl", configuration: configuration))

        // Nothing is decrypted until an include rule matches.
        XCTAssertFalse(SSLProxyingMatcher.shouldDecrypt(host: "example.com", clientApp: "curl", configuration: SSLProxyingConfiguration()))

        // Master switch off.
        var off = configuration
        off.isEnabled = false
        XCTAssertFalse(SSLProxyingMatcher.shouldDecrypt(host: "example.com", clientApp: "curl", configuration: off))

        // Exclude wins even when the include is a wildcard.
        let wildcardInclude = SSLProxyingConfiguration(
            include: [SSLProxyingRule(pattern: "*")],
            exclude: [SSLProxyingRule(pattern: "localhost")]
        )
        XCTAssertFalse(SSLProxyingMatcher.shouldDecrypt(host: "localhost", clientApp: "curl", configuration: wildcardInclude))
        XCTAssertTrue(SSLProxyingMatcher.shouldDecrypt(host: "example.com", clientApp: "curl", configuration: wildcardInclude))
    }

    /// Verifies duplicate include and exclude patterns are collapsed case-insensitively.
    func testSSLProxyingConfigurationDeduplicatesRules() {
        let configuration = SSLProxyingConfiguration(
            include: [
                SSLProxyingRule(pattern: "Example.com"),
                SSLProxyingRule(pattern: "  example.com  "),
                SSLProxyingRule(pattern: "example.com", isApp: true),
                SSLProxyingRule(pattern: ""),
                SSLProxyingRule(pattern: "   ")
            ],
            exclude: [
                SSLProxyingRule(pattern: "api.example.com"),
                SSLProxyingRule(pattern: "API.EXAMPLE.COM")
            ]
        )
        let sanitized = configuration.deduplicated()
        XCTAssertEqual(sanitized.include.map(\.pattern), ["Example.com", "example.com", ""])
        XCTAssertEqual(sanitized.exclude.map(\.pattern), ["api.example.com"])
    }

    // MARK: - HTTPS integration

    /// Starts a TLS test server using a host certificate from the given authority.
    /// - Parameters:
    ///   - serverAuthority: Authority that signs the server's `localhost` certificate.
    ///   - responder: Closure that produces the response for each request.
    /// - Returns: The started TLS server.
    /// - Throws: An error when the certificate or server cannot be created.
    private func makeServer(
        serverAuthority: CertificateAuthority,
        responder: @escaping @Sendable (TestRequest) -> TestResponse
    ) async throws -> TestTLSServer {
        let host = try serverAuthority.hostCertificate(for: "localhost")
        let server = try await TestTLSServer(
            certificateDER: host.certificateDER,
            privateKeyPEM: host.privateKeyPEM,
            responder: responder
        )
        cleanups.append { Task { await server.shutdown() } }
        return server
    }

    /// Starts a proxy that trusts the test server's CA and uses the given SSL proxying rules.
    /// - Parameters:
    ///   - store: Store that receives captured flows.
    ///   - serverAuthority: Authority whose CA the proxy trusts upstream.
    ///   - mitmAuthority: Authority that signs generated host certificates.
    ///   - sslProxying: Store of SSL proxying rules.
    ///   - isDecryptionEnabled: Whether HTTPS decryption is enabled.
    /// - Returns: The started proxy server.
    /// - Throws: An error when the proxy fails to start.
    private func makeProxy(
        store: FlowStore,
        serverAuthority: CertificateAuthority,
        mitmAuthority: CertificateAuthority,
        sslProxying: SSLProxyingRulesStore,
        isDecryptionEnabled: Bool = true
    ) async throws -> ProxyServer {
        let serverCAInfo = try serverAuthority.ensureCA()
        let trustRoot = try NIOSSLCertificate(bytes: [UInt8](serverCAInfo.derBytes), format: .der)
        let configuration = ProxyConfiguration(
            port: 0,
            isDecryptionEnabled: isDecryptionEnabled,
            upstreamTrustRoots: .certificates([trustRoot])
        )
        let proxy = ProxyServer(
            store: store,
            configuration: configuration,
            certificateAuthority: mitmAuthority,
            sslProxying: sslProxying
        )
        _ = try await proxy.start()
        cleanups.append { Task { await proxy.stop() } }
        return proxy
    }

    /// Verifies a matching HTTPS host is decrypted and recorded with TLS details.
    func testHTTPSDecryption() async throws {
        let serverAuthority = try makeAuthority()
        let mitmAuthority = try makeAuthority()
        let server = try await makeServer(serverAuthority: serverAuthority) { _ in
            TestResponse(
                status: .ok,
                headers: [("Content-Type", "application/json")],
                body: Data("{\"message\":\"hello over https\"}".utf8)
            )
        }
        let mitmInfo = try mitmAuthority.ensureCA()
        let mitmPEM = try writePEM(mitmInfo.pem)

        let store = FlowStore()
        let sslProxying = SSLProxyingRulesStore(
            configuration: SSLProxyingConfiguration(include: [SSLProxyingRule(pattern: "localhost")])
        )
        let proxy = try await makeProxy(
            store: store,
            serverAuthority: serverAuthority,
            mitmAuthority: mitmAuthority,
            sslProxying: sslProxying
        )
        let proxyPort = try XCTUnwrap(proxy.port)

        let result = try runCurl(
            proxyPort: proxyPort,
            url: "https://localhost:\(server.port)/hello",
            cacertPath: mitmPEM
        )
        XCTAssertEqual(result.status, 0, "curl failed: \(result.error)")
        XCTAssertTrue(result.output.contains("hello over https"), "Unexpected output: \(result.output)")

        let flow = try await waitForCompletedFlow(store: store)
        XCTAssertEqual(flow.state, .completed)
        XCTAssertEqual(flow.transport, .httpsDecrypted)
        XCTAssertEqual(flow.request.method, "GET")
        XCTAssertEqual(flow.request.url, "https://localhost:\(server.port)/hello")
        XCTAssertEqual(flow.response?.status, 200)
        XCTAssertEqual(flow.response?.body?.text(), "{\"message\":\"hello over https\"}")
        XCTAssertNotNil(flow.timing.tls)
        XCTAssertNotNil(flow.connection.tlsVersion)
        XCTAssertTrue(flow.connection.certificateSubject?.contains("localhost") ?? false)
        XCTAssertNotNil(flow.connection.certificateExpiry)
    }

    /// Verifies HTTPS is tunnelled as CONNECT when decryption is disabled.
    func testHTTPSDecryptionDisabledTunnels() async throws {
        let serverAuthority = try makeAuthority()
        let mitmAuthority = try makeAuthority()
        let server = try await makeServer(serverAuthority: serverAuthority) { _ in
            TestResponse(status: .ok, body: Data("tunnelled".utf8))
        }
        let serverCAInfo = try serverAuthority.ensureCA()
        let serverPEM = try writePEM(serverCAInfo.pem)

        let store = FlowStore()
        let sslProxying = SSLProxyingRulesStore(
            configuration: SSLProxyingConfiguration(include: [SSLProxyingRule(pattern: "localhost")])
        )
        let proxy = try await makeProxy(
            store: store,
            serverAuthority: serverAuthority,
            mitmAuthority: mitmAuthority,
            sslProxying: sslProxying,
            isDecryptionEnabled: false
        )
        let proxyPort = try XCTUnwrap(proxy.port)

        let result = try runCurl(
            proxyPort: proxyPort,
            url: "https://localhost:\(server.port)/hello",
            cacertPath: serverPEM
        )
        XCTAssertEqual(result.status, 0, "curl failed: \(result.error)")
        XCTAssertTrue(result.output.contains("tunnelled"), "Unexpected output: \(result.output)")

        let flow = try await waitForCompletedFlow(store: store)
        XCTAssertEqual(flow.transport, .httpsTunnelled)
        XCTAssertEqual(flow.request.method, "CONNECT")
    }

    /// Verifies hosts with no matching include rule are tunnelled instead of decrypted.
    func testHTTPSUnmatchedHostTunnels() async throws {
        let serverAuthority = try makeAuthority()
        let mitmAuthority = try makeAuthority()
        let server = try await makeServer(serverAuthority: serverAuthority) { _ in
            TestResponse(status: .ok, body: Data("tunnelled".utf8))
        }
        let serverCAInfo = try serverAuthority.ensureCA()
        let serverPEM = try writePEM(serverCAInfo.pem)

        let store = FlowStore()
        let sslProxying = SSLProxyingRulesStore(configuration: SSLProxyingConfiguration())
        let proxy = try await makeProxy(
            store: store,
            serverAuthority: serverAuthority,
            mitmAuthority: mitmAuthority,
            sslProxying: sslProxying
        )
        let proxyPort = try XCTUnwrap(proxy.port)

        let result = try runCurl(
            proxyPort: proxyPort,
            url: "https://localhost:\(server.port)/hello",
            cacertPath: serverPEM
        )
        XCTAssertEqual(result.status, 0, "curl failed: \(result.error)")
        XCTAssertTrue(result.output.contains("tunnelled"), "Unexpected output: \(result.output)")

        let flow = try await waitForCompletedFlow(store: store)
        XCTAssertEqual(flow.transport, .httpsTunnelled)
        XCTAssertEqual(flow.request.method, "CONNECT")
        XCTAssertEqual(flow.response?.status, 200)
    }

    /// Verifies an exclude rule wins over a wildcard include rule.
    func testHTTPSExcludeWins() async throws {
        let serverAuthority = try makeAuthority()
        let mitmAuthority = try makeAuthority()
        let server = try await makeServer(serverAuthority: serverAuthority) { _ in
            TestResponse(status: .ok, body: Data("excluded".utf8))
        }
        let serverCAInfo = try serverAuthority.ensureCA()
        let serverPEM = try writePEM(serverCAInfo.pem)

        let store = FlowStore()
        let sslProxying = SSLProxyingRulesStore(
            configuration: SSLProxyingConfiguration(
                include: [SSLProxyingRule(pattern: "*")],
                exclude: [SSLProxyingRule(pattern: "localhost")]
            )
        )
        let proxy = try await makeProxy(
            store: store,
            serverAuthority: serverAuthority,
            mitmAuthority: mitmAuthority,
            sslProxying: sslProxying
        )
        let proxyPort = try XCTUnwrap(proxy.port)

        let result = try runCurl(
            proxyPort: proxyPort,
            url: "https://localhost:\(server.port)/hello",
            cacertPath: serverPEM
        )
        XCTAssertEqual(result.status, 0, "curl failed: \(result.error)")
        XCTAssertTrue(result.output.contains("excluded"), "Unexpected output: \(result.output)")

        let flow = try await waitForCompletedFlow(store: store)
        XCTAssertEqual(flow.transport, .httpsTunnelled)
    }

    /// Verifies an untrusted upstream certificate fails the flow with a TLS error.
    func testHTTPSInvalidServerCertificateFails() async throws {
        let serverAuthority = try makeAuthority()
        let untrustedAuthority = try makeAuthority()
        let mitmAuthority = try makeAuthority()
        // The server uses a certificate from a CA the proxy does not trust.
        let server = try await makeServer(serverAuthority: untrustedAuthority) { _ in
            TestResponse(status: .ok, body: Data("should not arrive".utf8))
        }
        let mitmInfo = try mitmAuthority.ensureCA()
        let mitmPEM = try writePEM(mitmInfo.pem)

        let store = FlowStore()
        let sslProxying = SSLProxyingRulesStore(
            configuration: SSLProxyingConfiguration(include: [SSLProxyingRule(pattern: "localhost")])
        )
        let proxy = try await makeProxy(
            store: store,
            serverAuthority: serverAuthority,
            mitmAuthority: mitmAuthority,
            sslProxying: sslProxying
        )
        let proxyPort = try XCTUnwrap(proxy.port)

        let result = try runCurl(
            proxyPort: proxyPort,
            url: "https://localhost:\(server.port)/hello",
            cacertPath: mitmPEM
        )
        XCTAssertTrue(result.output.contains("TLS error"), "Expected a TLS error, got: \(result.output) \(result.error)")

        let flow = try await waitForCompletedFlow(store: store)
        XCTAssertEqual(flow.state, .failed)
        XCTAssertTrue(flow.error?.contains("TLS error") ?? false, "Unexpected error: \(flow.error ?? "nil")")
    }

    /// Verifies a client that does not trust the TrafficLens CA rejects the generated host certificate.
    func testHTTPSClientRejectsGeneratedCertificate() async throws {
        let serverAuthority = try makeAuthority()
        let mitmAuthority = try makeAuthority()
        let server = try await makeServer(serverAuthority: serverAuthority) { _ in
            TestResponse(status: .ok, body: Data("should not arrive".utf8))
        }
        let serverCAInfo = try serverAuthority.ensureCA()
        let serverPEM = try writePEM(serverCAInfo.pem)

        let store = FlowStore()
        let sslProxying = SSLProxyingRulesStore(
            configuration: SSLProxyingConfiguration(include: [SSLProxyingRule(pattern: "localhost")])
        )
        let proxy = try await makeProxy(
            store: store,
            serverAuthority: serverAuthority,
            mitmAuthority: mitmAuthority,
            sslProxying: sslProxying
        )
        let proxyPort = try XCTUnwrap(proxy.port)

        // The client trusts only the real server CA, not the TrafficLens CA, so
        // it rejects the generated host certificate (like certificate pinning).
        let result = try runCurl(
            proxyPort: proxyPort,
            url: "https://localhost:\(server.port)/hello",
            cacertPath: serverPEM
        )
        XCTAssertNotEqual(result.status, 0, "curl should reject the generated certificate")

        let flow = try await waitForCompletedFlow(store: store)
        XCTAssertEqual(flow.state, .failed)
        XCTAssertTrue(flow.error?.contains("TLS handshake with the client failed") ?? false, "Unexpected error: \(flow.error ?? "nil")")
    }
}
