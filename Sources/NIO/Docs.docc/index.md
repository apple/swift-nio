# ``NIO`` <!-- SwiftNIO -->

Build event-driven, non-blocking, high-performance protocol servers and clients in Swift.

## Overview

SwiftNIO is a cross-platform, asynchronous, event-driven network application framework for rapid development of maintainable, high-performance protocol servers and clients.

It's like Netty, written for Swift.

### Repository organization

The SwiftNIO project is split across multiple repositories:

Repo | Usage
--|--
[swift-nio][repo-nio] | SwiftNIO core
[swift-nio-ssl][repo-nio-ssl] | TLS (SSL) support
[swift-nio-http2][repo-nio-http2] | HTTP/2 support
[swift-nio-extras][repo-nio-extras] | Useful additions around SwiftNIO
[swift-nio-transport-services][repo-nio-transport-services] | First-class support for macOS, iOS, tvOS, and watchOS
[swift-nio-ssh][repo-nio-ssh] | SSH support

### Modules

SwiftNIO has a number of products that provide different functionality. This package includes the following products:

- ``NIO``. This is an umbrella module exporting [NIOCore][module-core], [NIOEmbedded][module-embedded] and [NIOPosix][module-posix].
- [NIOCore][module-core]. This provides the core abstractions and types for using SwiftNIO (see ["Conceptual Overview"](#Conceptual-Overview) for more details). Most NIO extension projects that provide things like new [`EventLoop`s][el] and [`Channel`s][c] or new protocol implementations should only need to depend on [NIOCore][module-core].
- [NIOPosix][module-posix]. This provides the primary [`EventLoopGroup`][elg], [`EventLoop`][el], and [`Channel`s][c] for use on POSIX-based systems. This is our high performance core I/O layer. In general, this should only be imported by projects that plan to do some actual I/O, such as high-level protocol implementations or applications.
- [NIOEmbedded][module-embedded]. This provides [`NIOAsyncTestingChannel`][atc], [`NIOAsyncTestingEventLoop`][atel], [`EmbeddedChannel`][ec], and [`EmbeddedEventLoop`][eel] --- in-memory implementations of the [NIOCore][module-core] abstractions that provide fine-grained control over execution. Use these for testing or for driving protocol implementations without network I/O.
- [NIOConcurrencyHelpers][module-concurrency-helpers]. This provides a few low-level concurrency primitives that are used by NIO implementations, such as locks and atomics.
- [NIOFoundationCompat][module-foundation-compatibility]. This re-exports [NIOFoundationEssentialsCompat][module-foundation-essentials-compatibility] and adds full-Foundation APIs such as `JSONSerialization` and `RunLoop`-based waiting on `EventLoopFuture`.
- [NIOFoundationEssentialsCompat][module-foundation-essentials-compatibility]. This extends `ByteBuffer` and FoundationEssentials types (`Data`, `UUID`, `String.Encoding`, `JSONEncoder`, and `JSONDecoder`) for interoperability without depending on full Foundation.
- [NIOTLS][module-tls]. This provides a few common abstraction types for working with multiple TLS implementations. Note that this doesn't provide TLS itself: please investigate [swift-nio-ssl][repo-nio-ssl] and [swift-nio-transport-services][repo-nio-transport-services] for concrete implementations.
- [NIOHTTP1][module-http1]. This provides a low-level HTTP/1.1 protocol implementation.
- [NIOWebSocket][module-websocket]. This provides a low-level WebSocket protocol implementation.
- [NIOTestUtils][module-test-utilities]. This provides a number of helpers for testing projects that use SwiftNIO.
- [_NIOFileSystem][module-filesystem]. This provides `async` APIs for interacting with the file system.

### Conceptual overview

SwiftNIO is a low-level tool for building high-performance networking applications in Swift. It targets use cases where a “thread-per-connection” concurrency model is inefficient or untenable --- a common limitation in servers handling many low-utilization connections, such as HTTP servers.

To achieve this, SwiftNIO uses “non-blocking I/O” (hence the name). Unlike blocking I/O, the application doesn't wait while sending or receiving network data; instead, SwiftNIO asks the kernel to notify it when I/O operations can proceed without waiting.

SwiftNIO doesn't aim to provide high-level solutions like web frameworks. Instead, it provides the low-level building blocks for higher-level applications and frameworks. For most web applications, you'll use a higher-level Swift web framework built on top of SwiftNIO.

The following sections describe the low-level tools SwiftNIO provides and how they fit together. If you're already familiar with these concepts, skip ahead to the other sections of this document.

#### Basic architecture

The basic building blocks of SwiftNIO are the following 8 types of objects:

- [`EventLoopGroup`][elg], a protocol, provided by [NIOCore][module-core].
- [`EventLoop`][el], a protocol, provided by [NIOCore][module-core].
- [`Channel`][c], a protocol, provided by [NIOCore][module-core].
- [`ChannelHandler`][ch], a protocol, provided by [NIOCore][module-core].
- `Bootstrap`, several related structures, provided by [NIOCore][module-core].
- [`ByteBuffer`][bb], a struct, provided by [NIOCore][module-core].
- [`EventLoopFuture`][elf], a generic class, provided by [NIOCore][module-core].
- [`EventLoopPromise`][elp], a generic struct, provided by [NIOCore][module-core].

All SwiftNIO applications are ultimately constructed of these various components.

##### EventLoops and EventLoopGroups

The basic I/O primitive of SwiftNIO is the event loop. The event loop is an object that waits for events (usually I/O related events, such as "data received") to happen and then fires some kind of callback when they do. In almost all SwiftNIO applications there will be relatively few event loops: usually only one or two per CPU core the application wants to use. Generally speaking event loops run for the entire lifetime of your application, spinning in an endless loop dispatching events.

Event loops are gathered together into event loop *groups*. These groups provide a mechanism to distribute work around the event loops. For example, when listening for inbound connections the listening socket will be registered on one event loop. However, we don't want all connections that are accepted on that listening socket to be registered with the same event loop, as that would potentially overload one event loop while leaving the others empty. For that reason, the event loop group provides the ability to spread load across multiple event loops.

In SwiftNIO, [`MultiThreadedEventLoopGroup`][mtelg] (in [NIOPosix][module-posix]) creates threads using POSIX [`pthreads`][pthreads] and runs a `SelectableEventLoop` on each thread, using [`kqueue`][kqueue] or [`epoll`][epoll] to manage file descriptor events and dispatch work. For testing, [NIOEmbedded][module-embedded] provides [`EmbeddedEventLoop`][eel], an in-memory test event loop.

[`EventLoop`][el] instances own almost all other objects in a SwiftNIO application and are how all work runs. To ensure thread safety, dispatch work on SwiftNIO objects through their [`EventLoop`][el]. Understanding the event loop execution model is essential for building high-performance SwiftNIO applications.

##### Channels, channel handlers, channel pipelines, and channel contexts

While [`EventLoop`][el] instances are central to SwiftNIO, you rarely interact with them directly beyond creating [`EventLoopPromise`][elp] instances and scheduling work. Most of your time goes into working with [`Channel`][c] and [`ChannelHandler`][ch] types.

Almost every file descriptor in a SwiftNIO program is owned by a single [`Channel`][c], which manages its lifetime and processes its inbound and outbound events whenever the event loop notifies it.

On its own, a [`Channel`][c] isn't useful unless your application processes the data sent or received on the socket. That processing happens in the [`ChannelPipeline`][cp].

A [`ChannelPipeline`][cp] is an ordered sequence of [`ChannelHandler`][ch] objects that transform and forward events on a [`Channel`][c].

Each [`ChannelHandler`][ch] is an inbound handler, an outbound handler, or both. Inbound handlers process “inbound” events such as socket reads and remote closes; outbound handlers process “outbound” events such as writes, connection attempts, and local closes.

Read events flow from the front of the pipeline to the back, and write events flow from the back to the front. Any handler can emit inbound or outbound events to the next handler in the chain, letting you split reads, coalesce writes, delay connections, and perform arbitrary transformations.

[`ChannelHandler`][ch] types are designed as small, reusable components, each performing one specific data transformation. Keeping handlers focused lets you compose them flexibly and promotes encapsulation and reuse.

Each [`ChannelHandler`][ch] tracks its position in a [`ChannelPipeline`][cp] through a [`ChannelHandlerContext`][chc]. The context holds references to the previous and next handlers in the pipeline, ensuring a handler can always emit events while it remains in the pipeline.

SwiftNIO ships with built-in [`ChannelHandler`][ch] types (such as HTTP parsing) and [`Channel`][c] implementations: `ServerSocketChannel` for accepting inbound connections, `SocketChannel` for TCP connections, and `DatagramChannel` for UDP sockets (all in [NIOPosix][module-posix]), plus [`EmbeddedChannel`][ec] and [`NIOAsyncTestingChannel`][atc] for testing (in [NIOEmbedded][module-embedded]). For high-performance applications, place as much logic as possible inside [`ChannelHandler`][ch] implementations to avoid thread context-switching overhead.

###### A note on blocking

One of the important notes about [`ChannelPipeline`][cp]s is that they are thread-safe. This is very important for writing SwiftNIO applications, as it allows you to write much simpler [`ChannelHandler`][ch]s in the knowledge that they will not require synchronization.

However, this is achieved by dispatching all code on the [`ChannelPipeline`][cp] on the same thread as the [`EventLoop`][el]. This means that, as a general rule, [`ChannelHandler`][ch]s **must not** call blocking code without dispatching it to a background thread. If a [`ChannelHandler`][ch] blocks for any reason, all [`Channel`][c]s attached to the parent [`EventLoop`][el] will be unable to progress until the blocking call completes.

This is a common concern while writing SwiftNIO applications. If it is useful to write code in a blocking style, it is highly recommended that you dispatch work to a different thread when you're done with it in your pipeline.

##### Bootstrap

While it is possible to configure and register [`Channel`][c]s with [`EventLoop`][el]s directly, it is generally more useful to have a higher-level abstraction to handle this work.

For this reason, SwiftNIO ships a number of `Bootstrap` objects whose purpose is to streamline the creation of channels. Some `Bootstrap` objects also provide other functionality, such as support for Happy Eyeballs for making TCP connection attempts.

Currently SwiftNIO ships with three `Bootstrap` objects in the [NIOPosix][module-posix] module: [`ServerBootstrap`][sb], for bootstrapping listening channels; [`ClientBootstrap`][cb], for bootstrapping client TCP channels; and [`DatagramBootstrap`][db] for bootstrapping UDP channels.

##### ByteBuffer

The majority of the work in a SwiftNIO application involves shuffling buffers of bytes around. At the very least, data is sent and received to and from the network in the form of buffers of bytes. For this reason it's very important to have a high-performance data structure that is optimized for the kind of work SwiftNIO applications perform.

For this reason, SwiftNIO provides [`ByteBuffer`][bb], a fast copy-on-write byte buffer that forms a key building block of most SwiftNIO applications. This type is provided by the [NIOCore][module-core] module.

[`ByteBuffer`][bb] provides a number of useful features, and in addition provides a number of hooks to use it in an "unsafe" mode. This turns off bounds checking for improved performance, at the cost of potentially opening your application up to memory correctness problems.

In general, it is highly recommended that you use the [`ByteBuffer`][bb] in its safe mode at all times.

For more details on the API of [`ByteBuffer`][bb], please see our API documentation, linked below.

##### Promises and Futures

One major difference between writing concurrent code and writing synchronous code is that not all actions will complete immediately. For example, when you write data on a channel, it is possible that the event loop will not be able to immediately flush that write out to the network. For this reason, SwiftNIO provides [`EventLoopPromise<T>`][elp] and [`EventLoopFuture<T>`][elf] to manage operations that complete *asynchronously*. These types are provided by the [NIOCore][module-core] module.

An [`EventLoopFuture<T>`][elf] is essentially a container for the return value of a function that will be populated *at some time in the future*. Each [`EventLoopFuture<T>`][elf] has a corresponding [`EventLoopPromise<T>`][elp], which is the object that the result will be put into. When the promise is succeeded, the future will be fulfilled.

If you had to poll the future to detect when it completed that would be quite inefficient, so [`EventLoopFuture<T>`][elf] is designed to have managed callbacks. Essentially, you can chain callbacks off the future that will be executed when a result is available. The [`EventLoopFuture<T>`][elf] will even carefully arrange the scheduling to ensure that these callbacks always execute on the event loop that initially created the promise, which helps ensure that you don't need too much synchronization around [`EventLoopFuture<T>`][elf] callbacks.

Another important topic for consideration is the difference between how the promise passed to `close` works as opposed to `closeFuture` on a [`Channel`][c]. For example, the promise passed into `close` will succeed after the [`Channel`][c] is closed down but before the [`ChannelPipeline`][cp] is completely cleared out. This will allow you to take action on the [`ChannelPipeline`][cp] before it is completely cleared out, if needed. If it is desired to wait for the [`Channel`][c] to close down and the [`ChannelPipeline`][cp] to be cleared out without any further action, then the better option would be to wait for the `closeFuture` to succeed.

There are several functions for applying callbacks to [`EventLoopFuture<T>`][elf], depending on how and when you want them to execute. Details of these functions is left to the API documentation.

#### Design philosophy

SwiftNIO is a powerful tool for building networked applications and frameworks, focused on low-level I/O primitives and core protocol implementations rather than high-level application frameworks. Most server-side applications use higher-level frameworks built on SwiftNIO.

Applications that need maximum networking performance can use SwiftNIO directly to minimize abstraction overhead.

The core SwiftNIO repository includes foundational protocols such as HTTP/1.1, while decoupling most protocol implementations (including TLS and HTTP/2) into separate repositories so their release cycles can evolve independently.

## Topics

### Allocation tests

- <doc:Running-Alloction-Counting-Tests>
- <doc:Debugging-Allocation-Regressions>


<!-- links -->

[repo-nio]: https://github.com/apple/swift-nio
[repo-nio-extras]: https://github.com/apple/swift-nio-extras
[repo-nio-http2]: https://github.com/apple/swift-nio-http2
[repo-nio-ssl]: https://github.com/apple/swift-nio-ssl
[repo-nio-transport-services]: https://github.com/apple/swift-nio-transport-services
[repo-nio-ssh]: https://github.com/apple/swift-nio-ssh

[module-core]: ./NIOCore
[module-posix]: ./NIOPosix
[module-embedded]: ./NIOEmbedded
[module-concurrency-helpers]: ./NIOConcurrencyHelpers
[module-foundation-compatibility]: ./NIOFoundationCompat
[module-foundation-essentials-compatibility]: ./NIOFoundationEssentialsCompat
[module-http1]: ./NIOHTTP1
[module-tls]: ./NIOTLS
[module-websocket]: ./NIOWebSocket
[module-test-utilities]: ./NIOTestUtils
[module-filesystem]: ./_NIOFileSystem

[ch]: ./NIOCore/ChannelHandler
[c]: ./NIOCore/Channel
[chc]: ./NIOCore/ChannelHandlerContext
[atc]: ./NIOEmbedded/NIOAsyncTestingChannel
[atel]: ./NIOEmbedded/NIOAsyncTestingEventLoop
[ec]: ./NIOEmbedded/EmbeddedChannel
[el]: ./NIOCore/EventLoop
[eel]: ./NIOEmbedded/EmbeddedEventLoop
[elg]: ./NIOCore/EventLoopGroup
[bb]: ./NIOCore/ByteBuffer
[elf]: ./NIOCore/EventLoopFuture
[elp]: ./NIOCore/EventLoopPromise
[cp]: ./NIOCore/ChannelPipeline
[mtelg]: ./NIOPosix/MultiThreadedEventLoopGroup
[sb]: ./NIOPosix/ServerBootstrap
[cb]: ./NIOPosix/ClientBootstrap
[db]: ./NIOPosix/DatagramBootstrap
[pthreads]: https://en.wikipedia.org/wiki/POSIX_Threads
[kqueue]: https://en.wikipedia.org/wiki/Kqueue
[epoll]: https://en.wikipedia.org/wiki/Epoll

<!--
NIOCore NIOEmbedded NIOPosix NIOHTTP1 NIOFoundationCompat NIOWebSocket NIOConcurrencyHelpers NIOTLS NIOTestUtils
-->
