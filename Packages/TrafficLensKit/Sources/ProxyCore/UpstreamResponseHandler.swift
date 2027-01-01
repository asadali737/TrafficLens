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
    typealias InboundIn = HTTPClientResponsePart

    private weak var exchange: RequestExchange?

    init(exchange: RequestExchange) {
        self.exchange = exchange
    }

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

    func channelInactive(context: ChannelHandlerContext) {
        exchange?.upstreamClosed()
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        exchange?.fail(error: error)
        context.close(promise: nil)
    }
}
