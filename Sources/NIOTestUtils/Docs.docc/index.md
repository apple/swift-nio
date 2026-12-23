# ``NIOTestUtils``

Verify decoders, count channel events, and run in-process HTTP/1.1 test servers.

## Overview

``NIOTestUtils`` provides testing utilities that complement `NIOEmbedded`. Use this module to validate `ByteToMessageDecoder` implementations against arbitrary byte-chunking boundaries, count channel handler events in a pipeline, and drive client tests against an in-process HTTP/1.1 server.

## Topics

### Decoder and handler verification

Validate streaming decoders and count inbound and outbound channel events.

- ``ByteToMessageDecoderVerifier``
- ``EventCounterHandler``

### HTTP/1.1 test server

Run an in-process HTTP/1.1 server to inspect incoming requests and send scripted responses.

- ``NIOHTTP1TestServer``
- ``NIOHTTP1TestServerError``
