# ``NIOWebSocket``

Upgrade HTTP connections and exchange WebSocket frames in SwiftNIO.

## Overview

``NIOWebSocket`` implements the WebSocket framing protocol (RFC 6455) on top of SwiftNIO channels and HTTP/1.1 upgrades. Use this module to negotiate WebSocket upgrades on clients and servers, encode and decode frames, aggregate fragmented messages, and handle protocol errors.

## Topics

### Connection upgrades

Upgrade HTTP/1.1 client and server pipelines to WebSocket.

- ``NIOTypedWebSocketServerUpgrader``
- ``NIOTypedWebSocketClientUpgrader``
- ``NIOWebSocketServerUpgrader``
- ``NIOWebSocketClientUpgrader``
- ``WebSocketUpgrader``
- ``NIOWebClientSocketUpgrader``

### WebSocket frames

Read, write, and aggregate WebSocket frames on an upgraded channel.

- ``WebSocketFrame``
- ``WebSocketOpcode``
- ``NIOWebSocketFrameAggregator``
- ``WebSocketMaskingKey``

### Errors and close codes

- ``WebSocketErrorCode``
- ``NIOWebSocketError``
- ``NIOWebSocketUpgradeError``

### Framing handlers

Configure framing and error handling manually when you don’t use an upgrader.

- ``WebSocketFrameDecoder``
- ``WebSocketFrameEncoder``
- ``WebSocketProtocolErrorHandler``
