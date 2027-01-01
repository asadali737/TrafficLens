//
//  SavedAPICallTests.swift
//  FlowStoreTests
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import Testing
import FlowStore

/// Builds a flow for saved API call tests.
/// - Parameters:
///   - id: Flow identifier.
///   - url: Request URL.
///   - body: Optional request body storage.
/// - Returns: A completed flow with a JSON request and response.
private func makeSavedFlow(
    id: Int = 1,
    url: String = "https://api.example.com/v1/orders?page=2",
    body: BodyStorage? = nil
) -> Flow {
    Flow(
        id: id,
        clientApp: "Safari",
        state: .completed,
        transport: .httpsDecrypted,
        request: RecordedRequest(
            method: "POST",
            url: url,
            protocolVersion: "HTTP/1.1",
            headers: [HeaderField(name: "Content-Type", value: "application/json")],
            body: body,
            bodySize: body?.size ?? 0
        ),
        response: RecordedResponse(
            status: 201,
            reason: "Created",
            protocolVersion: "HTTP/1.1",
            headers: [HeaderField(name: "Content-Type", value: "application/json")],
            body: .inline(Data("{\"id\":42}".utf8)),
            bodySize: 9
        ),
        timing: FlowTiming(start: Date(), end: Date().addingTimeInterval(0.2)),
        connection: ConnectionInfo(remoteHost: "api.example.com", remotePort: 443),
        bytesSent: 120,
        bytesReceived: 240
    )
}

/// Creates a unique temporary directory that the caller removes.
/// - Returns: URL of the created directory.
/// - Throws: An error when the directory cannot be created.
private func makeSavedTempDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("SavedAPICallTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

// MARK: - Defaults

@Test func defaultDirectoryURLPointsAtApplicationSupport() {
    let url = SavedAPICallStore.defaultDirectoryURL
    #expect(url.lastPathComponent == "Saved Requests")
    #expect(url.deletingLastPathComponent().lastPathComponent == "TrafficLens")
    #expect(url.path.contains("Application Support"), "Default directory should live in Application Support")
}

@Test func initWithoutDirectoryUsesTheDefaultDirectory() {
    let store = SavedAPICallStore()
    let id = UUID()
    #expect(store.fileURL(for: id) == SavedAPICallStore.defaultDirectoryURL.appendingPathComponent("\(id.uuidString).json"))
}

@Test func initWithCustomDirectoryUsesThatDirectory() throws {
    let directory = try makeSavedTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }

    let store = SavedAPICallStore(directory: directory)
    let id = UUID()
    #expect(store.fileURL(for: id) == directory.appendingPathComponent("\(id.uuidString).json"))
    #expect(store.calls.isEmpty)
}

@Test func initWithMissingDirectoryLoadsNoCalls() throws {
    let directory = try makeSavedTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let missing = directory.appendingPathComponent("missing", isDirectory: true)

    let store = SavedAPICallStore(directory: missing)
    #expect(store.calls.isEmpty)
}

// MARK: - Loading

@Test func loadSortsCallsBySavedAtDescending() throws {
    let directory = try makeSavedTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }

    let base = Date(timeIntervalSince1970: 1_700_000_000)
    let oldest = SavedAPICall(savedAt: base, name: "Oldest", flow: makeSavedFlow(id: 1))
    let middle = SavedAPICall(savedAt: base.addingTimeInterval(60), name: "Middle", flow: makeSavedFlow(id: 2))
    let newest = SavedAPICall(savedAt: base.addingTimeInterval(120), name: "Newest", flow: makeSavedFlow(id: 3))

    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    for call in [oldest, newest, middle] {
        let data = try encoder.encode(call)
        try data.write(to: directory.appendingPathComponent("\(call.id.uuidString).json"))
    }

    let store = SavedAPICallStore(directory: directory)
    #expect(store.calls.map(\.name) == ["Newest", "Middle", "Oldest"], "Calls should load newest first")
}

@Test func loadIgnoresNonJSONFilesAndCorruptJSON() throws {
    let directory = try makeSavedTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }

    let call = SavedAPICall(savedAt: Date(timeIntervalSince1970: 1_700_000_000), name: "Valid", flow: makeSavedFlow())
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    try encoder.encode(call).write(to: directory.appendingPathComponent("\(call.id.uuidString).json"))
    try Data("not json".utf8).write(to: directory.appendingPathComponent("broken.json"))
    try Data("ignored".utf8).write(to: directory.appendingPathComponent("notes.txt"))

    let store = SavedAPICallStore(directory: directory)
    #expect(store.calls.map(\.name) == ["Valid"])
}

@Test func loadReplacesInMemoryCalls() throws {
    let directory = try makeSavedTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }

    let store = SavedAPICallStore(directory: directory)
    let saved = try #require(store.save(flow: makeSavedFlow(), name: "Saved"))
    #expect(store.calls.count == 1)

    try FileManager.default.removeItem(at: store.fileURL(for: saved.id))
    store.load()
    #expect(store.calls.isEmpty, "Reloading should drop calls whose files were removed")
}

// MARK: - Saving

@Test func saveUsesDefaultNameFromMethodAndPath() throws {
    let directory = try makeSavedTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }

    let store = SavedAPICallStore(directory: directory)
    let saved = try #require(store.save(flow: makeSavedFlow()))
    #expect(saved.name == "POST /v1/orders")
    #expect(store.calls.map(\.id) == [saved.id])
}

@Test func savePrependsNewestCallFirst() throws {
    let directory = try makeSavedTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }

    let store = SavedAPICallStore(directory: directory)
    let first = try #require(store.save(flow: makeSavedFlow(id: 1), name: "First"))
    let second = try #require(store.save(flow: makeSavedFlow(id: 2), name: "Second"))
    #expect(store.calls.map(\.id) == [second.id, first.id])
}

@Test func deleteRemovesCallFromMemoryAndDisk() throws {
    let directory = try makeSavedTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }

    let store = SavedAPICallStore(directory: directory)
    let saved = try #require(store.save(flow: makeSavedFlow(), name: "Saved"))
    store.delete(id: saved.id)
    #expect(store.calls.isEmpty)
    #expect(FileManager.default.fileExists(atPath: store.fileURL(for: saved.id).path) == false)
}

@Test func deleteUnknownIdentifierIsHarmless() throws {
    let directory = try makeSavedTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }

    let store = SavedAPICallStore(directory: directory)
    let saved = try #require(store.save(flow: makeSavedFlow(), name: "Saved"))
    store.delete(id: UUID())
    #expect(store.calls.map(\.id) == [saved.id])
}
