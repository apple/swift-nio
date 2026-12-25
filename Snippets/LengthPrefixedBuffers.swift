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

func writeLengthPrefixedExample(myBuffer: inout ByteBuffer) {
    // snippet.show
    // snippet.writeComplex
    myBuffer.writeLengthPrefixed(strategy: .quic) { buffer in
        var bytesWritten = 0
        bytesWritten += buffer.writeString("something")
        bytesWritten += buffer.writeInteger(UInt32(42))
        return bytesWritten
    }
    // snippet.end
}
