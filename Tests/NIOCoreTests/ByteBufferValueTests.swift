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
import XCTest

#if compiler(>=6.4)
final class ByteBufferValueTests: XCTestCase {
    private let allocator = ByteBufferAllocator()

    private func setGetValue<T: ConvertibleFromBytes & ConvertibleToBytes & Equatable>(index: Int, v: T) {
        var buffer = self.allocator.buffer(capacity: 32)

        XCTAssertEqual(MemoryLayout<T>.size, buffer.setValue(v, at: index))
        buffer.moveWriterIndex(to: index + MemoryLayout<T>.size)
        buffer.moveReaderIndex(to: index)
        XCTAssertEqual(v, buffer.getValue(at: index))
    }

    private func writeReadValue<T: ConvertibleFromBytes & ConvertibleToBytes & Equatable>(v: T) {
        var buffer = self.allocator.buffer(capacity: 32)
        XCTAssertEqual(0, buffer.writerIndex)
        XCTAssertEqual(MemoryLayout<T>.size, buffer.writeValue(v))
        XCTAssertEqual(MemoryLayout<T>.size, buffer.writerIndex)

        XCTAssertEqual(v, buffer.peekValue())
        XCTAssertEqual(0, buffer.readerIndex)
        XCTAssertEqual(v, buffer.readValue())
        XCTAssertEqual(MemoryLayout<T>.size, buffer.readerIndex)
        XCTAssertEqual(0, buffer.readableBytes)
    }

    func testSetGetValueRoundTrips() {
        self.setGetValue(index: 0, v: UInt8.max)
        self.setGetValue(index: 3, v: Int16.min)
        self.setGetValue(index: 1, v: UInt32.max)
        self.setGetValue(index: 5, v: Int64.min)
        self.setGetValue(index: 2, v: Float(1.5))
        self.setGetValue(index: 7, v: Double.pi)
        self.setGetValue(index: 1, v: SIMD4<Float>(1, 2, 3, 4))
        self.setGetValue(index: 3, v: Int128.max)
        self.setGetValue(index: 1, v: Duration.seconds(5))
    }

    func testWriteReadValueRoundTrips() {
        self.writeReadValue(v: UInt8.max)
        self.writeReadValue(v: Int16.min)
        self.writeReadValue(v: UInt32.max)
        self.writeReadValue(v: Int64.min)
        self.writeReadValue(v: Float(-0.25))
        self.writeReadValue(v: Double.pi)
        self.writeReadValue(v: SIMD4<Float>(1, 2, 3, 4))
        self.writeReadValue(v: Int128.min)
        self.writeReadValue(v: Duration.milliseconds(1500))
    }

    func testValuesUseHostMemoryLayout() {
        var buffer = self.allocator.buffer(capacity: 16)
        buffer.writeValue(UInt32(0x0102_0304))
        XCTAssertEqual(
            Array(buffer.readableBytesView),
            Array(withUnsafeBytes(of: UInt32(0x0102_0304)) { $0 })
        )

        // Must agree with the integer APIs when they are told to use the host's endianness.
        XCTAssertEqual(buffer.getInteger(at: 0, endianness: .host, as: UInt32.self), 0x0102_0304)
        buffer.writeInteger(UInt16(0xA0B0), endianness: .host)
        XCTAssertEqual(buffer.getValue(at: 4, as: UInt16.self), 0xA0B0)
    }

    func testGetValueAtUnalignedOffsets() {
        var buffer = self.allocator.buffer(capacity: 16)
        buffer.writeBytes([0xFF])
        buffer.writeValue(UInt64(0x0123_4567_89AB_CDEF))
        XCTAssertEqual(buffer.getValue(at: 1, as: UInt64.self), 0x0123_4567_89AB_CDEF)
    }

    func testReadValueMovesReaderIndexOnlyOnSuccess() {
        var buffer = self.allocator.buffer(capacity: 16)
        buffer.writeValue(UInt16(0xBEEF))
        buffer.writeBytes([0x01])

        XCTAssertNil(buffer.readValue(as: UInt64.self))
        XCTAssertEqual(buffer.readerIndex, 0)

        XCTAssertEqual(buffer.readValue(as: UInt16.self), 0xBEEF)
        XCTAssertEqual(buffer.readerIndex, 2)
        XCTAssertNil(buffer.readValue(as: UInt16.self))
        XCTAssertEqual(buffer.readerIndex, 2)
        XCTAssertEqual(buffer.readValue(as: UInt8.self), 0x01)
        XCTAssertNil(buffer.readValue(as: UInt8.self))
    }

    func testGetValueOutOfBoundsReturnsNil() {
        var buffer = self.allocator.buffer(capacity: 16)
        buffer.writeValue(UInt32(1))

        XCTAssertNil(buffer.getValue(at: -1, as: UInt32.self))
        XCTAssertNil(buffer.getValue(at: 1, as: UInt32.self))
        XCTAssertNil(buffer.getValue(at: 4, as: UInt8.self))
        XCTAssertNil(buffer.getValue(at: Int.max, as: UInt8.self))
        XCTAssertNil(buffer.getValue(at: 0, as: UInt64.self))
        XCTAssertEqual(buffer.getValue(at: 0, as: UInt32.self), 1)
    }

    func testGetValueRespectsReaderIndex() {
        var buffer = self.allocator.buffer(capacity: 16)
        buffer.writeValue(UInt16(1))
        buffer.writeValue(UInt16(2))
        XCTAssertEqual(buffer.readValue(as: UInt16.self), 1)

        // Bytes before the reader index are no longer readable.
        XCTAssertNil(buffer.getValue(at: 0, as: UInt16.self))
        XCTAssertEqual(buffer.getValue(at: 2, as: UInt16.self), 2)
    }

    func testSetValueDoesNotMoveIndices() {
        var buffer = self.allocator.buffer(capacity: 16)
        buffer.setValue(UInt32(7), at: 0)
        XCTAssertEqual(buffer.readerIndex, 0)
        XCTAssertEqual(buffer.writerIndex, 0)
        XCTAssertEqual(buffer.readableBytes, 0)
    }

    func testWriteValueAppendsAndGrows() {
        var buffer = self.allocator.buffer(capacity: 1)
        for i in 0..<100 {
            buffer.writeValue(UInt64(i))
        }
        XCTAssertEqual(buffer.readableBytes, 100 * MemoryLayout<UInt64>.size)
        for i in 0..<100 {
            XCTAssertEqual(buffer.readValue(as: UInt64.self), UInt64(i))
        }
    }

    func testValueAPIsWorkOnSlices() {
        var buffer = self.allocator.buffer(capacity: 32)
        buffer.writeBytes([0xAA, 0xBB])
        buffer.writeValue(Duration.seconds(3))
        var slice = buffer.getSlice(at: 2, length: MemoryLayout<Duration>.size)!
        XCTAssertEqual(slice.readValue(as: Duration.self), Duration.seconds(3))
    }
}
#endif
