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
import Testing

/// `addHandler` has overloads for inbound, outbound and duplex handlers next to the one taking `any ChannelHandler`.
/// Whichever is picked, the handler must receive the events of all directions it handles, even if the type at the
/// call site doesn't say so.
struct ChannelPipelineAddHandlerTests {
    // MARK: Concrete types

    @Test
    func inboundHandler() async throws {
        try await Self.assertAddHandler(
            expecting: .inbound,
            sync: { try $0.syncOperations.addHandler(InboundMarker()) },
            future: { $0.addHandler(InboundMarker()) },
            async: { try await $0.addHandler(InboundMarker()) }
        )
    }

    @Test
    func outboundHandler() async throws {
        try await Self.assertAddHandler(
            expecting: .outbound,
            sync: { try $0.syncOperations.addHandler(OutboundMarker()) },
            future: { $0.addHandler(OutboundMarker()) },
            async: { try await $0.addHandler(OutboundMarker()) }
        )
    }

    @Test
    func duplexHandler() async throws {
        try await Self.assertAddHandler(
            expecting: .duplex,
            sync: { try $0.syncOperations.addHandler(DuplexMarker()) },
            future: { $0.addHandler(DuplexMarker()) },
            async: { try await $0.addHandler(DuplexMarker()) }
        )
    }

    @Test
    func untypedInboundHandler() async throws {
        try await Self.assertAddHandler(
            expecting: .inbound,
            sync: { try $0.syncOperations.addHandler(UntypedInboundMarker()) },
            future: { $0.addHandler(UntypedInboundMarker()) },
            async: { try await $0.addHandler(UntypedInboundMarker()) }
        )
    }

    @Test
    func untypedDuplexHandler() async throws {
        try await Self.assertAddHandler(
            expecting: .duplex,
            sync: { try $0.syncOperations.addHandler(UntypedDuplexMarker()) },
            future: { $0.addHandler(UntypedDuplexMarker()) },
            async: { try await $0.addHandler(UntypedDuplexMarker()) }
        )
    }

    // MARK: Existentials

    @Test
    func existentialHandler() throws {
        let inboundHandler: any ChannelHandler = InboundMarker()
        try Self.assertAddHandlerSync(expecting: .inbound) { try $0.syncOperations.addHandler(inboundHandler) }
        let outboundHandler: any ChannelHandler = OutboundMarker()
        try Self.assertAddHandlerSync(expecting: .outbound) { try $0.syncOperations.addHandler(outboundHandler) }
        let duplexHandler: any ChannelHandler = DuplexMarker()
        try Self.assertAddHandlerSync(expecting: .duplex) { try $0.syncOperations.addHandler(duplexHandler) }
        try Self.assertAddHandlerSync(expecting: .duplex) {
            try $0.syncOperations.addHandler(duplexHandler, position: .first)
        }
    }

    @Test
    func sendableExistentialHandler() async throws {
        let inboundHandler: any ChannelHandler & Sendable = InboundMarker()
        try await Self.assertAddHandler(
            expecting: .inbound,
            sync: { try $0.syncOperations.addHandler(inboundHandler) },
            future: { $0.addHandler(inboundHandler) },
            async: { try await $0.addHandler(inboundHandler) }
        )
        let outboundHandler: any ChannelHandler & Sendable = OutboundMarker()
        try await Self.assertAddHandler(
            expecting: .outbound,
            sync: { try $0.syncOperations.addHandler(outboundHandler) },
            future: { $0.addHandler(outboundHandler) },
            async: { try await $0.addHandler(outboundHandler) }
        )
        let duplexHandler: any ChannelHandler & Sendable = DuplexMarker()
        try await Self.assertAddHandler(
            expecting: .duplex,
            sync: { try $0.syncOperations.addHandler(duplexHandler) },
            future: { $0.addHandler(duplexHandler) },
            async: { try await $0.addHandler(duplexHandler) }
        )
    }

    @Test
    func existentialOverloadReference() async throws {
        // The disfavored overloads taking `any ChannelHandler` can still be referenced.
        typealias SyncPosition = ChannelPipeline.SynchronousOperations.Position
        typealias Position = ChannelPipeline.Position
        func sync(
            _ handler: any ChannelHandler,
            using addHandler: (any ChannelHandler, String?, SyncPosition) throws -> Void
        ) throws {
            try addHandler(handler, nil, .last)
        }
        func future(
            _ handler: any ChannelHandler & Sendable,
            using addHandler: (any ChannelHandler & Sendable, String?, Position) -> EventLoopFuture<Void>
        ) -> EventLoopFuture<Void> {
            addHandler(handler, nil, .last)
        }
        func async(
            _ handler: any ChannelHandler & Sendable,
            using addHandler: (any ChannelHandler & Sendable, String?, Position) async throws -> Void
        ) async throws {
            try await addHandler(handler, nil, .last)
        }

        try await Self.assertAddHandler(
            expecting: .inbound,
            sync: { try sync(InboundMarker(), using: $0.syncOperations.addHandler) },
            future: { future(InboundMarker(), using: $0.addHandler) },
            async: { try await async(InboundMarker(), using: $0.addHandler) }
        )
        try await Self.assertAddHandler(
            expecting: .outbound,
            sync: { try sync(OutboundMarker(), using: $0.syncOperations.addHandler) },
            future: { future(OutboundMarker(), using: $0.addHandler) },
            async: { try await async(OutboundMarker(), using: $0.addHandler) }
        )
        try await Self.assertAddHandler(
            expecting: .duplex,
            sync: { try sync(DuplexMarker(), using: $0.syncOperations.addHandler) },
            future: { future(DuplexMarker(), using: $0.addHandler) },
            async: { try await async(DuplexMarker(), using: $0.addHandler) }
        )
    }

    // MARK: Static type weaker than the dynamic one

    @Test
    func duplexHandlerAsInboundHandler() async throws {
        func sync<Handler: ChannelInboundHandler>(_ handler: Handler, to pipeline: ChannelPipeline) throws {
            try pipeline.syncOperations.addHandler(handler)
        }
        func future<Handler: ChannelInboundHandler & Sendable>(
            _ handler: Handler,
            to pipeline: ChannelPipeline
        ) -> EventLoopFuture<Void> {
            pipeline.addHandler(handler)
        }
        func async<Handler: ChannelInboundHandler & Sendable>(
            _ handler: Handler,
            to pipeline: ChannelPipeline
        ) async throws {
            try await pipeline.addHandler(handler)
        }

        try await Self.assertAddHandler(
            expecting: .duplex,
            sync: { try sync(DuplexMarker(), to: $0) },
            future: { future(DuplexMarker(), to: $0) },
            async: { try await async(DuplexMarker(), to: $0) }
        )
    }

    @Test
    func duplexHandlerAsOutboundHandler() async throws {
        func sync<Handler: ChannelOutboundHandler>(_ handler: Handler, to pipeline: ChannelPipeline) throws {
            try pipeline.syncOperations.addHandler(handler)
        }
        func future<Handler: ChannelOutboundHandler & Sendable>(
            _ handler: Handler,
            to pipeline: ChannelPipeline
        ) -> EventLoopFuture<Void> {
            pipeline.addHandler(handler)
        }
        func async<Handler: ChannelOutboundHandler & Sendable>(
            _ handler: Handler,
            to pipeline: ChannelPipeline
        ) async throws {
            try await pipeline.addHandler(handler)
        }

        try await Self.assertAddHandler(
            expecting: .duplex,
            sync: { try sync(DuplexMarker(), to: $0) },
            future: { future(DuplexMarker(), to: $0) },
            async: { try await async(DuplexMarker(), to: $0) }
        )
    }

    @Test
    func duplexHandlerAsChannelHandler() async throws {
        func sync<Handler: ChannelHandler>(_ handler: Handler, to pipeline: ChannelPipeline) throws {
            try pipeline.syncOperations.addHandler(handler)
        }
        func future<Handler: ChannelHandler & Sendable>(
            _ handler: Handler,
            to pipeline: ChannelPipeline
        ) -> EventLoopFuture<Void> {
            pipeline.addHandler(handler)
        }
        func async<Handler: ChannelHandler & Sendable>(
            _ handler: Handler,
            to pipeline: ChannelPipeline
        ) async throws {
            try await pipeline.addHandler(handler)
        }

        try await Self.assertAddHandler(
            expecting: .duplex,
            sync: { try sync(DuplexMarker(), to: $0) },
            future: { future(DuplexMarker(), to: $0) },
            async: { try await async(DuplexMarker(), to: $0) }
        )
    }

    @Test
    func subclassAddingOutboundConformance() throws {
        let base = InboundMarkerBase()
        try Self.assertAddHandlerSync(expecting: .inbound) { try $0.syncOperations.addHandler(base) }

        let subclassAsBase: InboundMarkerBase = DuplexMarkerSubclass()
        try Self.assertAddHandlerSync(expecting: .duplex) { try $0.syncOperations.addHandler(subclassAsBase) }

        let subclass = DuplexMarkerSubclass()
        try Self.assertAddHandlerSync(expecting: .duplex) { try $0.syncOperations.addHandler(subclass) }
    }
}

// MARK: - Helpers

extension ChannelPipelineAddHandlerTests {
    /// Which directions a handler is expected to see events of.
    struct Directions: Equatable, CustomStringConvertible {
        var inbound: Bool
        var outbound: Bool

        static let inbound = Directions(inbound: true, outbound: false)
        static let outbound = Directions(inbound: false, outbound: true)
        static let duplex = Directions(inbound: true, outbound: true)

        var description: String {
            "inbound: \(self.inbound), outbound: \(self.outbound)"
        }
    }

    /// Adds a handler to a fresh pipeline with the synchronous, future-returning (on and off the event loop) and
    /// async `addHandler`, and checks that it sees the events of the expected directions.
    static func assertAddHandler(
        expecting expected: Directions,
        sync: (ChannelPipeline) throws -> Void,
        future: (ChannelPipeline) -> EventLoopFuture<Void>,
        async: (ChannelPipeline) async throws -> Void,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async throws {
        try Self.assertAddHandlerSync(expecting: expected, sourceLocation: sourceLocation, sync)
        try Self.assertAddHandlerOnEventLoop(expecting: expected, sourceLocation: sourceLocation, future)

        // Off the event loop.
        let asyncChannel = NIOAsyncTestingChannel()
        try await future(asyncChannel.pipeline).get()
        #expect(
            try await asyncChannel.observeDirections() == expected,
            "future, off the event loop",
            sourceLocation: sourceLocation
        )
        _ = try await asyncChannel.finish()

        let asyncChannel2 = NIOAsyncTestingChannel()
        try await async(asyncChannel2.pipeline)
        #expect(try await asyncChannel2.observeDirections() == expected, "async", sourceLocation: sourceLocation)
        _ = try await asyncChannel2.finish()
    }

    /// Adds a handler to a fresh pipeline with the synchronous `addHandler`, and checks that it sees the events of
    /// the expected directions.
    static func assertAddHandlerSync(
        expecting expected: Directions,
        sourceLocation: SourceLocation = #_sourceLocation,
        _ sync: (ChannelPipeline) throws -> Void
    ) throws {
        let channel = EmbeddedChannel()
        try sync(channel.pipeline)
        #expect(try channel.observeDirections() == expected, "sync", sourceLocation: sourceLocation)
        _ = try channel.finish()
    }

    /// Adds a handler to a fresh pipeline with the future-returning `addHandler` on the event loop, and checks that it
    /// sees the events of the expected directions.
    ///
    /// Synchronous, because an `EmbeddedChannel` must stay on one thread.
    static func assertAddHandlerOnEventLoop(
        expecting expected: Directions,
        sourceLocation: SourceLocation = #_sourceLocation,
        _ future: (ChannelPipeline) -> EventLoopFuture<Void>
    ) throws {
        let channel = EmbeddedChannel()
        try future(channel.pipeline).wait()
        #expect(
            try channel.observeDirections() == expected,
            "future, on the event loop",
            sourceLocation: sourceLocation
        )
        _ = try channel.finish()
    }
}

/// The markers emit an additional message in front of every message they see.
private let inboundMarker = ByteBuffer(string: "inbound marker")
private let outboundMarker = ByteBuffer(string: "outbound marker")
private let payload = ByteBuffer(string: "payload")

extension EmbeddedChannel {
    /// Sends a message through the pipeline in both directions and checks which directions the markers saw.
    fileprivate func observeDirections() throws -> ChannelPipelineAddHandlerTests.Directions {
        try self.writeInbound(payload)
        var inbound = [ByteBuffer]()
        while let message = try self.readInbound(as: ByteBuffer.self) {
            inbound.append(message)
        }

        try self.writeOutbound(payload)
        var outbound = [ByteBuffer]()
        while let message = try self.readOutbound(as: ByteBuffer.self) {
            outbound.append(message)
        }

        return try .init(inbound: inbound, outbound: outbound)
    }
}

extension NIOAsyncTestingChannel {
    /// Sends a message through the pipeline in both directions and checks which directions the markers saw.
    fileprivate func observeDirections() async throws -> ChannelPipelineAddHandlerTests.Directions {
        try await self.writeInbound(payload)
        var inbound = [ByteBuffer]()
        while let message = try await self.readInbound(as: ByteBuffer.self) {
            inbound.append(message)
        }

        try await self.writeOutbound(payload)
        var outbound = [ByteBuffer]()
        while let message = try await self.readOutbound(as: ByteBuffer.self) {
            outbound.append(message)
        }

        return try .init(inbound: inbound, outbound: outbound)
    }
}

extension ChannelPipelineAddHandlerTests.Directions {
    fileprivate struct UnexpectedMessages: Error {
        var inbound: [ByteBuffer]
        var outbound: [ByteBuffer]
    }

    fileprivate init(inbound: [ByteBuffer], outbound: [ByteBuffer]) throws {
        switch (inbound, outbound) {
        case ([payload], [payload]):
            self = .init(inbound: false, outbound: false)
        case ([inboundMarker, payload], [payload]):
            self = .inbound
        case ([payload], [outboundMarker, payload]):
            self = .outbound
        case ([inboundMarker, payload], [outboundMarker, payload]):
            self = .duplex
        default:
            throw UnexpectedMessages(inbound: inbound, outbound: outbound)
        }
    }
}

// MARK: - Handlers

private final class InboundMarker: ChannelInboundHandler, Sendable {
    typealias InboundIn = ByteBuffer
    typealias InboundOut = ByteBuffer

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        context.fireChannelRead(Self.wrapInboundOut(inboundMarker))
        context.fireChannelRead(data)
    }
}

private final class OutboundMarker: ChannelOutboundHandler, Sendable {
    typealias OutboundIn = ByteBuffer
    typealias OutboundOut = ByteBuffer

    func write(context: ChannelHandlerContext, data: NIOAny, promise: EventLoopPromise<Void>?) {
        context.write(Self.wrapOutboundOut(outboundMarker), promise: nil)
        context.write(data, promise: promise)
    }
}

private final class DuplexMarker: ChannelDuplexHandler, Sendable {
    typealias InboundIn = ByteBuffer
    typealias InboundOut = ByteBuffer
    typealias OutboundIn = ByteBuffer
    typealias OutboundOut = ByteBuffer

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        context.fireChannelRead(Self.wrapInboundOut(inboundMarker))
        context.fireChannelRead(data)
    }

    func write(context: ChannelHandlerContext, data: NIOAny, promise: EventLoopPromise<Void>?) {
        context.write(Self.wrapOutboundOut(outboundMarker), promise: nil)
        context.write(data, promise: promise)
    }
}

/// Conforms to the untyped protocols only, so it's added through the `any ChannelHandler` overloads.
private final class UntypedInboundMarker: _ChannelInboundHandler, Sendable {
    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        context.fireChannelRead(NIOAny(inboundMarker))
        context.fireChannelRead(data)
    }
}

/// Conforms to the untyped protocols only, so it's added through the `any ChannelHandler` overloads.
private final class UntypedDuplexMarker: _ChannelInboundHandler, _ChannelOutboundHandler, Sendable {
    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        context.fireChannelRead(NIOAny(inboundMarker))
        context.fireChannelRead(data)
    }

    func write(context: ChannelHandlerContext, data: NIOAny, promise: EventLoopPromise<Void>?) {
        context.write(NIOAny(outboundMarker), promise: nil)
        context.write(data, promise: promise)
    }
}

/// A non-final inbound handler. Its subclass ``DuplexMarkerSubclass`` adds the outbound conformance.
private class InboundMarkerBase: ChannelInboundHandler {
    typealias InboundIn = ByteBuffer
    typealias InboundOut = ByteBuffer

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        context.fireChannelRead(Self.wrapInboundOut(inboundMarker))
        context.fireChannelRead(data)
    }
}

private final class DuplexMarkerSubclass: InboundMarkerBase, ChannelOutboundHandler {
    typealias OutboundIn = ByteBuffer

    func write(context: ChannelHandlerContext, data: NIOAny, promise: EventLoopPromise<Void>?) {
        // `OutboundOut` is inherited from `InboundMarkerBase`, so the marker is wrapped by hand.
        context.write(NIOAny(outboundMarker), promise: nil)
        context.write(data, promise: promise)
    }
}
