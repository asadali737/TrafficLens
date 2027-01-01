//
//  ClientAppResolver.swift
//  ProxyCore
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import Darwin
import os

public struct ClientAppInfo: Sendable, Hashable {
    public var name: String
    public var pid: Int32
    public var path: String?

    public init(name: String, pid: Int32, path: String? = nil) {
        self.name = name
        self.pid = pid
        self.path = path
    }
}

/// Maps a client connection's source port to the process that owns the socket.
/// Uses `libproc`; processes owned by other users may not be visible, in which
/// case the caller shows "Unknown".
public final class ClientAppResolver: @unchecked Sendable {
    public static let shared = ClientAppResolver()

    private struct PortKey: Hashable {
        var localPort: UInt16
        var remotePort: UInt16
    }

    private struct Entry {
        var pid: pid_t
        var name: String
    }

    private struct State {
        var map: [PortKey: Entry] = [:]
        var mapDate: Date = .distantPast
        var pending: [PortKey: [@Sendable (ClientAppInfo?) -> Void]] = [:]
        var refreshing = false
    }

    private enum Action {
        case cached(ClientAppInfo?)
        case queued
        case refresh
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    private let queue = DispatchQueue(label: "TrafficLens.ClientAppResolver", qos: .utility)
    private let cacheLifetime: TimeInterval = 1.0

    public init() {}

    /// Returns the app when the socket map is fresh, otherwise nil.
    public func cachedApp(localPort: UInt16, remotePort: UInt16) -> ClientAppInfo? {
        let key = PortKey(localPort: localPort, remotePort: remotePort)
        return state.withLock { state in
            guard Date().timeIntervalSince(state.mapDate) < cacheLifetime, let entry = state.map[key] else {
                return nil
            }
            return ClientAppInfo(name: entry.name, pid: entry.pid)
        }
    }

    /// Resolves the app on a background queue. The completion is called exactly once.
    public func resolve(localPort: UInt16, remotePort: UInt16, completion: @escaping @Sendable (ClientAppInfo?) -> Void) {
        let key = PortKey(localPort: localPort, remotePort: remotePort)
        let action: Action = state.withLock { state in
            if Date().timeIntervalSince(state.mapDate) < cacheLifetime {
                if let entry = state.map[key] {
                    return .cached(ClientAppInfo(name: entry.name, pid: entry.pid))
                }
                return .cached(nil)
            }
            state.pending[key, default: []].append(completion)
            if state.refreshing {
                return .queued
            }
            state.refreshing = true
            return .refresh
        }
        switch action {
        case .cached(let info):
            completion(info)
        case .queued:
            break
        case .refresh:
            queue.async { [weak self] in
                self?.refresh()
            }
        }
    }

    private func refresh() {
        let map = scan()
        let callbacks: [(PortKey, [@Sendable (ClientAppInfo?) -> Void])] = state.withLock { state in
            state.map = map
            state.mapDate = Date()
            let pending = state.pending
            state.pending.removeAll()
            state.refreshing = false
            return Array(pending)
        }
        for (key, completions) in callbacks {
            let info: ClientAppInfo? = map[key].map { ClientAppInfo(name: $0.name, pid: $0.pid) }
            for completion in completions {
                completion(info)
            }
        }
    }

    private func scan() -> [PortKey: Entry] {
        var result: [PortKey: Entry] = [:]
        let pidBytes = proc_listpids(UInt32(PROC_ALL_PIDS), 0, nil, 0)
        guard pidBytes > 0 else { return result }
        let pidCapacity = Int(pidBytes) / MemoryLayout<pid_t>.size + 64
        var pids = [pid_t](repeating: 0, count: pidCapacity)
        let actualPidBytes = pids.withUnsafeMutableBufferPointer { buffer in
            proc_listpids(UInt32(PROC_ALL_PIDS), 0, buffer.baseAddress, Int32(buffer.count * MemoryLayout<pid_t>.size))
        }
        let pidCount = min(Int(actualPidBytes) / MemoryLayout<pid_t>.size, pidCapacity)

        for index in 0..<pidCount {
            let pid = pids[index]
            if pid <= 0 { continue }
            let fdBytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
            if fdBytes <= 0 { continue }
            let fdCapacity = Int(fdBytes) / MemoryLayout<proc_fdinfo>.size + 8
            var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: fdCapacity)
            let actualFdBytes = fds.withUnsafeMutableBufferPointer { buffer in
                proc_pidinfo(pid, PROC_PIDLISTFDS, 0, buffer.baseAddress, Int32(buffer.count * MemoryLayout<proc_fdinfo>.size))
            }
            let fdCount = min(Int(actualFdBytes) / MemoryLayout<proc_fdinfo>.size, fdCapacity)
            var name: String?
            for fdIndex in 0..<fdCount {
                let fd = fds[fdIndex]
                if fd.proc_fdtype != UInt32(PROX_FDTYPE_SOCKET) { continue }
                var info = socket_fdinfo()
                let size = Int32(MemoryLayout<socket_fdinfo>.size)
                let read = withUnsafeMutablePointer(to: &info) { pointer in
                    proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, pointer, size)
                }
                if read != Int(size) { continue }
                if info.psi.soi_kind != SOCKINFO_TCP { continue }
                let tcp = info.psi.soi_proto.pri_tcp
                let localPort = UInt16(bigEndian: UInt16(truncatingIfNeeded: tcp.tcpsi_ini.insi_lport))
                let remotePort = UInt16(bigEndian: UInt16(truncatingIfNeeded: tcp.tcpsi_ini.insi_fport))
                if localPort == 0 || remotePort == 0 { continue }
                if name == nil {
                    name = processName(pid: pid)
                }
                result[PortKey(localPort: localPort, remotePort: remotePort)] = Entry(pid: pid, name: name ?? "Unknown")
            }
        }
        return result
    }

    private func processName(pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: 256)
        let length = proc_name(pid, &buffer, UInt32(buffer.count))
        if length > 0 {
            return Self.string(fromCString: buffer)
        }
        var pathBuffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let pathLength = proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
        if pathLength > 0 {
            return URL(fileURLWithPath: Self.string(fromCString: pathBuffer)).lastPathComponent
        }
        return "Unknown"
    }

    private static func string(fromCString buffer: [CChar]) -> String {
        let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }
}
