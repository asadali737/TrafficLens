//
//  BodyStorageTests.swift
//  FlowStoreTests
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import Testing
import FlowStore

/// A minimal `ByteBufferLike` used to exercise the buffer append overload.
private struct StubBuffer: ByteBufferLike {
    let data: Data
}

/// Creates a unique temporary directory that the caller removes.
/// - Returns: URL of the created directory.
/// - Throws: An error when the directory cannot be created.
private func makeBodyTempDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("BodyStorageTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

// MARK: - BodyStorage

@Test func inlineBodyReportsSizeAndData() {
    let storage = BodyStorage.inline(Data("hello".utf8))
    #expect(storage.size == 5)
    #expect(storage.isFileBacked == false)
    #expect(storage.fileURL == nil)
    #expect(storage.data() == Data("hello".utf8))
    #expect(storage.text() == "hello")
    #expect(storage.lossyText() == "hello")
}

@Test func fileBackedBodyReportsSizeAndReadsFromDisk() throws {
    let directory = try makeBodyTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("body.txt")
    try Data("file body".utf8).write(to: file)

    let storage = BodyStorage.file(file, size: 9)
    #expect(storage.size == 9)
    #expect(storage.isFileBacked)
    #expect(storage.fileURL == file)
    #expect(storage.data() == Data("file body".utf8))
    #expect(storage.text() == "file body")
    #expect(storage.lossyText() == "file body")
}

@Test func fileBackedBodyReturnsNilWhenFileIsMissing() {
    let missing = URL(fileURLWithPath: "/tmp/trafficlens-missing-\(UUID().uuidString).bin")
    let storage = BodyStorage.file(missing, size: 12)
    #expect(storage.size == 12)
    #expect(storage.data() == nil)
    #expect(storage.text() == nil)
    #expect(storage.lossyText() == nil)
}

@Test func lossyTextReplacesInvalidUTF8WhileTextReturnsNil() {
    let storage = BodyStorage.inline(Data([0x41, 0xFF, 0x42]))
    #expect(storage.text() == nil, "Invalid UTF-8 should not decode as strict text")
    let lossy = storage.lossyText()
    #expect(lossy?.contains("A") == true)
    #expect(lossy?.contains("B") == true)
    #expect(lossy?.contains("\u{FFFD}") == true)
}

@Test func removingFileDeletesBackingFile() throws {
    let directory = try makeBodyTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("body.bin")
    try Data("bytes".utf8).write(to: file)

    let storage = BodyStorage.file(file, size: 5)
    storage.removingFile()
    #expect(FileManager.default.fileExists(atPath: file.path) == false)
}

@Test func removingFileLeavesInlineBodiesUntouched() {
    let storage = BodyStorage.inline(Data("inline".utf8))
    storage.removingFile()
    #expect(storage.data() == Data("inline".utf8))
}

// MARK: - Codable

@Test func decodingUnknownKindThrowsDataCorrupted() {
    let json = Data("{\"kind\":\"mystery\"}".utf8)
    #expect(throws: DecodingError.self) {
        _ = try JSONDecoder().decode(BodyStorage.self, from: json)
    }
}

@Test func decodingUnknownKindReportsTheKindKey() {
    let json = Data("{\"kind\":\"mystery\"}".utf8)
    do {
        _ = try JSONDecoder().decode(BodyStorage.self, from: json)
        Issue.record("Decoding an unknown body storage kind should throw")
    } catch let error as DecodingError {
        guard case .dataCorrupted(let context) = error else {
            Issue.record("Expected dataCorrupted, got \(error)")
            return
        }
        #expect(context.debugDescription == "Unknown body storage kind")
    } catch {
        Issue.record("Unexpected error: \(error)")
    }
}

@Test func fileBackedBodyRoundTripsThroughJSON() throws {
    let storage = BodyStorage.file(URL(fileURLWithPath: "/tmp/example.bin"), size: 42)
    let decoded = try JSONDecoder().decode(BodyStorage.self, from: try JSONEncoder().encode(storage))
    #expect(decoded == storage)
}

// MARK: - FlowTemporaryStorage

@Test func temporaryStorageDirectoryIsCreatedOnAccess() {
    let directory = FlowTemporaryStorage.directory
    var isDirectory: ObjCBool = false
    #expect(FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory))
    #expect(isDirectory.boolValue)
    #expect(directory.lastPathComponent == "TrafficLens")
}

@Test func removeAllDeletesTheSharedTemporaryDirectory() {
    let directory = FlowTemporaryStorage.directory
    #expect(FileManager.default.fileExists(atPath: directory.path))
    FlowTemporaryStorage.removeAll()
    #expect(FileManager.default.fileExists(atPath: directory.path) == false)
    // Recreate so later tests still find the shared directory.
    _ = FlowTemporaryStorage.directory
}

// MARK: - FlowStore temporary files

@Test func cleanupTemporaryFilesRecreatesTheBodyDirectory() throws {
    let directory = try makeBodyTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let spilled = directory.appendingPathComponent("body.bin")
    try Data("spilled".utf8).write(to: spilled)

    let store = FlowStore(tempDirectory: directory)
    store.cleanupTemporaryFiles()

    var isDirectory: ObjCBool = false
    #expect(FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory))
    #expect(isDirectory.boolValue)
    #expect(FileManager.default.fileExists(atPath: spilled.path) == false, "Cleanup should delete spilled bodies")
}

// MARK: - BodyAccumulator

@Test func accumulatorReportsByteCountAsBytesArrive() {
    let accumulator = BodyAccumulator(tempDirectory: FileManager.default.temporaryDirectory, threshold: 1_024)
    #expect(accumulator.byteCount == 0)
    accumulator.append(Data("hello".utf8))
    #expect(accumulator.byteCount == 5)
    accumulator.append(Data())
    #expect(accumulator.byteCount == 5, "Empty appends should not change the byte count")
    accumulator.append(Data(" world".utf8))
    #expect(accumulator.byteCount == 11)
    accumulator.discard()
}

@Test func accumulatorAppendsByteBufferLikeValues() throws {
    let accumulator = BodyAccumulator(tempDirectory: FileManager.default.temporaryDirectory, threshold: 1_024)
    accumulator.append(StubBuffer(data: Data("buffer".utf8)))
    #expect(accumulator.byteCount == 6)
    let storage = try #require(accumulator.finish())
    #expect(storage.data() == Data("buffer".utf8))
}

@Test func accumulatorReturnsNilWhenNothingWasAppended() {
    let accumulator = BodyAccumulator(tempDirectory: FileManager.default.temporaryDirectory, threshold: 1_024)
    #expect(accumulator.finish() == nil)
}

@Test func accumulatorSpillsToFileAboveThreshold() throws {
    let directory = try makeBodyTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }

    let accumulator = BodyAccumulator(tempDirectory: directory, threshold: 8)
    accumulator.append(Data("12345".utf8))
    accumulator.append(Data("67890".utf8))
    let storage = try #require(accumulator.finish())
    #expect(storage.isFileBacked)
    #expect(storage.size == 10)
    #expect(storage.data() == Data("1234567890".utf8))
    storage.removingFile()
}

@Test func accumulatorFallsBackToInlineWhenSpillDirectoryIsMissing() throws {
    let directory = try makeBodyTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let missing = directory.appendingPathComponent("does-not-exist", isDirectory: true)

    let accumulator = BodyAccumulator(tempDirectory: missing, threshold: 4)
    accumulator.append(Data("12345678".utf8))
    #expect(accumulator.byteCount == 8)
    let storage = try #require(accumulator.finish())
    #expect(storage.isFileBacked == false, "A failed spill should fall back to inline storage")
    #expect(storage.data() == Data("12345678".utf8))
}

@Test func accumulatorDiscardDeletesSpilledFileAndResetsCount() throws {
    let directory = try makeBodyTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }

    let accumulator = BodyAccumulator(tempDirectory: directory, threshold: 4)
    accumulator.append(Data("12345678".utf8))
    let spilled = try #require(accumulator.finish())
    let fileURL = try #require(spilled.fileURL)
    #expect(FileManager.default.fileExists(atPath: fileURL.path))

    accumulator.discard()
    #expect(accumulator.byteCount == 0)
    #expect(FileManager.default.fileExists(atPath: fileURL.path) == false)
}

@Test func accumulatorDiscardRemovesOpenSpillFile() throws {
    let directory = try makeBodyTempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }

    let accumulator = BodyAccumulator(tempDirectory: directory, threshold: 4)
    accumulator.append(Data("12345678".utf8))
    accumulator.discard()
    #expect(accumulator.byteCount == 0)
    let leftovers = try FileManager.default.contentsOfDirectory(atPath: directory.path)
    #expect(leftovers.isEmpty, "Discarding should delete the spilled body file")
}
