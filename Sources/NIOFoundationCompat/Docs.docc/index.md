# ``NIOFoundationCompat``

Interoperate between SwiftNIO byte buffers, event-loop futures, and Foundation types.

## Overview

``NIOFoundationCompat`` bridges SwiftNIO and Foundation, re-exporting everything in `NIOFoundationEssentialsCompat` and adding APIs that depend on the full Foundation framework.

### ByteBuffer and Data interoperability

Through `NIOFoundationEssentialsCompat`, importing ``NIOFoundationCompat`` adds conversions and helpers between `ByteBuffer` and Foundation types:

- **Reading and writing `Data`**: Convert between `ByteBuffer` and `Data` with `Data(buffer:byteTransferStrategy:)`, `ByteBuffer(data:)`, `ByteBufferAllocator.buffer(data:)`, and `ByteBuffer` methods such as `readData(length:)`, `getData(at:length:)`, `peekData(length:byteTransferStrategy:)`, `writeData(_:)`, and `setData(_:at:)`. Use `ByteBuffer.ByteTransferStrategy` to control whether `Data` copies bytes or wraps the buffer’s storage without copying.
- **Buffer views as Foundation byte collections**: `ByteBufferView` conforms to `ContiguousBytes`, `DataProtocol`, and `MutableDataProtocol`.
- **JSON, strings, and UUIDs**: Encode and decode `Codable` values directly to and from a `ByteBuffer` with `JSONEncoder` and `JSONDecoder` extensions, read and write strings with any `String.Encoding`, and serialize `UUID` values as 16 raw bytes.

### Full Foundation additions

In addition to the re-exported `NIOFoundationEssentialsCompat` APIs, ``NIOFoundationCompat`` provides:

- `JSONSerialization.jsonObject(with:options:)` for parsing JSON directly from a `ByteBuffer`.
- `EventLoopFuture.waitSpinningRunLoop(inMode:file:line:)` for synchronously waiting on a future while spinning the current `RunLoop` (on platforms other than WASI).

If you only need `Data`, `UUID`, `String.Encoding`, and `Codable` interoperability without depending on full Foundation, import `NIOFoundationEssentialsCompat` directly.

## Topics

### Event loop futures

- ``NIOCore/EventLoopFuture``
