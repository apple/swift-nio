//===----------------------------------------------------------------------===//
//
// This source file is part of the SwiftNIO open source project
//
// Copyright (c) 2026 Apple Inc. and the SwiftNIO project authors
// Licensed under Apache License v2.0
//
// See LICENSE.txt for license information
// See CONTRIBUTORS.txt for the list of SwiftNIO project authors
//
// SPDX-License-Identifier: Apache-2.0
//
//===----------------------------------------------------------------------===//

import NIOCore
import NIOEmbedded
import NIOHTTP1
import Testing

/// The HTTP/1 pipeline helpers add their handlers one by one. These tests check that they end up in the pipeline in
/// order, wherever they're added.
struct HTTPPipelineSetupPositionTests {
    @Test(arguments: Placement.allCases)
    func clientHandlersAreAddedInOrder(placement: Placement) throws {
        let channel = EmbeddedChannel()
        let (head, tail) = try Self.addMarkers(to: channel)

        try channel.pipeline.syncOperations.addHTTPClientHandlers(
            position: placement.position(head: head, tail: tail),
            withClientUpgrade: (upgraders: [NoOpClientUpgrader()], completionHandler: { _ in })
        )

        let expected = placement.expectedOrder(httpHandlers: [
            "\(HTTPRequestEncoder.self)",
            "\(ByteToMessageHandler<HTTPResponseDecoder>.self)",
            "\(NIOHTTPRequestHeadersValidator.self)",
            "\(NIOHTTPClientUpgradeHandler.self)",
        ])
        #expect(Self.handlerTypeNames(in: channel.pipeline) == expected)
        #expect(try channel.finish().isClean)
    }

    @Test(arguments: Placement.allCases)
    func serverHandlersAreAddedInOrder(placement: Placement) throws {
        let channel = EmbeddedChannel()
        let (head, tail) = try Self.addMarkers(to: channel)

        try channel.pipeline.syncOperations.configureHTTPServerPipeline(
            position: placement.position(head: head, tail: tail),
            withServerUpgrade: (upgraders: [], completionHandler: { _ in })
        )

        let expected = placement.expectedOrder(httpHandlers: [
            "\(HTTPResponseEncoder.self)",
            "\(ByteToMessageHandler<HTTPRequestDecoder>.self)",
            "\(HTTPServerPipelineHandler.self)",
            "\(NIOHTTPResponseHeadersValidator.self)",
            "\(HTTPServerProtocolErrorHandler.self)",
            "\(HTTPServerUpgradeHandler.self)",
        ])
        #expect(Self.handlerTypeNames(in: channel.pipeline) == expected)
        #expect(try channel.finish().isClean)
    }

    /// Where to add the HTTP handlers, relative to a `HeadMarker` and a `TailMarker` that are already in the pipeline.
    enum Placement: CaseIterable, Sendable {
        case first
        case last
        case afterHead
        case beforeTail

        func position(head: HeadMarker, tail: TailMarker) -> ChannelPipeline.SynchronousOperations.Position {
            switch self {
            case .first:
                return .first
            case .last:
                return .last
            case .afterHead:
                return .after(head)
            case .beforeTail:
                return .before(tail)
            }
        }

        func expectedOrder(httpHandlers: [String]) -> [String] {
            let head = "\(HeadMarker.self)"
            let tail = "\(TailMarker.self)"
            switch self {
            case .first:
                return httpHandlers + [head, tail]
            case .last:
                return [head, tail] + httpHandlers
            case .afterHead, .beforeTail:
                return [head] + httpHandlers + [tail]
            }
        }
    }

    final class HeadMarker: ChannelInboundHandler {
        typealias InboundIn = NIOAny
    }

    final class TailMarker: ChannelInboundHandler {
        typealias InboundIn = NIOAny
    }

    private final class NoOpClientUpgrader: NIOHTTPClientProtocolUpgrader {
        let supportedProtocol = "no-op"
        let requiredUpgradeHeaders: [String] = []

        func addCustom(upgradeRequestHeaders: inout HTTPHeaders) {}

        func shouldAllowUpgrade(upgradeResponse: HTTPResponseHead) -> Bool {
            false
        }

        func upgrade(context: ChannelHandlerContext, upgradeResponse: HTTPResponseHead) -> EventLoopFuture<Void> {
            context.eventLoop.makeSucceededVoidFuture()
        }
    }

    private static func addMarkers(to channel: EmbeddedChannel) throws -> (HeadMarker, TailMarker) {
        let head = HeadMarker()
        let tail = TailMarker()
        try channel.pipeline.syncOperations.addHandler(head)
        try channel.pipeline.syncOperations.addHandler(tail)
        return (head, tail)
    }

    /// The type names of the handlers in `pipeline`, in order.
    private static func handlerTypeNames(in pipeline: ChannelPipeline) -> [String] {
        // Below a two-line header, the description has a line per handler: `<inbound type> ↓↑ <outbound type> [<name>]`,
        // where a type is left blank if the handler isn't an inbound or outbound handler respectively.
        pipeline.debugDescription.split(separator: "\n").dropFirst(2).map { line in
            let types = line[..<line.lastIndex(of: "[")!].split(separator: "↓", omittingEmptySubsequences: false)
            let inbound = Self.trimmingSpaces(types[0])
            // `dropFirst` drops the `↑`.
            let outbound = Self.trimmingSpaces(types[1].dropFirst())
            return inbound.isEmpty ? outbound : inbound
        }
    }

    private static func trimmingSpaces(_ string: Substring) -> String {
        let trimmedStart = string.drop { $0 == " " }
        guard let last = trimmedStart.lastIndex(where: { $0 != " " }) else {
            return ""
        }
        return String(trimmedStart[...last])
    }
}
