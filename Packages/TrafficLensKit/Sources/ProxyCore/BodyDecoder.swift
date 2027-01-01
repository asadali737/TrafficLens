//
//  BodyDecoder.swift
//  ProxyCore
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import Compression
import zlib

/// Decodes compressed bodies for display only. The original bytes are always kept
/// for forwarding and replay.
public enum BodyDecoder {
    /// Decodes a body according to a `Content-Encoding` header value.
    /// Returns nil when the encoding is unknown or the data is corrupt.
    /// - Parameters:
    ///   - data: The encoded body bytes.
    ///   - contentEncoding: The `Content-Encoding` header value, possibly a list.
    /// - Returns: The decoded bytes, or `nil` when decoding fails.
    public static func decode(data: Data, contentEncoding: String) -> Data? {
        let encodings = contentEncoding
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        guard !encodings.isEmpty else { return data }
        var result = data
        for encoding in encodings.reversed() {
            switch encoding {
            case "identity":
                continue
            case "gzip", "x-gzip":
                guard let decoded = inflateZlib(result, windowBits: 15 + 16) else { return nil }
                result = decoded
            case "deflate":
                // Servers send either a zlib-wrapped stream or raw deflate.
                guard let decoded = inflateZlib(result, windowBits: 15 + 32) ?? inflateZlib(result, windowBits: -15) else {
                    return nil
                }
                result = decoded
            case "br":
                guard let decoded = brotliDecode(result) else { return nil }
                result = decoded
            default:
                return nil
            }
        }
        return result
    }

    /// Decodes using the `Content-Encoding` header of a response, if present.
    /// - Parameters:
    ///   - data: The encoded body bytes.
    ///   - headers: Response headers to search for `Content-Encoding`.
    /// - Returns: The decoded bytes, the original bytes when no header is present,
    ///   or `nil` when decoding fails.
    public static func decode(data: Data, headers: [(name: String, value: String)]) -> Data? {
        guard let encoding = headers.first(where: { $0.name.caseInsensitiveCompare("Content-Encoding") == .orderedSame })?.value else {
            return data
        }
        return decode(data: data, contentEncoding: encoding)
    }

    // MARK: - zlib (gzip and deflate)

    /// Inflates a zlib stream using the given window size.
    /// - Parameters:
    ///   - data: The compressed bytes.
    ///   - windowBits: zlib window size, including the gzip or auto-detect flags.
    /// - Returns: The inflated bytes, or `nil` when the stream is invalid.
    private static func inflateZlib(_ data: Data, windowBits: Int32) -> Data? {
        guard !data.isEmpty else { return nil }
        var stream = z_stream()
        let initResult = inflateInit2_(&stream, windowBits, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard initResult == Z_OK else { return nil }
        defer { inflateEnd(&stream) }

        let chunkSize = 64 * 1024
        var chunk = [UInt8](repeating: 0, count: chunkSize)
        var output = Data()

        let ok: Bool = data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return false }
            stream.next_in = UnsafeMutablePointer(mutating: base)
            stream.avail_in = uInt(data.count)
            while true {
                let status: Int32 = chunk.withUnsafeMutableBytes { outRaw in
                    stream.next_out = outRaw.bindMemory(to: UInt8.self).baseAddress
                    stream.avail_out = uInt(chunkSize)
                    return inflate(&stream, Z_NO_FLUSH)
                }
                let produced = chunkSize - Int(stream.avail_out)
                if produced > 0 {
                    output.append(contentsOf: chunk[0..<produced])
                }
                if status == Z_STREAM_END {
                    return true
                }
                if status != Z_OK {
                    return false
                }
                if stream.avail_in == 0 && produced == 0 {
                    return false
                }
            }
        }
        return ok ? output : nil
    }

    // MARK: - Brotli

    /// Decompresses a Brotli stream using the system compression framework.
    /// - Parameter data: The compressed bytes.
    /// - Returns: The decompressed bytes, or `nil` when the stream is invalid.
    private static func brotliDecode(_ data: Data) -> Data? {
        guard !data.isEmpty else { return nil }
        // The imported C struct has non-optional pointers; compression_stream_init
        // overwrites them, so a one-byte placeholder is enough.
        let placeholder = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
        defer { placeholder.deallocate() }
        var stream = compression_stream(dst_ptr: placeholder, dst_size: 0, src_ptr: UnsafePointer(placeholder), src_size: 0, state: nil)
        let initStatus = compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_BROTLI)
        guard initStatus == COMPRESSION_STATUS_OK else { return nil }
        defer { compression_stream_destroy(&stream) }

        let chunkSize = 64 * 1024
        let destination = UnsafeMutablePointer<UInt8>.allocate(capacity: chunkSize)
        defer { destination.deallocate() }
        var output = Data()

        let ok: Bool = data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return false }
            stream.src_ptr = base
            stream.src_size = data.count
            while true {
                stream.dst_ptr = destination
                stream.dst_size = chunkSize
                let status = compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let produced = chunkSize - stream.dst_size
                if produced > 0 {
                    output.append(destination, count: produced)
                }
                switch status {
                case COMPRESSION_STATUS_OK:
                    if stream.src_size == 0 && produced == 0 {
                        return false
                    }
                    continue
                case COMPRESSION_STATUS_END:
                    return true
                default:
                    return false
                }
            }
        }
        return ok ? output : nil
    }
}
