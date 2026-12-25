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

// snippet.hide
import NIOCore
import NIOPosix

func enablePerMessageGSO(channel: any Channel, destinationAddress: SocketAddress) async throws {
    // snippet.show
    // snippet.enableGSO
    // Create a large buffer to send (10 segments of 1000 bytes each)
    let segmentSize = 1000
    let segmentCount = 10
    var largeBuffer = channel.allocator.buffer(capacity: segmentSize * segmentCount)
    largeBuffer.writeRepeatingByte(1, count: segmentSize * segmentCount)

    // Write with per-message GSO metadata
    let envelope = AddressedEnvelope(
        remoteAddress: destinationAddress,
        data: largeBuffer,
        metadata: .init(
            ecnState: .transportNotCapable,
            packetInfo: nil,
            segmentSize: segmentSize  // Enable GSO with 1000-byte segments
        )
    )

    try await channel.writeAndFlush(envelope)
    // snippet.end
}

func mixGSOAndNormalWrites(
    channel: any Channel,
    destinationAddress: SocketAddress,
    largeBuffer: ByteBuffer,
    smallBuffer: ByteBuffer
) {
    // snippet.mixWrites
    // Write with GSO
    let gsoEnvelope = AddressedEnvelope(
        remoteAddress: destinationAddress,
        data: largeBuffer,
        metadata: .init(ecnState: .transportNotCapable, packetInfo: nil, segmentSize: 1000)
    )

    // Write without GSO (normal datagram)
    let normalEnvelope = AddressedEnvelope(
        remoteAddress: destinationAddress,
        data: smallBuffer
    )

    _ = channel.write(gsoEnvelope)
    _ = channel.write(normalEnvelope)
    channel.flush()
    // snippet.end
}

func enablePerMessageGRO(channel: any Channel) async throws {
    // snippet.enableGRO
    // Enable GRO on the channel
    try await channel.setOption(.datagramReceiveOffload, value: true).get()

    // Enable per-message segment size reporting
    try await channel.setOption(.datagramReceiveSegmentSize, value: true).get()

    // Configure a larger receive buffer to accommodate aggregated datagrams
    let largeBufferAllocator = FixedSizeRecvByteBufferAllocator(capacity: 65536)
    try await channel.setOption(.recvAllocator, value: largeBufferAllocator).get()
    // snippet.end
}

final class GROReaderHandler: ChannelInboundHandler {
    typealias InboundIn = AddressedEnvelope<ByteBuffer>

    // snippet.readSegmentSize
    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let envelope = self.unwrapInboundIn(data)

        // Check if this is an aggregated datagram
        if let segmentSize = envelope.metadata?.segmentSize {
            print("Received aggregated datagram:")
            print("  Total size: \(envelope.data.readableBytes) bytes")
            print("  Original segment size: \(segmentSize) bytes")
            print("  Approximate segment count: \(envelope.data.readableBytes / segmentSize)")
        } else {
            print("Received normal datagram: \(envelope.data.readableBytes) bytes")
        }
    }
    // snippet.end
}

func detectRuntimeSupport() {
    // snippet.runtimeSupport
    if System.supportsUDPSegmentationOffload {
        print("GSO is supported on this platform")
        // Use per-message GSO
    } else {
        print("GSO is not supported, falling back to normal writes")
    }

    if System.supportsUDPReceiveOffload {
        print("GRO is supported on this platform")
        // Enable per-message GRO
    } else {
        print("GRO is not supported")
    }
    // snippet.end
}
