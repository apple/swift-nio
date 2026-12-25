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

// `ConvertibleFromBytes` and `ConvertibleToBytes` first shipped in the Swift 6.4 standard library.
#if compiler(>=6.4)
extension ByteBuffer {
    /// Read a value off this `ByteBuffer`, move the reader index forward by the value's byte size and return the result.
    ///
    /// The bytes are copied as they are, in the host's memory layout. There is no endianness conversion. Use
    /// ``readInteger(endianness:as:)`` if the byte order matters.
    ///
    /// - Parameters:
    ///   - as: the desired `ConvertibleFromBytes` type (optional parameter)
    /// - Returns: A value deserialized from this `ByteBuffer` or `nil` if there aren't enough bytes readable.
    @inlinable
    public mutating func readValue<T: ConvertibleFromBytes>(as: T.Type = T.self) -> T? {
        guard let result = self.getValue(at: self.readerIndex, as: T.self) else {
            return nil
        }
        self._moveReaderIndex(forwardBy: MemoryLayout<T>.size)
        return result
    }

    /// Get the value at `index` from this `ByteBuffer`. Does not move the reader index.
    /// The selected bytes must be readable or else `nil` will be returned.
    ///
    /// The bytes are copied as they are, in the host's memory layout. There is no endianness conversion. Use
    /// ``getInteger(at:endianness:as:)`` if the byte order matters.
    ///
    /// - Parameters:
    ///   - index: The starting index of the bytes for the value into the `ByteBuffer`.
    ///   - as: the desired `ConvertibleFromBytes` type (optional parameter)
    /// - Returns: A value deserialized from this `ByteBuffer` or `nil` if the bytes of interest are not readable.
    @inlinable
    public func getValue<T: ConvertibleFromBytes>(at index: Int, as: T.Type = T.self) -> T? {
        guard let range = self.rangeWithinReadableBytes(index: index, length: MemoryLayout<T>.size) else {
            return nil
        }

        return self.withUnsafeReadableBytes { ptr in
            ptr.loadUnaligned(fromByteOffset: range.startIndex, as: T.self)
        }
    }

    /// Returns the value at the current reader index without advancing it.
    ///
    /// This method is equivalent to calling `getValue(at: readerIndex, ...)`
    ///
    /// - Parameters:
    ///   - as: The desired `ConvertibleFromBytes` type (optional parameter).
    /// - Returns: A value deserialized from this `ByteBuffer` or `nil` if the bytes are not readable.
    @inlinable
    public func peekValue<T: ConvertibleFromBytes>(as: T.Type = T.self) -> T? {
        self.getValue(at: self.readerIndex, as: `as`)
    }

    /// Write `value` into this `ByteBuffer`, moving the writer index forward appropriately.
    ///
    /// The bytes are written as they are, in the host's memory layout. There is no endianness conversion. Use
    /// ``writeInteger(_:endianness:as:)`` if the byte order matters.
    ///
    /// - Parameters:
    ///   - value: The value to serialize.
    ///   - as: the desired `ConvertibleToBytes` type (optional parameter)
    /// - Returns: The number of bytes written.
    @discardableResult
    @inlinable
    public mutating func writeValue<T: ConvertibleToBytes>(_ value: T, as: T.Type = T.self) -> Int {
        let bytesWritten = self.setValue(value, at: self.writerIndex)
        self._moveWriterIndex(forwardBy: bytesWritten)
        return bytesWritten
    }

    /// Write `value` into this `ByteBuffer` starting at `index`. This does not alter the writer index.
    ///
    /// The bytes are written as they are, in the host's memory layout. There is no endianness conversion. Use
    /// ``setInteger(_:at:endianness:as:)`` if the byte order matters.
    ///
    /// - Parameters:
    ///   - value: The value to serialize.
    ///   - index: The index of the first byte to write.
    ///   - as: the desired `ConvertibleToBytes` type (optional parameter)
    /// - Returns: The number of bytes written.
    @discardableResult
    @inlinable
    public mutating func setValue<T: ConvertibleToBytes>(_ value: T, at index: Int, as: T.Type = T.self) -> Int {
        var value = value
        return Swift.withUnsafeBytes(of: &value) { ptr in
            self.setBytes(ptr, at: index)
        }
    }
}
#endif
