//
//  DNSResolver.swift
//  ProxyCore
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import NIOCore
import Darwin

/// Resolves a host to all usable socket addresses. Runs on a thread pool, never
/// on an event loop.
public enum DNSResolver {
    /// Resolves a host to socket addresses, accepting literal IP addresses as-is.
    /// - Parameters:
    ///   - host: Host name or IP address to resolve.
    ///   - port: Port applied to every returned address.
    /// - Returns: All usable addresses, IPv4 and IPv6.
    /// - Throws: `ProxyError.dnsFailure` when the lookup fails or returns no addresses.
    public static func resolve(host: String, port: Int) throws -> [SocketAddress] {
        if let address = try? SocketAddress(ipAddress: host, port: port) {
            return [address]
        }
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        hints.ai_protocol = IPPROTO_TCP
        var result: UnsafeMutablePointer<addrinfo>?
        let status = getaddrinfo(host, String(port), &hints, &result)
        guard status == 0, let first = result else {
            let detail = String(cString: gai_strerror(status))
            throw ProxyError.dnsFailure(host: host, detail: detail)
        }
        defer { freeaddrinfo(first) }

        var addresses: [SocketAddress] = []
        var current: UnsafeMutablePointer<addrinfo>? = first
        while let info = current {
            let ai = info.pointee
            if let addr = ai.ai_addr {
                switch ai.ai_family {
                case AF_INET:
                    let sin = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
                    addresses.append(SocketAddress(sin))
                case AF_INET6:
                    let sin6 = addr.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee }
                    addresses.append(SocketAddress(sin6))
                default:
                    break
                }
            }
            current = ai.ai_next
        }
        guard !addresses.isEmpty else {
            throw ProxyError.dnsFailure(host: host, detail: "No addresses returned")
        }
        return addresses
    }
}
