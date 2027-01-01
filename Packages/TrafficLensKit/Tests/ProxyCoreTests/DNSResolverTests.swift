//
//  DNSResolverTests.swift
//  ProxyCoreTests
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import NIOCore
import Testing
@testable import ProxyCore

struct DNSResolverTests {
    @Test func resolveReturnsAddressesForLocalhost() throws {
        let addresses = try DNSResolver.resolve(host: "localhost", port: 80)
        #expect(addresses.isEmpty == false, "localhost must resolve to at least one address")
    }

    @Test func resolveThrowsForInvalidHost() {
        #expect(throws: ProxyError.self) {
            try DNSResolver.resolve(host: "this-host-definitely-does-not-exist-12345.invalid", port: 80)
        }
    }
}
