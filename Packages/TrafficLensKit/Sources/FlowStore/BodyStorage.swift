//
//  BodyStorage.swift
//  FlowStore
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation

/// Where a captured body lives. Small bodies stay in memory, bodies over the
/// threshold are written to a temporary file and deleted when the session ends.
public enum BodyStorage: Sendable, Hashable {
    case inline(Data)
    case file(URL, size: Int)

    public var size: Int {
        switch self {
        case .inline(let data):
            return data.count
        case .file(_, let size):
            return size
        }
    }

    public var isFileBacked: Bool {
        if case .file = self { return true }
        return false
    }

    public var fileURL: URL? {
        if case .file(let url, _) = self { return url }
        return nil
    }

    /// Reads the body. Returns nil when a file-backed body has disappeared.
    public func data() -> Data? {
        switch self {
        case .inline(let data):
            return data
        case .file(let url, _):
            return try? Data(contentsOf: url)
        }
    }

    public func text() -> String? {
        guard let data = data() else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Lossy text for search and display of unknown encodings.
    public func lossyText() -> String? {
        guard let data = data() else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    public func removingFile() {
        if case .file(let url, _) = self {
            try? FileManager.default.removeItem(at: url)
        }
    }
}

extension BodyStorage: Codable {
    private enum CodingKeys: String, CodingKey {
        case kind, data, path, size
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(String.self, forKey: .kind)
        switch kind {
        case "inline":
            let data = try container.decode(Data.self, forKey: .data)
            self = .inline(data)
        case "file":
            let path = try container.decode(String.self, forKey: .path)
            let size = try container.decode(Int.self, forKey: .size)
            self = .file(URL(fileURLWithPath: path), size: size)
        default:
            throw DecodingError.dataCorruptedError(forKey: .kind, in: container, debugDescription: "Unknown body storage kind")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .inline(let data):
            try container.encode("inline", forKey: .kind)
            try container.encode(data, forKey: .data)
        case .file(let url, let size):
            try container.encode("file", forKey: .kind)
            try container.encode(url.path, forKey: .path)
            try container.encode(size, forKey: .size)
        }
    }
}

/// Shared location for captured bodies that are too large to keep in memory.
public enum FlowTemporaryStorage {
    public static var directory: URL {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("TrafficLens", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    public static func removeAll() {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("TrafficLens", isDirectory: true)
        try? FileManager.default.removeItem(at: base)
    }
}

/// Collects body bytes as they stream past. Spills to a temporary file once the
/// body grows past `threshold` so large responses never sit in memory.
public final class BodyAccumulator {
    private let tempDirectory: URL
    private let threshold: Int
    private var inline = Data()
    private var fileURL: URL?
    private var handle: FileHandle?
    private var total = 0
    private var spillFailed = false

    public init(tempDirectory: URL = FlowTemporaryStorage.directory, threshold: Int = 1_048_576) {
        self.tempDirectory = tempDirectory
        self.threshold = threshold
    }

    public var byteCount: Int { total }

    public func append(_ data: Data) {
        guard !data.isEmpty else { return }
        total += data.count
        if fileURL == nil && total > threshold {
            spillToFile()
        }
        if let handle {
            do {
                try handle.write(contentsOf: data)
            } catch {
                spillFailed = true
            }
        } else {
            inline.append(data)
        }
    }

    public func append(_ buffer: ByteBufferLike) {
        append(buffer.data)
    }

    private func spillToFile() {
        let url = tempDirectory.appendingPathComponent("body-\(UUID().uuidString).bin")
        guard FileManager.default.createFile(atPath: url.path, contents: nil),
              let handle = try? FileHandle(forWritingTo: url) else {
            spillFailed = true
            return
        }
        self.fileURL = url
        self.handle = handle
        if !inline.isEmpty {
            do {
                try handle.write(contentsOf: inline)
            } catch {
                spillFailed = true
            }
            inline.removeAll(keepingCapacity: false)
        }
    }

    /// Returns the finished body, or nil when nothing was captured.
    public func finish() -> BodyStorage? {
        guard total > 0 else {
            discard()
            return nil
        }
        if let fileURL, let handle {
            try? handle.close()
            self.handle = nil
            if spillFailed {
                // Fall back to whatever we can still read from the file.
                let data = (try? Data(contentsOf: fileURL)) ?? Data()
                try? FileManager.default.removeItem(at: fileURL)
                self.fileURL = nil
                return data.isEmpty ? nil : .inline(data)
            }
            return .file(fileURL, size: total)
        }
        let data = inline
        inline.removeAll(keepingCapacity: false)
        return .inline(data)
    }

    public func discard() {
        try? handle?.close()
        handle = nil
        if let fileURL {
            try? FileManager.default.removeItem(at: fileURL)
        }
        fileURL = nil
        inline.removeAll(keepingCapacity: false)
        total = 0
    }
}

/// Minimal byte-buffer abstraction so FlowStore does not depend on SwiftNIO.
public protocol ByteBufferLike {
    var data: Data { get }
}
