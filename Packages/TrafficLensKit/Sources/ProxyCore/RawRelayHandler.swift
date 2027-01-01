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
    /// Lock protecting the byte counters.
    private let state = OSAllocatedUnfairLock(initialState: (sent: 0, received: 0))

    /// Adds to the number of bytes sent to the origin server.
    /// - Parameter count: Number of bytes to add.
    func addSent(_ count: Int) {
        state.withLock { $0.sent += count }
    }

    /// Adds to the number of bytes received from the origin server.
    /// - Parameter count: Number of bytes to add.
    func addReceived(_ count: Int) {
        state.withLock { $0.received += count }
    }

    /// Current byte totals.
    var snapshot: (sent: Int, received: Int) {
        state.withLock { $0 }
    }
}

/// Forwards raw bytes between two channels after an HTTP upgrade or CONNECT.
final class RawRelayHandler: ChannelInboundHandler, @unchecked Sendable {
    /// Inbound data type handled by this handler.
    typealias InboundIn = ByteBuffer

    /// Channel that receives the forwarded bytes.
    private let peer: Channel
    /// Byte counters shared by both sides of the relay.
    private let stats: RelayStats
    /// Whether this handler sits on the client side of the relay.
    private let isClientSide: Bool
    /// Called once when either side of the relay closes.
    private let onClose: @Sendable () -> Void
    /// Whether `onClose` has already been invoked.
    private let closed = OSAllocatedUnfairLock(initialState: false)

    /// Creates a relay handler for one side of a tunnel.
    /// - Parameters:
    ///   - peer: Channel that receives the forwarded bytes.
    ///   - stats: Byte counters shared by both sides.
    ///   - isClientSide: Whether this handler sits on the client side.
    ///   - onClose: Called once when either side closes.
    init(peer: Channel, stats: RelayStats, isClientSide: Bool, onClose: @escaping @Sendable () -> Void) {
        self.peer = peer
        self.stats = stats
        self.isClientSide = isClientSide
        self.onClose = onClose
    }

    /// Counts the received bytes and forwards them to the peer channel.
    /// - Parameters:
    ///   - context: The handler context.
    ///   - data: The inbound bytes.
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

    /// Closes the peer channel when this side becomes inactive.
    /// - Parameter context: The handler context.
    func channelInactive(context: ChannelHandlerContext) {
        peer.close(promise: nil)
        notifyClose()
    }

    /// Closes both channels when an error occurs.
    /// - Parameters:
    ///   - context: The handler context.
    ///   - error: The caught error.
    func errorCaught(context: ChannelHandlerContext, error: Error) {
        peer.close(promise: nil)
        context.close(promise: nil)
        notifyClose()
    }

    /// Invokes the close callback the first time it is called.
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
