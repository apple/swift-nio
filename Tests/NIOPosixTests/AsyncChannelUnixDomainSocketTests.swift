//===----------------------------------------------------------------------===//
//
// This source file is part of the SwiftNIO open source project
//
// Copyright (c) 2025 Apple Inc. and the SwiftNIO project authors
// Licensed under Apache License v2.0
//
// See LICENSE.txt for license information
// See CONTRIBUTORS.txt for the list of SwiftNIO project authors
//
// SPDX-License-Identifier: Apache-2.0
//
//===----------------------------------------------------------------------===//

import Foundation
import NIOCore
import Testing

// `@testable` only for `Socket`, used to leave a stale socket file behind.
@testable import NIOPosix

@Suite(.disabled(if: System.isWindows, "UNIX domain socket tests are not yet functional on Windows"))
struct AsyncChannelUnixDomainSocketTests {
    /// End-to-end echo over a UNIX domain socket using the `async` bootstrap APIs.
    @available(macOS 14, iOS 17, tvOS 17, watchOS 10, *)
    @Test func echo() async throws {
        try await withTemporaryDirectory { directory in
            let path = directory + "/s"
            let serverChannel = try await makeServerChannel(path: path)

            try await serverChannel.executeThenClose { connections in
                // Both sides run as child tasks: if either throws, the other is cancelled.
                try await withThrowingDiscardingTaskGroup { group in
                    group.addTask {
                        var iterator = connections.makeAsyncIterator()
                        let connection = try #require(try await iterator.next())
                        try await echoUntilClosed(connection)
                    }
                    group.addTask {
                        let clientChannel = try await makeClientChannel(path: path)
                        try await clientChannel.executeThenClose { inbound, outbound in
                            try await outbound.write("Hello")
                            var iterator = inbound.makeAsyncIterator()
                            let reply = try #require(try await iterator.next())
                            #expect(reply == "Hello")
                        }
                    }
                }
            }
        }
    }

    /// `cleanupExistingSocketFile` replaces a stale socket file; closing the server removes it.
    @available(macOS 10.15, iOS 13, tvOS 13, watchOS 6, *)
    @Test func bindOverStaleSocketFile() async throws {
        try await withTemporaryDirectory { directory in
            let path = directory + "/s"
            try makeStaleSocketFile(path: path)

            // The stale file blocks a plain bind. Twice: the failed bind must not remove it.
            await expectBindFails(path: path)
            await expectBindFails(path: path)

            // Cleaning up first succeeds.
            let serverChannel = try await makeServerChannel(path: path, cleanupExistingSocketFile: true)
            try await serverChannel.executeThenClose { _ in }

            // Closing removed the file, so a plain bind succeeds.
            let reboundChannel = try await makeServerChannel(path: path, cleanupExistingSocketFile: false)
            try await reboundChannel.executeThenClose { _ in }
        }
    }

    /// `cleanupExistingSocketFile` only removes sockets: a regular file at the path is left alone.
    @available(macOS 10.15, iOS 13, tvOS 13, watchOS 6, *)
    @Test func cleanupLeavesRegularFile() async throws {
        try await withTemporaryDirectory { directory in
            let path = directory + "/s"
            try #require(FileManager.default.createFile(atPath: path, contents: nil))

            await #expect(throws: UnixDomainSocketPathWrongType.self) {
                let channel = try await makeServerChannel(path: path, cleanupExistingSocketFile: true)
                try await channel.executeThenClose { _ in }
            }
            #expect(FileManager.default.fileExists(atPath: path))
        }
    }
}

@available(macOS 10.15, iOS 13, tvOS 13, watchOS 6, *)
private func expectBindFails(path: String, sourceLocation: SourceLocation = #_sourceLocation) async {
    await #expect(throws: IOError.self, sourceLocation: sourceLocation) {
        let channel = try await makeServerChannel(path: path, cleanupExistingSocketFile: false)
        try await channel.executeThenClose { _ in }
    }
}

/// Binds a socket to `path`, then closes it without unlinking, as a crashed server would.
private func makeStaleSocketFile(path: String) throws {
    let socket = try Socket(protocolFamily: .unix, type: .stream)
    defer { try? socket.close() }
    try socket.bind(to: SocketAddress(unixDomainSocketPath: path))
}

@available(macOS 10.15, iOS 13, tvOS 13, watchOS 6, *)
private func makeServerChannel(
    path: String,
    cleanupExistingSocketFile: Bool = false
) async throws -> NIOAsyncChannel<NIOAsyncChannel<String, String>, Never> {
    try await ServerBootstrap(group: NIOSingletons.posixEventLoopGroup)
        .bind(
            unixDomainSocketPath: path,
            cleanupExistingSocketFile: cleanupExistingSocketFile
        ) { channel in
            channel.eventLoop.makeCompletedFuture {
                try makeLineChannel(channel)
            }
        }
}

@available(macOS 10.15, iOS 13, tvOS 13, watchOS 6, *)
private func makeClientChannel(path: String) async throws -> NIOAsyncChannel<String, String> {
    try await ClientBootstrap(group: NIOSingletons.posixEventLoopGroup)
        .connect(unixDomainSocketPath: path) { channel in
            channel.eventLoop.makeCompletedFuture {
                try makeLineChannel(channel)
            }
        }
}

/// Wraps `channel` as newline-delimited `String` messages. Must run on `channel.eventLoop`.
private func makeLineChannel(_ channel: any Channel) throws -> NIOAsyncChannel<String, String> {
    try channel.pipeline.syncOperations.addHandler(ByteToMessageHandler(NewlineDelimiterCoder()))
    try channel.pipeline.syncOperations.addHandler(MessageToByteHandler(NewlineDelimiterCoder()))
    return try NIOAsyncChannel(wrappingChannelSynchronously: channel)
}

/// Writes every received message back until the peer closes.
@available(macOS 10.15, iOS 13, tvOS 13, watchOS 6, *)
private func echoUntilClosed(_ channel: NIOAsyncChannel<String, String>) async throws {
    try await channel.executeThenClose { inbound, outbound in
        for try await message in inbound {
            try await outbound.write(message)
        }
    }
}

/// Newline-delimited `String` framing, e.g. `"Hello\n"` <-> `"Hello"`.
private final class NewlineDelimiterCoder: ByteToMessageDecoder, MessageToByteEncoder {
    typealias InboundIn = ByteBuffer
    typealias InboundOut = String
    typealias OutboundIn = String

    private static let newline = UInt8(ascii: "\n")

    func decode(context: ChannelHandlerContext, buffer: inout ByteBuffer) throws -> DecodingState {
        let readableBytes = buffer.readableBytesView
        guard let newlineIndex = readableBytes.firstIndex(of: Self.newline) else { return .needMoreData }

        let line = readableBytes[..<newlineIndex]
        buffer.moveReaderIndex(forwardBy: line.count + 1)
        context.fireChannelRead(Self.wrapInboundOut(String(decoding: line, as: UTF8.self)))
        return .continue
    }

    func encode(data: String, out: inout ByteBuffer) throws {
        out.writeString(data)
        out.writeInteger(Self.newline)
    }
}
