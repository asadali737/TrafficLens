//
//  FormattersTests.swift
//  TrafficLensTests
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import Testing
@testable import TrafficLens

struct FormattersTests {
    @Test func bytesFormatsBytesKilobytesAndMegabytes() {
        #expect(Formatters.bytes(512) == "512 B")
        #expect(Formatters.bytes(2048) == "2.0 KB")
        #expect(Formatters.bytes(2 * 1024 * 1024) == "2.0 MB")
    }

    @Test func durationFormatsMillisecondsAndSeconds() {
        #expect(Formatters.duration(nil) == "—")
        #expect(Formatters.duration(0.25) == "250 ms")
        #expect(Formatters.duration(1.5) == "1.50 s")
    }

    @Test func stateAndTransportTitlesAreUserFacing() {
        #expect(Formatters.stateTitle(.pending) == "Pending")
        #expect(Formatters.stateTitle(.completed) == "Completed")
        #expect(Formatters.stateTitle(.failed) == "Failed")
        #expect(Formatters.transportTitle(.http) == "HTTP")
        #expect(Formatters.transportTitle(.httpsDecrypted) == "HTTPS (decrypted)")
    }
}
