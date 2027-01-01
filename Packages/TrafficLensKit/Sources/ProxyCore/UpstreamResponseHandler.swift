//
//  UpstreamResponseHandler.swift
//  ProxyCore
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import NIOCore
import NIOHTTP1

/// Receives response parts from the origin server and hands them to the exchange.
final class UpstreamResponseHandler: ChannelInboundHandler, RemovableChannelHandler, @unchecked Sendable {
    /// Inbound data type handled by this handler.
    typealias InboundIn = HTTPClientResponsePart

    /// Exchange that receives the response parts.
    private weak var exchange: RequestExchange?

    /// Creates a handler that forwards response parts to an exchange.
    /// - Parameter exchange: Exchange that receives the response parts.
    init(exchange: RequestExchange) {
        self.exchange = exchange
    }

    /// Forwards a response part to the exchange.
    /// - Parameters:
    ///   - context: The handler context.
    ///   - data: The inbound response part.
    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let part = unwrapInboundIn(data)
        switch part {
        case .head(let head):
            exchange?.upstreamResponseHead(head)
        case .body(let buffer):
            exchange?.upstreamResponseBody(buffer)
        case .end(let trailers):
            exchange?.upstreamResponseEnd(trailers)
        }
    }

    /// Notifies the exchange when the upstream channel closes.
    /// - Parameter context: The handler context.
    func channelInactive(context: ChannelHandlerContext) {
        exchange?.upstreamClosed()
    }

    /// Fails the exchange and closes the channel when an error occurs.
    /// - Parameters:
    ///   - context: The handler context.
    ///   - error: The caught error.
    func errorCaught(context: ChannelHandlerContext, error: Error) {
        exchange?.fail(error: error)
        context.close(promise: nil)
    }
}
