# ``NIOEmbedded``

Test channel handlers and event-loop code in memory without network I/O.

## Overview

``NIOEmbedded`` provides in-memory `Channel` and `EventLoop` implementations for unit testing protocol parsers, encoders, and channel handlers deterministically without opening sockets or waiting on real timers.

Choose the pair that matches your testing goals:

- Use ``NIOAsyncTestingChannel`` and ``NIOAsyncTestingEventLoop`` in Swift Concurrency (`async`/`await`) tests, where work may execute across threads.
- Use ``EmbeddedChannel`` and ``EmbeddedEventLoop`` in synchronous, single-threaded tests, where you drive I/O and advance scheduled time directly on the calling thread.

## Topics

### Async testing

Test channel pipelines and scheduled work from Swift Concurrency contexts.

- ``NIOAsyncTestingChannel``
- ``NIOAsyncTestingEventLoop``

### Synchronous testing

Test channel pipelines and scheduled work synchronously on the calling thread.

- ``EmbeddedChannel``
- ``EmbeddedEventLoop``
