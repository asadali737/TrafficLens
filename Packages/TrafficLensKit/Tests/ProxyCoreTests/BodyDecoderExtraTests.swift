//
//  BodyDecoderExtraTests.swift
//  ProxyCoreTests
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import Testing
@testable import ProxyCore

struct BodyDecoderExtraTests {
    // MARK: - decode(data:headers:)

    @Test func decodeReturnsOriginalDataWhenNoContentEncodingHeader() {
        let data = Data("hello".utf8)
        let headers: [(name: String, value: String)] = [("Content-Type", "text/plain")]
        #expect(BodyDecoder.decode(data: data, headers: headers) == data)
    }

    @Test func decodeReturnsOriginalDataForIdentityEncoding() {
        let data = Data("hello".utf8)
        let headers: [(name: String, value: String)] = [("Content-Encoding", "identity")]
        #expect(BodyDecoder.decode(data: data, headers: headers) == data)
    }

    @Test func decodeHandlesGzip() {
        let original = Data("hello world".utf8)
        let compressed = gzipCompress(original)
        let headers: [(name: String, value: String)] = [("Content-Encoding", "gzip")]
        let decoded = BodyDecoder.decode(data: compressed, headers: headers)
        #expect(decoded == original)
    }

    @Test func decodeHandlesDeflate() {
        let original = Data("hello world".utf8)
        let compressed = zlibCompress(original, windowBits: 15)
        let headers: [(name: String, value: String)] = [("Content-Encoding", "deflate")]
        let decoded = BodyDecoder.decode(data: compressed, headers: headers)
        #expect(decoded == original)
    }

    @Test func decodeHandlesBrotli() {
        let original = Data("hello world".utf8)
        guard let compressed = brotliCompress(original) else {
            return // brotli not available
        }
        let headers: [(name: String, value: String)] = [("Content-Encoding", "br")]
        let decoded = BodyDecoder.decode(data: compressed, headers: headers)
        #expect(decoded == original)
    }

    @Test func decodeReturnsNilForCorruptGzip() {
        let data = Data("not gzip".utf8)
        let headers: [(name: String, value: String)] = [("Content-Encoding", "gzip")]
        #expect(BodyDecoder.decode(data: data, headers: headers) == nil)
    }

    @Test func decodeReturnsNilForCorruptDeflate() {
        let data = Data("not deflate".utf8)
        let headers: [(name: String, value: String)] = [("Content-Encoding", "deflate")]
        #expect(BodyDecoder.decode(data: data, headers: headers) == nil)
    }
}
