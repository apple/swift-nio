# Per-Message GSO and GRO on Linux

Use Generic Segmentation Offload (GSO) and Generic Receive Offload (GRO) on a per-message basis for fine-grained control over UDP datagram segmentation and aggregation.

## Overview

Generic Segmentation Offload (GSO) and Generic Receive Offload (GRO) are Linux kernel features that enable efficient handling of UDP datagrams by offloading segmentation and aggregation work to the kernel or network interface card (NIC).

SwiftNIO provides per-message APIs for both features, allowing dynamic control over segmentation and aggregation on a datagram-by-datagram basis. This offers more flexibility than channel-wide configuration, which requires static segment sizes known ahead of time.

### Generic Segmentation Offload (GSO)

GSO lets you send a single large buffer (a “superbuffer”) that the kernel automatically splits into multiple UDP datagrams of a specified segment size. Instead of creating many small datagrams in your application, you write one superbuffer and let the kernel handle segmentation.

**Benefits:**
- Reduced application overhead by avoiding manual buffer segmentation
- Lower CPU usage as the kernel or NIC performs segmentation
- Improved throughput for high-volume UDP applications

### Generic Receive Offload (GRO)

GRO is the reverse of GSO: the kernel aggregates multiple received UDP datagrams into a single larger buffer (a “superbuffer”) before delivering it to your application. When enabled with per-message metadata, you also receive the original segment size used for aggregation.

**Benefits:**
- Fewer read syscalls and event loop iterations
- Reduced per-packet processing overhead
- Better performance for applications receiving many small datagrams

## Per-Message GSO

The per-message GSO API allows you to specify segmentation parameters for each datagram write, rather than configuring a static segment size for the entire channel.

### Enabling Per-Message GSO

To use per-message GSO, set the `segmentSize` field in `AddressedEnvelope.Metadata` when writing datagrams:

```swift
import NIOCore
import NIOPosix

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
```

The kernel will automatically split `largeBuffer` into 10 separate UDP datagrams of 1000 bytes each.

### Mixing GSO and Non-GSO Writes

You can freely mix writes with and without per-message GSO on the same channel:

```swift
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

let write1 = channel.write(gsoEnvelope)
let write2 = channel.write(normalEnvelope)
channel.flush()
```

## Per-Message GRO

The per-message GRO API provides segment size information for each received aggregated datagram through the same `AddressedEnvelope.Metadata.segmentSize` field used for GSO.

### Enabling Per-Message GRO

To enable per-message GRO segment size reporting, you must:

1. Enable channel-level GRO using `ChannelOptions.datagramReceiveOffload`
2. Enable per-message segment size reporting using `ChannelOptions.datagramReceiveSegmentSize`
3. Configure an appropriate receive buffer allocator to accommodate aggregated datagrams

```swift
import NIOCore
import NIOPosix

// Enable GRO on the channel
try await channel.setOption(.datagramReceiveOffload, value: true)

// Enable per-message segment size reporting
try await channel.setOption(.datagramReceiveSegmentSize, value: true)

// Configure a larger receive buffer to accommodate aggregated datagrams
let largeBufferAllocator = FixedSizeRecvByteBufferAllocator(capacity: 65536)
try await channel.setOption(.recvAllocator, value: largeBufferAllocator)
```

### Reading Segment Size from Received Datagrams

When you receive an aggregated datagram, the `segmentSize` field in the metadata contains the original segment size:

```swift
// In your channel handler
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
```

### Buffer Allocator Considerations

When using GRO, ensure your receive buffer allocator provides buffers large enough to hold aggregated datagrams. The default datagram channel allocator uses 2048-byte fixed buffers, which may be too small:

```swift
// Instead of the default 2048-byte buffers, use larger buffers
let allocator = FixedSizeRecvByteBufferAllocator(capacity: 65536)  // 64KB buffers
try await channel.setOption(.recvAllocator, value: allocator)
```

If the receive buffer is too small, the kernel can't aggregate as many datagrams, reducing the effectiveness of GRO.

## Platform requirements and limitations

### Linux-only feature

Per-message GSO and GRO are supported only on Linux. Using them on other platforms fails with errors:

- **GSO**: Writing an envelope with `segmentSize` set fails the write promise with `ChannelError.operationUnsupported`.
- **GRO**: Setting `ChannelOptions.datagramReceiveSegmentSize` fails with `ChannelError.operationUnsupported`.

### Kernel version requirements

- **GSO**: Requires Linux kernel 4.18 or newer
- **GRO**: Requires Linux kernel 5.10 or newer

### Detect runtime support

Check for GSO and GRO support at runtime using the `System` APIs:

```swift
import NIOPosix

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
```

### Error handling

Error handling for GSO and GRO is similar to standard datagram error handling, with one key difference: a single promise can't report individualized errors for each datagram within a superbuffer. The kernel returns a single status for a send or receive covering multiple datagrams, and split writes may not affect _all_ datagrams in the superbuffer. If the _final_ superbuffer write succeeds, the promise succeeds even if earlier writes failed.

If you try to use GSO on an unsupported platform without checking support first, the promise fails with `.operationUnsupported` and no writes occur.
