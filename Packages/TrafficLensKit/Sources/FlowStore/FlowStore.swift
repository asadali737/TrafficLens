//
//  FlowStore.swift
//  FlowStore
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import os

/// Thread-safe in-memory store of captured flows. The proxy engine writes to it
/// from NIO event loops; the UI reads snapshots and consumes `Event`s.
public final class FlowStore: @unchecked Sendable {
    /// Change notifications emitted to observers of the store.
    public enum Event: Sendable {
        /// A flow was added or one of its fields changed.
        case upsert(Flow)
        /// Flows with these identifiers were deleted.
        case remove([Int])
        /// Every flow was removed.
        case clear
    }

    /// Mutable state protected by `state`.
    private struct State {
        /// Flows keyed by identifier.
        var flows: [Int: Flow] = [:]
        /// Identifiers in capture order, used to preserve display order.
        var order: [Int] = []
        /// Identifier assigned to the next captured flow.
        var nextID = 1
        /// Active event subscribers keyed by subscription identifier.
        var continuations: [UUID: AsyncStream<Event>.Continuation] = [:]
    }

    /// Lock protecting all mutable state.
    private let state = OSAllocatedUnfairLock(initialState: State())
    /// Directory used for bodies larger than `bodyThreshold`.
    private let tempDirectory: URL
    /// Bodies larger than this many bytes are written to disk instead of memory.
    private let bodyThreshold: Int

    /// Creates an empty store.
    /// - Parameters:
    ///   - tempDirectory: Directory for bodies that spill to disk.
    ///   - bodyThreshold: Size in bytes above which a body is stored in a file.
    public init(tempDirectory: URL = FlowTemporaryStorage.directory, bodyThreshold: Int = 1_048_576) {
        self.tempDirectory = tempDirectory
        self.bodyThreshold = bodyThreshold
    }

    /// Size in bytes above which a body is stored in a file.
    public var bodyMemoryThreshold: Int { bodyThreshold }
    /// Directory for bodies that spill to disk.
    public var temporaryDirectory: URL { tempDirectory }

    // MARK: - Events

    /// Subscribes to store changes.
    /// - Returns: A stream that yields every change until it is cancelled.
    public func events() -> AsyncStream<Event> {
        let id = UUID()
        return AsyncStream { continuation in
            state.withLock { $0.continuations[id] = continuation }
            continuation.onTermination = { [weak self] _ in
                _ = self?.state.withLock { $0.continuations.removeValue(forKey: id) }
            }
        }
    }

    /// Delivers a change to every active subscriber.
    /// - Parameter event: The change to broadcast.
    private func emit(_ event: Event) {
        let continuations = state.withLock { Array($0.continuations.values) }
        for continuation in continuations {
            continuation.yield(event)
        }
    }

    // MARK: - Writing

    /// Records a new flow in the pending state.
    /// - Parameters:
    ///   - request: The captured request.
    ///   - clientApp: Name of the app that sent the request.
    ///   - transport: How the request reached the proxy.
    ///   - timing: Timing information collected so far.
    ///   - connection: Connection details collected so far.
    ///   - isResent: Whether the flow came from Edit and Repeat.
    ///   - originalFlowID: Identifier of the flow this one was repeated from.
    /// - Returns: The identifier assigned to the new flow.
    @discardableResult
    public func beginFlow(
        request: RecordedRequest,
        clientApp: String,
        transport: FlowTransport,
        timing: FlowTiming,
        connection: ConnectionInfo,
        isResent: Bool = false,
        originalFlowID: Int? = nil
    ) -> Int {
        let (id, flow) = state.withLock { state -> (Int, Flow) in
            let id = state.nextID
            state.nextID += 1
            let flow = Flow(
                id: id,
                clientApp: clientApp,
                state: .pending,
                transport: transport,
                originalFlowID: originalFlowID,
                request: request,
                timing: timing,
                connection: connection,
                isResent: isResent
            )
            state.flows[id] = flow
            state.order.append(id)
            return (id, flow)
        }
        emit(.upsert(flow))
        return id
    }

    /// Applies a mutation to a stored flow and notifies subscribers.
    /// - Parameters:
    ///   - id: Identifier of the flow to update.
    ///   - mutate: Closure that edits the flow in place.
    public func updateFlow(id: Int, _ mutate: @Sendable (inout Flow) -> Void) {
        let updated: Flow? = state.withLock { state in
            guard var flow = state.flows[id] else { return nil }
            mutate(&flow)
            state.flows[id] = flow
            return flow
        }
        if let updated {
            emit(.upsert(updated))
        }
    }

    /// Marks a flow as completed with its response and final measurements.
    /// - Parameters:
    ///   - id: Identifier of the flow to complete.
    ///   - response: The recorded response.
    ///   - timing: Final timing information.
    ///   - connection: Final connection details.
    ///   - bytesSent: Number of bytes sent to the server.
    ///   - bytesReceived: Number of bytes received from the server.
    public func completeFlow(
        id: Int,
        response: RecordedResponse,
        timing: FlowTiming,
        connection: ConnectionInfo,
        bytesSent: Int,
        bytesReceived: Int
    ) {
        updateFlow(id: id) { flow in
            flow.response = response
            flow.timing = timing
            flow.connection = connection
            flow.bytesSent = bytesSent
            flow.bytesReceived = bytesReceived
            flow.state = .completed
            flow.error = nil
        }
    }

    /// Marks a flow as failed and stores the error message.
    /// - Parameters:
    ///   - id: Identifier of the flow to fail.
    ///   - error: Human-readable description of the failure.
    ///   - timing: Final timing information.
    ///   - connection: Final connection details.
    ///   - bytesSent: Number of bytes sent to the server.
    ///   - bytesReceived: Number of bytes received from the server.
    public func failFlow(
        id: Int,
        error: String,
        timing: FlowTiming,
        connection: ConnectionInfo,
        bytesSent: Int,
        bytesReceived: Int
    ) {
        updateFlow(id: id) { flow in
            flow.timing = timing
            flow.connection = connection
            flow.bytesSent = bytesSent
            flow.bytesReceived = bytesReceived
            flow.state = .failed
            flow.error = error
        }
    }

    /// Deletes flows and removes any body files they own.
    /// - Parameter ids: Identifiers of the flows to delete.
    public func delete(ids: [Int]) {
        let removed: [Flow] = state.withLock { state in
            var removed: [Flow] = []
            for id in ids {
                if let flow = state.flows.removeValue(forKey: id) {
                    removed.append(flow)
                }
            }
            if !removed.isEmpty {
                let idSet = Set(ids)
                state.order.removeAll { idSet.contains($0) }
            }
            return removed
        }
        guard !removed.isEmpty else { return }
        for flow in removed {
            flow.request.body?.removingFile()
            flow.response?.body?.removingFile()
        }
        emit(.remove(ids))
    }

    /// Deletes every flow and removes any body files they own.
    public func clear() {
        let removed: [Flow] = state.withLock { state in
            let all = state.order.compactMap { state.flows[$0] }
            state.flows.removeAll()
            state.order.removeAll()
            return all
        }
        for flow in removed {
            flow.request.body?.removingFile()
            flow.response?.body?.removingFile()
        }
        emit(.clear)
    }

    // MARK: - Reading

    /// Returns every flow in capture order.
    /// - Returns: A snapshot of the stored flows.
    public func snapshot() -> [Flow] {
        state.withLock { state in
            state.order.compactMap { state.flows[$0] }
        }
    }

    /// Looks up a single flow.
    /// - Parameter id: Identifier of the flow.
    /// - Returns: The flow, or `nil` when it does not exist.
    public func flow(id: Int) -> Flow? {
        state.withLock { $0.flows[id] }
    }

    /// Number of flows currently stored.
    public var count: Int {
        state.withLock { $0.flows.count }
    }

    /// Deletes and recreates the temporary body directory.
    public func cleanupTemporaryFiles() {
        let directory = tempDirectory
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
}
