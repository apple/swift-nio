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

@Snippet(path: "swift-nio/Snippets/GSOAndGRO", slice: "enableGSO")

The kernel will automatically split `largeBuffer` into 10 separate UDP datagrams of 1000 bytes each.

### Mixing GSO and Non-GSO Writes

You can freely mix writes with and without per-message GSO on the same channel:

@Snippet(path: "swift-nio/Snippets/GSOAndGRO", slice: "mixWrites")

## Per-Message GRO

The per-message GRO API provides segment size information for each received aggregated datagram through the same `AddressedEnvelope.Metadata.segmentSize` field used for GSO.

### Enabling Per-Message GRO

To enable per-message GRO segment size reporting, you must:

1. Enable channel-level GRO using `ChannelOptions.datagramReceiveOffload`
2. Enable per-message segment size reporting using `ChannelOptions.datagramReceiveSegmentSize`
3. Configure an appropriate receive buffer allocator to accommodate aggregated datagrams

@Snippet(path: "swift-nio/Snippets/GSOAndGRO", slice: "enableGRO")

### Reading Segment Size from Received Datagrams

When you receive an aggregated datagram, the `segmentSize` field in the metadata contains the original segment size:

@Snippet(path: "swift-nio/Snippets/GSOAndGRO", slice: "readSegmentSize")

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

Check for GSO and GRO support at runtime using the `System` APIs from `NIOCore`:

@Snippet(path: "swift-nio/Snippets/GSOAndGRO", slice: "runtimeSupport")

### Error handling

Error handling for GSO and GRO is similar to standard datagram error handling, with one key difference: a single promise can't report individualized errors for each datagram within a superbuffer. Because the kernel returns only one status per send or receive, a single return code covers multiple datagrams — but not necessarily _all_ datagrams in the superbuffer, since writes can be split across multiple syscalls. As a result, if the _final_ superbuffer write succeeds, the promise succeeds even if an earlier write failed.

If you try to use GSO on an unsupported platform without checking support first, the promise fails with `.operationUnsupported` and no writes occur.
