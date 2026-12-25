# ``NIOFoundationEssentialsCompat``

Interoperate between SwiftNIO byte buffers and FoundationEssentials types.

## Overview

``NIOFoundationEssentialsCompat`` adds conversions and helpers between ``NIOCore/ByteBuffer`` and `FoundationEssentials` types without pulling in the full Foundation framework. On platforms where `FoundationEssentials` isn’t available, this module falls back to `Foundation`.

Importing ``NIOFoundationEssentialsCompat`` adds:

- **Converting between `ByteBuffer` and `Data`**: Initialize `Data` from a buffer with `Data(buffer:byteTransferStrategy:)` or create a buffer with `ByteBuffer(data:)` and `ByteBufferAllocator.buffer(data:)`. Read, peek, and write `Data`, `DataProtocol`, and `ContiguousBytes` values using `ByteBuffer.ByteTransferStrategy` to choose between copying and zero-copy wrapping.
- **Using `ByteBufferView` as Foundation byte collections**: `ByteBufferView` conforms to `ContiguousBytes`, `DataProtocol`, and `MutableDataProtocol`.
- **Encoding and decoding JSON**: Use `JSONEncoder` and `JSONDecoder` extensions alongside `ByteBuffer` helpers (`readJSONDecodable`, `getJSONDecodable`, `writeJSONEncodable`, and `setJSONEncodable`) to work with `Codable` types directly in buffers.
- **Working with strings and UUIDs**: Read and write strings with any `String.Encoding`, and serialize `UUID` values as 16 raw bytes.

If you also need `JSONSerialization` or `EventLoopFuture.waitSpinningRunLoop(inMode:file:line:)`, import `NIOFoundationCompat`, which re-exports this module.

## Topics

### Byte buffers

- ``NIOCore/ByteBuffer``
- ``NIOCore/ByteBufferAllocator``
- ``NIOCore/ByteBufferView``

### Errors

- ``ByteBufferFoundationError``
