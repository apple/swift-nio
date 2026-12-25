# Dynamic pipeline upgrades with Swift Concurrency

Negotiate protocols at runtime and hand off typed ``NIOAsyncChannel`` instances using NIO's typed upgrade and ALPN handlers.

## Overview

The basic asynchronous bootstrap patterns in <doc:swift-concurrency> assume you
know a channel's inbound and outbound types at compile time. In some protocols
— such as
[Application-Layer Protocol Negotiation](https://en.wikipedia.org/wiki/Application-Layer_Protocol_Negotiation)
(ALPN) or
[HTTP protocol upgrades](https://en.wikipedia.org/wiki/HTTP/1.1_Upgrade_header)
— the final pipeline configuration is only determined at runtime.

To preserve type safety in those cases, NIO provides typed ``ChannelHandler``
types and pipeline configuration helpers across `NIOTLS`, `NIOHTTP1`, and
`NIOWebSocket`:

1. `NIOTypedApplicationProtocolNegotiationHandler` (in `NIOTLS`) for TLS-based
   ALPN. Add it via `channel.pipeline.syncOperations.addHandler(_:)`, and read
   `protocolNegotiationResult` only after adding it to the pipeline.
2. `NIOTypedHTTPServerUpgradeHandler` and
   `configureUpgradableHTTPServerPipeline` (in `NIOHTTP1`) for server-side HTTP
   protocol upgrades.
3. `NIOTypedHTTPClientUpgradeHandler` and
   `configureUpgradableHTTPClientPipeline` (in `NIOHTTP1`) for client-side HTTP
   protocol upgrades.

Each of these types is generic over a `Sendable` result type representing the
possible runtime pipeline outcomes, so you can exhaustively switch over the
result after negotiation completes.

### Negotiating a client-side WebSocket upgrade

The following example negotiates a client-side WebSocket upgrade (typed
HTTP/WebSocket upgrade APIs require macOS 13, iOS 16, tvOS 16, watchOS 9, or
later):

@Snippet(path: "swift-nio/Snippets/SwiftConcurrency", slice: "webSocketUpgrade")

After configuring the pipeline to negotiate the upgrade, `await` the
`upgradeResult` future before switching over it. Protocol errors — such as a
malformed `101` response, an invalid `Sec-WebSocket-Accept` header, an upstream
channel error, or a mid-handshake close — cause `upgradeResult.get()` to throw
rather than return `.notUpgraded`.

> Warning: Do not replace `upgradeResult.get()` with
> ``EventLoopFuture/getAbandoningOnCancel()`` when the upgrade result can hold a
> ``NIOAsyncChannel``. If task cancellation races with a succeeding upgrade,
> abandoning the future drops the newly created ``NIOAsyncChannel`` without
> calling `executeThenClose`, triggering a `preconditionFailure` on `deinit`.

### Multiplexing protocols

Multiplexing protocols — such as HTTP/2 in
[swift-nio-http2](https://github.com/apple/swift-nio-http2) — follow the same
typed async pattern: after protocol negotiation, they expose a typed
asynchronous interface for consuming inbound child streams and opening outbound
streams as ``NIOAsyncChannel`` instances.
