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

@testable import NIOHTTP1

/// A decoder in a pipeline is in a reference cycle with its parser, which `decoderRemoved` breaks. These tests check
/// that it is broken, by checking that the decoder is uniquely referenced again.
struct HTTPDecoderParserDelegateTests {
    @Test
    func removingTheDecoderBreaksTheCycleAfterSetParserDelegate() throws {
        var decoder = HTTPRequestDecoder()

        do {
            let channel = EmbeddedChannel()
            try channel.pipeline.syncOperations.addHandler(ByteToMessageHandler(decoder))
            decoder.setParserDelegate()
            try channel.writeInbound(ByteBuffer(string: "GET / HTTP/1.1\r\nHost: example.com\r\n\r\n"))
            #expect(try channel.readInbound(as: HTTPServerRequestPart.self) != nil)
            _ = try channel.finish(acceptAlreadyClosed: true)
        }

        #expect(isKnownUniquelyReferenced(&decoder))
    }

    @Test
    func removingTheDecoderBreaksTheCycle() throws {
        var decoder = HTTPRequestDecoder()

        do {
            let channel = EmbeddedChannel()
            try channel.pipeline.syncOperations.addHandler(ByteToMessageHandler(decoder))
            #expect(!isKnownUniquelyReferenced(&decoder))
            _ = try channel.finish(acceptAlreadyClosed: true)
        }

        #expect(isKnownUniquelyReferenced(&decoder))
    }
}
