//
//  RawRelayHandler.swift
//  ProxyCore
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import NIOCore
import os

/// Counts bytes moved through a raw relay (CONNECT tunnel or WebSocket).
final class RelayStats: @unchecked Sendable {
    private let state = OSAllocatedUnfairLock(initialState: (sent: 0, received: 0))

    func addSent(_ count: Int) {
        state.withLock { $0.sent += count }
    }

    func addReceived(_ count: Int) {
        state.withLock { $0.received += count }
    }

    var snapshot: (sent: Int, received: Int) {
        state.withLock { $0 }
    }
}

/// Forwards raw bytes between two channels after an HTTP upgrade or CONNECT.
final class RawRelayHandler: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = ByteBuffer

    private let peer: Channel
    private let stats: RelayStats
    private let isClientSide: Bool
    private let onClose: @Sendable () -> Void
    private let closed = OSAllocatedUnfairLock(initialState: false)

    init(peer: Channel, stats: RelayStats, isClientSide: Bool, onClose: @escaping @Sendable () -> Void) {
        self.peer = peer
        self.stats = stats
        self.isClientSide = isClientSide
        self.onClose = onClose
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let buffer = unwrapInboundIn(data)
        let count = buffer.readableBytes
        if isClientSide {
            stats.addSent(count)
        } else {
            stats.addReceived(count)
        }
        peer.writeAndFlush(buffer, promise: nil)
    }

    func channelInactive(context: ChannelHandlerContext) {
        peer.close(promise: nil)
        notifyClose()
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        peer.close(promise: nil)
        context.close(promise: nil)
        notifyClose()
    }

    private func notifyClose() {
        let isFirst = closed.withLock { closed -> Bool in
            if closed { return false }
            closed = true
            return true
        }
        if isFirst {
            onClose()
        }
    }
}
