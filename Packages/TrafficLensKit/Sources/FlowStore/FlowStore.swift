import Foundation
import os

/// Thread-safe in-memory store of captured flows. The proxy engine writes to it
/// from NIO event loops; the UI reads snapshots and consumes `Event`s.
public final class FlowStore: @unchecked Sendable {
    public enum Event: Sendable {
        case upsert(Flow)
        case remove([Int])
        case clear
    }

    private struct State {
        var flows: [Int: Flow] = [:]
        var order: [Int] = []
        var nextID = 1
        var continuations: [UUID: AsyncStream<Event>.Continuation] = [:]
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    private let tempDirectory: URL
    private let bodyThreshold: Int

    public init(tempDirectory: URL = FlowTemporaryStorage.directory, bodyThreshold: Int = 1_048_576) {
        self.tempDirectory = tempDirectory
        self.bodyThreshold = bodyThreshold
    }

    public var bodyMemoryThreshold: Int { bodyThreshold }
    public var temporaryDirectory: URL { tempDirectory }

    // MARK: - Events

    public func events() -> AsyncStream<Event> {
        let id = UUID()
        return AsyncStream { continuation in
            state.withLock { $0.continuations[id] = continuation }
            continuation.onTermination = { [weak self] _ in
                _ = self?.state.withLock { $0.continuations.removeValue(forKey: id) }
            }
        }
    }

    private func emit(_ event: Event) {
        let continuations = state.withLock { Array($0.continuations.values) }
        for continuation in continuations {
            continuation.yield(event)
        }
    }

    // MARK: - Writing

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

    public func setPinned(id: Int, pinned: Bool) {
        updateFlow(id: id) { $0.isPinned = pinned }
    }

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

    public func snapshot() -> [Flow] {
        state.withLock { state in
            state.order.compactMap { state.flows[$0] }
        }
    }

    public func flow(id: Int) -> Flow? {
        state.withLock { $0.flows[id] }
    }

    public var count: Int {
        state.withLock { $0.flows.count }
    }

    public func cleanupTemporaryFiles() {
        let directory = tempDirectory
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
}
