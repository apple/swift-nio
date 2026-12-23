# NIO and Swift Concurrency

This article explains how to interface between NIO and Swift Concurrency.

NIO was created before native concurrency support existed in Swift, so NIO
solved several problems that now have language-level solutions. Since the
introduction of Swift Concurrency, NIO has added features that make
interoperating between NIO's ``Channel`` eventing system and Swift Concurrency
primitives as straightforward as possible. For deeper guidance on event-loop
isolation, executors, and `Sendable` versus `sending`, see
<doc:loops-futures-concurrency>.

## EventLoopFuture and EventLoopPromise bridges

The first bridges that NIO introduced added methods on ``EventLoopFuture``,
``EventLoopPromise``, and ``EventLoop`` to move between Swift Concurrency and
NIO:

- Use ``EventLoopFuture/get()`` (or ``EventLoopFuture/getAbandoningOnCancel()``)
  to `await` a future's result from `async` code.
- Use ``EventLoop/makeFutureWithTask(_:)`` to create a new future completed by
  an `async` closure, or ``EventLoopPromise/completeWithTask(_:)`` to fulfill an
  existing promise.

Because values cross between an ``EventLoop`` and Swift Concurrency's executor,
the values passed out of ``EventLoopFuture/get()`` or produced by the `async`
closure in ``EventLoop/makeFutureWithTask(_:)`` and
``EventLoopPromise/completeWithTask(_:)`` must conform to `Sendable`. If you
need to transfer a non-`Sendable` value that isn't shared with any other
isolation domain (using Swift's `sending` mechanism), use
``EventLoop/makeFutureWithTaskSending(_:)`` or
``EventLoopPromise/completeWithTaskSending(_:)`` instead. NIO also provides
`async` equivalents for blocking APIs that are unavailable in `async` contexts,
such as ``EventLoopGroup/shutdownGracefully()`` in place of
``EventLoopGroup/syncShutdownGracefully()``, as well as `async` wrappers on
``Channel`` and ``ChannelPipeline`` backed by ``EventLoopFuture/get()``.

> Warning: ``EventLoopFuture/get()`` does not support task cancellation. If you
> need to return promptly on cancellation, use
> ``EventLoopFuture/getAbandoningOnCancel()``. It throws `CancellationError`
> when the `Task` is canceled; however, it merely _abandons_ the future --- the
> operation backing the future is likely still ongoing, and if completion races
> with cancellation, the future's result or error may be returned instead of
> `CancellationError`. Any backing ``EventLoopPromise`` that you created must
> still be completed to avoid leaking the promise in debug builds.

The following example creates a future from an `async` closure and awaits its
result:

@Snippet(path: "swift-nio/Snippets/SwiftConcurrency", slice: "makeFutureWithTask")

When you already have an ``EventLoopPromise``, fulfill it with
``EventLoopPromise/completeWithTask(_:)``:

@Snippet(path: "swift-nio/Snippets/SwiftConcurrency", slice: "completeWithTask")

> Note: ``EventLoop/makeFutureWithTask(_:)`` and
> ``EventLoopPromise/completeWithTask(_:)`` (along with their `Sending`
> variants) create an unstructured `Task` under the hood. Their `body` closure
> runs on Swift's global concurrent executor, not on the ``EventLoop`` (only
> completing the promise hops back to the event loop). Canceling an enclosing
> `Task` does not cancel the unstructured task: ``EventLoop/makeFutureWithTask(_:)``
> discards its `Task` handle internally so it cannot be canceled, whereas
> ``EventLoopPromise/completeWithTask(_:)`` returns the handle so you can cancel
> it explicitly.

## Channel bridges

The ``EventLoopFuture`` and ``EventLoopPromise`` bridges let `async` code
interact with request-response APIs, but NIO's ``Channel`` contains a
``ChannelPipeline`` — a bidirectional streaming pipeline. Bridging a streaming
pipeline into Swift Concurrency requires types that preserve the channel's
back pressure and writability guarantees.

NIO provides ``NIOThrowingAsyncSequenceProducer``,
``NIOAsyncSequenceProducer``, and ``NIOAsyncWriter`` as the foundation for
bridging a ``Channel``. Built on top of those types, ``NIOAsyncChannel`` wraps a
``Channel`` and exposes a structured Swift Concurrency interface.

### NIOThrowingAsyncSequenceProducer and NIOAsyncSequenceProducer

``NIOThrowingAsyncSequenceProducer`` and ``NIOAsyncSequenceProducer`` are
asynchronous sequences analogous to Swift's `AsyncThrowingStream` and
`AsyncStream`. They provide a back-pressured bridge between a synchronous
producer and an asynchronous consumer. Both types are unicast: calling
`makeAsyncIterator()` more than once triggers a `fatalError`.

Because these types are highly configurable and generic, they offer strong
performance, but they are awkward to use and easy to get wrong. Don't expose
them directly in your public API; wrap them in your own `AsyncSequence` instead.

### NIOAsyncWriter

``NIOAsyncWriter`` bridges an asynchronous producer to a synchronous consumer
with back pressure, allowing the consumer to pause the producer by suspending
``NIOAsyncWriter/yield(_:)`` or ``NIOAsyncWriter/yield(contentsOf:)``. As with
the sequence producers, don't expose ``NIOAsyncWriter`` in your public API.

### NIOAsyncChannel

``NIOAsyncChannel`` combines the foundational types to bridge both the read and
write sides of a ``Channel`` into Swift Concurrency. Wrap a ``Channel`` using
``NIOAsyncChannel/init(wrappingChannelSynchronously:configuration:)-5np3k`` (or
``NIOAsyncChannel/init(wrappingChannelSynchronously:configuration:)-86tlx`` for
inbound-only channels where `Outbound == Never`). Under the hood, this
initializer adds a single duplex ``ChannelHandler`` at the end of the channel's
pipeline to bridge inbound reads and outbound writes.

> Important: ``NIOAsyncChannel/init(wrappingChannelSynchronously:configuration:)-5np3k``
> enforces `channel.eventLoop.preconditionInEventLoop()` and crashes at runtime
> if called off the channel's ``EventLoop``. Always call it on the channel's
> event loop (for example, inside a bootstrap's channel initializer).

Use `executeThenClose` to interact with the channel's inbound stream and
outbound writer (the direct `inbound` and `outbound` properties are deprecated).
When the closure passed to `executeThenClose` exits — whether normally or by
throwing — `executeThenClose` finishes the outbound writer, closes the
``Channel``, and awaits `channel.closeFuture.get()`. The underlying handler
itself does not close the channel when reading and writing finish; if
``NIOAsyncChannel/Configuration/isOutboundHalfClosureEnabled`` is `true`
(the default is `false`), finishing the outbound writer only half-closes the
outbound side.

> Warning: Dropping an active ``NIOAsyncChannel`` (where `Outbound != Never`)
> without calling `executeThenClose` triggers a `preconditionFailure` on
> `deinit` because the underlying ``NIOAsyncWriter`` was never finished.

The following example wraps an existing channel on its event loop, then consumes
inbound data and echoes it back outbound:

@Snippet(path: "swift-nio/Snippets/SwiftConcurrency", slice: "echoChannel")

> Note: ``NIOAsyncChannelInboundStream`` is unicast — creating more than one
> iterator triggers a `fatalError`. ``NIOAsyncChannel`` also intentionally does
> not expose user events or raw writability and `read()` signals; handle those
> in a ``ChannelHandler`` instead.

You can customize back pressure and half-closure behavior through
``NIOAsyncChannel/Configuration`` (by default, `backPressureStrategy` uses a
high-low watermark of `lowWatermark: 2` and `highWatermark: 10`, and
`isOutboundHalfClosureEnabled` is `false`). For testing and stream processing,
``NIOAsyncChannelInboundStream`` and ``NIOAsyncChannelOutboundWriter`` also
provide `makeTestingStream()` and `makeTestingWriter()`, and NIO provides
`AsyncSequence` helpers such as `decode(using:)` and `splitLines()`.

Be careful about *when* you wrap a ``Channel`` so you do not lose reads. For
example, a channel created by a `ServerBootstrap` for an inbound connection can
start producing reads as soon as it registers its I/O — which happens right
after your channel initializer runs. To avoid losing reads, wrap the channel
before I/O registration completes. Similarly, when a pipeline includes a
protocol negotiation handler that exchanges data before modifying the pipeline,
wrap the ``Channel`` in a ``NIOAsyncChannel`` at the point where negotiation
completes.

## Asynchronous bootstrap methods

`NIOPosix` provides generic asynchronous methods on `ServerBootstrap`,
`ClientBootstrap`, `DatagramBootstrap`, `NIOPipeBootstrap`, and
`NIORawSocketBootstrap` so you can configure pipelines and wrap channels at the
right point in their lifecycle. (`NIOClientTCPBootstrap` in `NIOCore` does not
provide these `async` methods, and bootstrap instances themselves are not
`Sendable`.)

The following sections show how to use `ServerBootstrap` and `ClientBootstrap`
from `NIOPosix` with ``NIOAsyncChannel``.

### ServerBootstrap

`ServerBootstrap` creates stream servers over TCP, UNIX domain sockets, VSOCK,
or MPTCP. Its async `bind` methods create a listening socket (or wrap an
already-bound socket descriptor) and return a ``NIOAsyncChannel`` that yields
inbound child connections. The following example sets up a TCP echo server and
wraps each inbound connection in a ``NIOAsyncChannel``:

@Snippet(path: "swift-nio/Snippets/SwiftConcurrency", slice: "serverBootstrap")

In this example, the trailing closure of `bind` runs on each child channel's
``EventLoop`` before I/O registration, which satisfies
``NIOAsyncChannel/init(wrappingChannelSynchronously:configuration:)-5np3k``'s
event-loop precondition and prevents dropped reads. The resulting
`serverChannel` is a ``NIOAsyncChannel`` whose inbound type is
`NIOAsyncChannel<ByteBuffer, ByteBuffer>` and whose outbound type is `Never`
(with default accept back pressure and `AcceptBackoffHandler` installed
automatically). Each inbound connection's inbound and outbound types are
`ByteBuffer`, matching the tail of its pipeline.

> Important: Use `withThrowingDiscardingTaskGroup` (available on macOS 14,
> iOS 17, tvOS 17, watchOS 10, and later) so completed connection tasks are
> reaped automatically. A standard task group retains finished child tasks until
> the group exits, which leaks memory in a long-running server.

Handle errors inside each `group.addTask` closure rather than letting them
propagate to the task group. In a throwing discarding task group, an uncaught
error from any child task cancels the remaining tasks and exits the group,
causing a single failing client connection to shut down the entire server.

### ClientBootstrap

`ClientBootstrap` creates stream clients over TCP, UNIX domain sockets, VSOCK,
MPTCP, or pre-connected sockets. The following example connects to the echo
server above, sends `"hello"`, reads the echoed response, and closes the
connection:

@Snippet(path: "swift-nio/Snippets/SwiftConcurrency", slice: "clientBootstrap")

Unlike `ServerBootstrap.bind`, `ClientBootstrap.connect` returns the output of
the channel initializer directly (here, `NIOAsyncChannel<ByteBuffer, ByteBuffer>`).

> Note: Keep three runtime details in mind when using async bootstraps:
>
> - `ClientBootstrap.connect(host:port:)` uses Happy Eyeballs and may invoke
>   `channelInitializer` multiple times across parallel IPv4/IPv6 attempts;
>   create any stateful ``ChannelHandler`` instances inside the closure.
> - ``NIOAsyncChannel``'s `Inbound` type must match the `InboundOut` type at the
>   tail of the pipeline, or reading triggers a `fatalError`.
> - Async `bind` and `connect` await ``EventLoopFuture/get()`` internally and
>   do not support task cancellation while in flight.

### Dynamic pipeline modifications

The bootstrap examples above assume you know the channel's types at compile
time. In some protocols — such as
[Application-Layer Protocol Negotiation](https://en.wikipedia.org/wiki/Application-Layer_Protocol_Negotiation)
(ALPN) or
[HTTP protocol upgrades](https://en.wikipedia.org/wiki/HTTP/1.1_Upgrade_header)
— the final pipeline configuration is only determined at runtime. To preserve
type safety in those cases, NIO provides typed ``ChannelHandler`` types and pipeline
configuration helpers across `NIOTLS`, `NIOHTTP1`, and `NIOWebSocket`:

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
result after negotiation completes. The following example negotiates a
client-side WebSocket upgrade (typed HTTP/WebSocket upgrade APIs require
macOS 13, iOS 16, tvOS 16, watchOS 9, or later):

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

## NIOAny

In NIO 2.78.0, several methods that take ``NIOAny`` as a parameter began
emitting deprecation warnings. These deprecation warnings stand in for the
concurrency warnings you would otherwise encounter under Swift 6.

The deprecated methods are defined on ``ChannelOutboundInvoker`` and
``ChannelInboundInvoker``. You most commonly encounter them when calling
outbound methods on ``Channel`` (which conforms to ``ChannelOutboundInvoker``)
or inbound and outbound methods on ``ChannelPipeline`` (which conforms to
``ChannelInvoker``). Because those methods can be called both on and off the
``EventLoop`` to which a ``Channel`` is bound, they may send the value across an
isolation boundary into the ``EventLoop``. That requires the value to be
`Sendable` (or transferred with `sending`), and ``NIOAny`` cannot conform to
`Sendable`.

By contrast, ``ChannelHandlerContext`` also conforms to ``ChannelInvoker``, but
its ``NIOAny`` methods are intentionally not deprecated because
``ChannelHandlerContext`` is not `Sendable` and is confined to its
``EventLoop``.

For most call sites, remove the ``NIOAny`` wrapper and call the generic
`Sendable` overload instead, which wraps the value in ``NIOAny`` for you:

- ``Channel`` provides generic `Sendable` replacements for all five outbound
  ``NIOAny`` methods (`write`, `writeAndFlush`, and their `promise:` and
  `async` variants).
- ``ChannelPipeline`` provides generic `Sendable` overloads for
  `fireChannelRead(_:)`, `write(_:promise:)`, and `writeAndFlush(_:promise:)`.
  For `EventLoopFuture`-returning or `async` writes, call the method on
  ``Channel`` or pass an explicit promise.

When you need to pass a non-`Sendable` value into the pipeline, use the
``NIOAny``-taking methods on ``ChannelPipeline/SynchronousOperations``,
accessed through ``ChannelPipeline/syncOperations`` (these still require
wrapping the value in ``NIOAny``).

> Important: Neither the Swift compiler nor ``ChannelPipeline/syncOperations``
> enforces event-loop isolation at compile time or in release builds (its
> methods only assert in debug builds). You must already be executing on the
> channel's ``EventLoop`` before calling `syncOperations`. If a non-`Sendable`
> value originates off the event loop and isn't shared elsewhere, transfer it
> onto the loop with ``NIOLoopBound`` (`NIOLoopBound(sending:eventLoop:)`)
> inside `channel.eventLoop.execute { ... }`.

## General guidance

### Where should your code live?

Before the introduction of Swift Concurrency, both network protocol
implementations and business logic were often written as ``ChannelHandler``
types. While that made it easier to get started, implementing business logic
inside channel handlers forces it to maintain all of the invariants of the
``ChannelHandler`` protocol — often requiring complex state machines — and
tightly couples your business logic to NIO.

We recommend implementing your business logic using Swift Concurrency
primitives and the asynchronous bootstrap methods with ``NIOAsyncChannel``.
Keep network protocol implementations — as well as logic that needs user events
or raw writability and `read()` signals — in ``ChannelHandler`` implementations.
