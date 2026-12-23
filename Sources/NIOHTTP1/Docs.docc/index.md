# ``NIOHTTP1``

Parse, encode, and upgrade HTTP/1.1 connections in SwiftNIO.

## Overview

``NIOHTTP1`` provides HTTP/1.1 client and server support on top of ``NIOCore`` channels. It models HTTP requests and responses as streaming message parts — head, body chunks, and trailers — so you can process large payloads incrementally without buffering entire messages in memory.

To add HTTP/1.1 support to a channel, use the ``NIOCore/ChannelPipeline`` configuration helpers (such as `configureHTTPServerPipeline`, `addHTTPClientHandlers`, and the upgradable pipeline methods), which install the appropriate encoders, decoders, and protocol handlers for you. For applications that prefer working with complete messages, use ``NIOHTTPServerRequestAggregator`` or ``NIOHTTPClientResponseAggregator``.

## Topics

### Requests, responses, and headers

- ``HTTPRequestHead``
- ``HTTPResponseHead``
- ``HTTPHeaders``
- ``HTTPMethod``
- ``HTTPResponseStatus``
- ``HTTPVersion``

### Streaming message parts

- ``HTTPPart``
- ``HTTPServerRequestPart``
- ``HTTPServerResponsePart``
- ``HTTPClientRequestPart``
- ``HTTPClientResponsePart``

### Message aggregation

Buffer streaming parts into complete HTTP requests or responses.

- ``NIOHTTPServerRequestAggregator``
- ``NIOHTTPServerRequestFull``
- ``NIOHTTPClientResponseAggregator``
- ``NIOHTTPClientResponseFull``
- ``NIOHTTPObjectAggregatorEvent``

### Server protocol upgrades

Negotiate upgrades from HTTP/1.1 to protocols such as WebSocket or HTTP/2 on a server.

- ``NIOUpgradableHTTPServerPipelineConfiguration``
- ``NIOTypedHTTPServerUpgradeConfiguration``
- ``NIOTypedHTTPServerProtocolUpgrader``
- ``NIOTypedHTTPServerUpgradeHandler``
- ``HTTPServerUpgradeHandler``
- ``HTTPServerProtocolUpgrader``
- ``NIOHTTPServerUpgradeSendableConfiguration``
- ``NIOHTTPServerUpgradeConfiguration``
- ``HTTPServerUpgradeEvents``
- ``HTTPUpgradeConfiguration``

### Client protocol upgrades

Request protocol upgrades from HTTP/1.1 on a client connection.

- ``NIOUpgradableHTTPClientPipelineConfiguration``
- ``NIOTypedHTTPClientUpgradeConfiguration``
- ``NIOTypedHTTPClientProtocolUpgrader``
- ``NIOTypedHTTPClientUpgradeHandler``
- ``NIOHTTPClientUpgradeHandler``
- ``NIOHTTPClientProtocolUpgrader``
- ``NIOHTTPClientUpgradeSendableConfiguration``
- ``NIOHTTPClientUpgradeConfiguration``

### Decoding and encoding

Configure HTTP/1.1 coders manually when you don’t use the pipeline setup helpers.

- ``HTTPRequestDecoder``
- ``HTTPResponseDecoder``
- ``HTTPRequestEncoder``
- ``HTTPResponseEncoder``
- ``HTTPDecoder``
- ``HTTPDecoderKind``
- ``NIOHTTPDecoderLimitConfiguration``
- ``NIOInformationalResponseStrategy``
- ``RemoveAfterUpgradeStrategy``

### Server and validation handlers

- ``HTTPServerPipelineHandler``
- ``HTTPServerProtocolErrorHandler``
- ``NIOHTTPRequestHeadersValidator``
- ``NIOHTTPResponseHeadersValidator``

### Errors

- ``HTTPParserError``
- ``NIOHTTPDecoderError``
- ``NIOHTTPResponseEncoderError``
- ``NIOHTTPObjectAggregatorError``
- ``HTTPServerUpgradeErrors``
- ``NIOHTTPClientUpgradeError``
