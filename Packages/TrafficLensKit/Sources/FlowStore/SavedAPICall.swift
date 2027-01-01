//
//  SavedAPICall.swift
//  FlowStore
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import os

/// A snapshot of a captured request/response saved to disk by the user.
public struct SavedAPICall: Identifiable, Codable, Sendable {
    /// Unique identifier, also used as the file name on disk.
    public let id: UUID
    /// When the call was saved.
    public let savedAt: Date
    /// User-visible name of the saved call.
    public let name: String
    /// Snapshot of the saved exchange with bodies inlined.
    public let flow: Flow

    /// Creates a saved call.
    /// - Parameters:
    ///   - id: Unique identifier.
    ///   - savedAt: Save timestamp.
    ///   - name: User-visible name.
    ///   - flow: The flow snapshot.
    public init(id: UUID = UUID(), savedAt: Date = Date(), name: String, flow: Flow) {
        self.id = id
        self.savedAt = savedAt
        self.name = name
        self.flow = flow
    }
}

/// Persists saved API calls as one JSON file per call. Bodies are inlined
/// before writing so the snapshot survives temporary-file cleanup.
public final class SavedAPICallStore: @unchecked Sendable {
    /// Directory containing the per-call JSON files.
    private let directory: URL
    /// Locked list of saved calls, newest first.
    private let state = OSAllocatedUnfairLock(initialState: [SavedAPICall]())

    /// Creates a store and loads any previously saved calls.
    /// - Parameter directory: Directory to read and write; defaults to `defaultDirectoryURL`.
    public init(directory: URL? = nil) {
        self.directory = directory ?? Self.defaultDirectoryURL
        load()
    }

    /// Application Support location used when no directory is supplied.
    public static var defaultDirectoryURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("TrafficLens", isDirectory: true)
            .appendingPathComponent("Saved Requests", isDirectory: true)
    }

    /// Snapshot of the loaded calls, newest first.
    public var calls: [SavedAPICall] {
        state.withLock { $0 }
    }

    /// Reloads every JSON file in the directory, replacing the in-memory list.
    public func load() {
        let fileManager = FileManager.default
        guard let urls = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            state.withLock { $0 = [] }
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var loaded: [SavedAPICall] = []
        for url in urls where url.pathExtension.lowercased() == "json" {
            guard let data = try? Data(contentsOf: url),
                  let call = try? decoder.decode(SavedAPICall.self, from: data) else { continue }
            loaded.append(call)
        }
        loaded.sort { $0.savedAt > $1.savedAt }
        let snapshot = loaded
        state.withLock { $0 = snapshot }
    }

    /// Snapshot a flow to a JSON file and prepend it to the in-memory list.
    /// - Parameters:
    ///   - flow: The flow to save; bodies are converted to inline storage.
    ///   - name: Display name; defaults to the request method and path.
    /// - Returns: The saved call, or `nil` when encoding or writing fails.
    @discardableResult
    public func save(flow: Flow, name: String? = nil) -> SavedAPICall? {
        let call = SavedAPICall(name: name ?? Self.defaultName(for: flow), flow: Self.inliningBodies(flow))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(call) else { return nil }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = fileURL(for: call.id)
        guard (try? data.write(to: url, options: .atomic)) != nil else { return nil }
        state.withLock { $0.insert(call, at: 0) }
        return call
    }

    /// Deletes the stored file and removes the call from the in-memory list.
    /// - Parameter id: Identifier of the call to delete.
    public func delete(id: UUID) {
        try? FileManager.default.removeItem(at: fileURL(for: id))
        state.withLock { $0.removeAll { $0.id == id } }
    }

    /// Location of the JSON file for a saved call.
    /// - Parameter id: Identifier of the call.
    /// - Returns: The file URL inside the storage directory.
    public func fileURL(for id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).json")
    }

    /// Builds a default display name from the request method and URL path.
    private static func defaultName(for flow: Flow) -> String {
        "\(flow.request.method) \(flow.path)"
    }

    /// Returns a copy of the flow with any file-backed bodies replaced by inline data.
    private static func inliningBodies(_ flow: Flow) -> Flow {
        var copy = flow
        if let body = copy.request.body, let data = body.data() {
            copy.request.body = .inline(data)
        }
        if let body = copy.response?.body, let data = body.data() {
            copy.response?.body = .inline(data)
        }
        return copy
    }
}
