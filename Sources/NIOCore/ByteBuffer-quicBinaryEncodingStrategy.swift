//===----------------------------------------------------------------------===//
//
// This source file is part of the SwiftNIO open source project
//
// Copyright (c) 2024 Apple Inc. and the SwiftNIO project authors
// Licensed under Apache License v2.0
//
// See LICENSE.txt for license information
// See CONTRIBUTORS.txt for the list of SwiftNIO project authors
//
// SPDX-License-Identifier: Apache-2.0
//
//===----------------------------------------------------------------------===//

extension ByteBuffer {
    /// A ``NIOBinaryIntegerEncodingStrategy`` which encodes bytes as defined in RFC 9000 § 16
    public struct QUICBinaryEncodingStrategy: NIOBinaryIntegerEncodingStrategy, Sendable {
        /// All possible values for how many bytes a QUIC encoded integer can be
        public enum IntegerLength: Int, Sendable {
            case one = 1
            case two = 2
            case four = 4
            case eight = 8

            /// The QUIC integer length closest to `value`.
            ///
            /// A QUIC variable-length integer occupies 1, 2, 4 or 8 bytes, so a value such as
            /// 3 has no exact representation. Values below eight round up to the next valid
            /// length; values above it saturate at ``IntegerLength/eight``.
            @inlinable
            public init(roundingFrom value: Int) {
                switch value {
                case ...1: self = .one
                case 2: self = .two
                case 3, 4: self = .four
                default: self = .eight
                }
            }
        }

        /// The number of bytes used to write integers with this strategy.
        ///
        /// This is only relevant when calling ``ByteBuffer/writeLengthPrefixed(strategy:writeData:)``.
        public var requiredBytesIntegerLength: IntegerLength

        /// An estimate of the bytes required to write integers using this strategy
        ///
        /// A QUIC variable-length integer is 1, 2, 4 or 8 bytes long, so only those values are
        /// representable. Prefer ``requiredBytesIntegerLength``, which can only hold a valid
        /// length. Assigning a value here rounds to the closest valid length.
        @inlinable
        public var requiredBytesHint: Int {
            get {
                self.requiredBytesIntegerLength.rawValue
            }
            @available(
                *,
                deprecated,
                message:
                    "Set requiredBytesIntegerLength instead: a QUIC integer is 1, 2, 4 or 8 bytes long, so other values cannot be represented exactly."
            )
            set {
                self.requiredBytesIntegerLength = IntegerLength(roundingFrom: newValue)
            }
        }

        /// Creates a QUIC variable-length integer encoding strategy with a size hint.
        ///
        /// > Note: Prefer to use the APIs directly on `ByteBuffer`, such as ``ByteBuffer/writeEncodedInteger(_:strategy:)``, and pass `.quic` rather than initializing an instance of this strategy directly.
        /// - Parameter requiredBytesHint: An estimate of the bytes required to write integers using this strategy. This parameter is only relevant if calling ``ByteBuffer/writeLengthPrefixed(strategy:writeData:)``.
        @inlinable
        public init(requiredBytesHint: IntegerLength) {
            self.requiredBytesIntegerLength = requiredBytesHint
        }

        @inlinable
        public func readInteger<IntegerType: FixedWidthInteger>(
            as: IntegerType.Type,
            from buffer: inout ByteBuffer
        ) -> IntegerType? {
            guard let firstByte = buffer.getInteger(at: buffer.readerIndex, as: UInt8.self) else {
                return nil
            }

            // Look at the first two bits to work out the length, then read that, mask off the top two bits, and
            // extend to integer. The value comes from the peer, so if it doesn't fit `IntegerType` we return nil
            // without moving the reader index, as for a short read, rather than trapping.
            switch firstByte & 0xC0 {
            case 0x00:
                // Easy case.
                buffer.moveReaderIndex(forwardBy: 1)
                return IntegerType(firstByte & ~0xC0)
            case 0x40:
                // Length is two bytes long, read the next one.
                guard let raw = buffer.getInteger(at: buffer.readerIndex, as: UInt16.self),
                    let value = IntegerType(exactly: raw & ~(0xC0 << 8))
                else {
                    return nil
                }
                buffer.moveReaderIndex(forwardBy: 2)
                return value
            case 0x80:
                // Length is 4 bytes long.
                guard let raw = buffer.getInteger(at: buffer.readerIndex, as: UInt32.self),
                    let value = IntegerType(exactly: raw & ~(0xC0 << 24))
                else {
                    return nil
                }
                buffer.moveReaderIndex(forwardBy: 4)
                return value
            case 0xC0:
                // Length is 8 bytes long.
                guard let raw = buffer.getInteger(at: buffer.readerIndex, as: UInt64.self),
                    let value = IntegerType(exactly: raw & ~(0xC0 << 56))
                else {
                    return nil
                }
                buffer.moveReaderIndex(forwardBy: 8)
                return value
            default:
                fatalError("Unreachable")
            }
        }

        /// Calculates the minimum number of bytes needed to encode an integer using this strategy
        /// - Parameter integer: The integer to be encoded
        /// - Returns: The number of bytes needed to encode it
        @inlinable
        public static func bytesNeededForInteger<IntegerType: FixedWidthInteger>(_ integer: IntegerType) -> Int {
            // We must cast the integer to UInt64 here
            // Otherwise, an integer can fall through to the default case
            // E.g., if someone calls this function with UInt8.max (which is 255), they would not hit the first case (0..<63)
            // The second case cannot be represented at all in UInt8, because 16383 is too big
            // Swift will end up creating the 16383 literal as 0, and thus we will fall all the way through to the default
            switch UInt64(integer) {
            case 0...63:
                return 1
            case 0...16383:
                return 2
            case 0...1_073_741_823:
                return 4
            case 0...4_611_686_018_427_387_903:
                return 8
            default:
                fatalError("QUIC variable-length integer outside of valid range")
            }
        }

        @inlinable
        public func writeInteger<IntegerType: FixedWidthInteger>(
            _ integer: IntegerType,
            to buffer: inout ByteBuffer
        ) -> Int {
            self.writeInteger(integer, reservedCapacity: 0, to: &buffer)
        }

        @inlinable
        public func writeInteger<IntegerType: FixedWidthInteger>(
            _ integer: IntegerType,
            reservedCapacity: Int,
            to buffer: inout ByteBuffer
        ) -> Int {
            if reservedCapacity > 8 {
                fatalError("Reserved space for QUIC encoded integer must be at most 8 bytes")
            }
            // Use more space than necessary in order to fill the reserved space
            // This will avoid a memmove
            // If the needed space is more than the reserved, we can't avoid the move
            switch IntegerLength(roundingFrom: max(reservedCapacity, Self.bytesNeededForInteger(integer))) {
            case .one:
                // Easy, store the value. The top two bits are 0 so we don't need to do any masking.
                return buffer.writeInteger(UInt8(truncatingIfNeeded: integer))
            case .two:
                // Set the top two bit mask, then write the value.
                let value = UInt16(truncatingIfNeeded: integer) | (0x40 << 8)
                return buffer.writeInteger(value)
            case .four:
                // Set the top two bit mask, then write the value.
                let value = UInt32(truncatingIfNeeded: integer) | (0x80 << 24)
                return buffer.writeInteger(value)
            case .eight:
                // Set the top two bit mask, then write the value.
                let value = UInt64(truncatingIfNeeded: integer) | (0xC0 << 56)
                return buffer.writeInteger(value)
            }
        }
    }
}

extension NIOBinaryIntegerEncodingStrategy where Self == ByteBuffer.QUICBinaryEncodingStrategy {
    /// Encodes bytes as defined in RFC 9000 § 16
    /// - Parameter requiredBytesHint: An estimate of the bytes required to write integers using this strategy. This parameter is only relevant if calling ``ByteBuffer/writeLengthPrefixed(strategy:writeData:)``
    /// - Returns: An instance of ``ByteBuffer/QUICBinaryEncodingStrategy``
    @inlinable
    public static func quic(
        requiredBytesHint: ByteBuffer.QUICBinaryEncodingStrategy.IntegerLength
    ) -> ByteBuffer.QUICBinaryEncodingStrategy {
        ByteBuffer.QUICBinaryEncodingStrategy(requiredBytesHint: requiredBytesHint)
    }

    /// Encodes bytes as defined in RFC 9000 § 16
    @inlinable
    public static var quic: ByteBuffer.QUICBinaryEncodingStrategy { .quic(requiredBytesHint: .four) }
}
