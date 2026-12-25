// snippet.hide
import NIOCore
import NIOHTTP1
import NIOPosix
import NIOWebSocket
// snippet.show

// snippet.makeFutureWithTask
func runExample(on eventLoop: any EventLoop) async throws -> Bool {
    let future = eventLoop.makeFutureWithTask {
        try await Task.sleep(nanoseconds: 1_000_000_000)
        return true
    }

    return try await future.get()
}
// snippet.end

// snippet.completeWithTask
func fulfill(_ promise: EventLoopPromise<Bool>) {
    let task = promise.completeWithTask {
        try await Task.sleep(nanoseconds: 1_000_000_000)
        return true
    }
    // `task` is a `@discardableResult Task<Void, Never>` that you can cancel if needed.
    _ = task
}
// snippet.end

// snippet.echoChannel
func echo(channel: any Channel) async throws {
    let asyncChannel = try await channel.eventLoop.submit {
        try NIOAsyncChannel<ByteBuffer, ByteBuffer>(
            wrappingChannelSynchronously: channel
        )
    }.get()

    try await asyncChannel.executeThenClose { inbound, outbound in
        for try await inboundData in inbound {
            try await outbound.write(inboundData)
        }
    }
}
// snippet.end

// snippet.serverBootstrap
@available(macOS 14.0, iOS 17.0, tvOS 17.0, watchOS 10.0, *)
func runEchoServer() async throws {
    let serverChannel = try await ServerBootstrap(group: MultiThreadedEventLoopGroup.singleton)
        .bind(
            host: "127.0.0.1",
            port: 1234
        ) { childChannel in
            // Runs on `childChannel.eventLoop` before I/O registration.
            childChannel.eventLoop.makeCompletedFuture {
                try NIOAsyncChannel<ByteBuffer, ByteBuffer>(
                    wrappingChannelSynchronously: childChannel
                )
            }
        }

    try await withThrowingDiscardingTaskGroup { group in
        try await serverChannel.executeThenClose { serverChannelInbound in
            for try await connectionChannel in serverChannelInbound {
                group.addTask {
                    do {
                        try await connectionChannel.executeThenClose { inbound, outbound in
                            for try await inboundData in inbound {
                                try await outbound.write(inboundData)
                            }
                        }
                    } catch {
                        // Catch per-connection errors so one failing client does not cancel the server.
                    }
                }
            }
        }
    }
}
// snippet.end

// snippet.clientBootstrap
func runEchoClient() async throws {
    let clientChannel = try await ClientBootstrap(group: MultiThreadedEventLoopGroup.singleton)
        .connect(
            host: "127.0.0.1",
            port: 1234
        ) { channel in
            channel.eventLoop.makeCompletedFuture {
                try NIOAsyncChannel<ByteBuffer, ByteBuffer>(
                    wrappingChannelSynchronously: channel
                )
            }
        }

    try await clientChannel.executeThenClose { inbound, outbound in
        try await outbound.write(ByteBuffer(string: "hello"))

        for try await inboundData in inbound {
            print(String(buffer: inboundData))
            // Break so `executeThenClose` closes the connection; the echo server
            // keeps it open until the client closes or half-closes.
            break
        }
    }
}
// snippet.end

// snippet.webSocketUpgrade
@available(macOS 13.0, iOS 16.0, tvOS 16.0, watchOS 9.0, *)
enum UpgradeResult: Sendable {
    case websocket(NIOAsyncChannel<WebSocketFrame, WebSocketFrame>)
    case notUpgraded
}

@available(macOS 13.0, iOS 16.0, tvOS 16.0, watchOS 9.0, *)
func connectWebSocket() async throws {
    let upgradeResult: EventLoopFuture<UpgradeResult> = try await ClientBootstrap(
        group: MultiThreadedEventLoopGroup.singleton
    )
    .connect(
        host: "127.0.0.1",
        port: 1234
    ) { channel in
        channel.eventLoop.makeCompletedFuture {
            let upgrader = NIOTypedWebSocketClientUpgrader<UpgradeResult>(
                upgradePipelineHandler: { channel, _ in
                    // Wrap the channel in a NIOAsyncChannel after the upgrade succeeds.
                    channel.eventLoop.makeCompletedFuture {
                        let asyncChannel = try NIOAsyncChannel<WebSocketFrame, WebSocketFrame>(
                            wrappingChannelSynchronously: channel
                        )
                        return UpgradeResult.websocket(asyncChannel)
                    }
                }
            )

            var headers = HTTPHeaders()
            headers.add(name: "Host", value: "127.0.0.1:1234")

            let requestHead = HTTPRequestHead(
                version: .http1_1,
                method: .GET,
                uri: "/",
                headers: headers
            )

            let clientUpgradeConfiguration = NIOTypedHTTPClientUpgradeConfiguration(
                upgradeRequestHead: requestHead,
                upgraders: [upgrader],
                notUpgradingCompletionHandler: { channel in
                    // Close the channel if you do not plan to use it for HTTP;
                    // otherwise, wrap it in an HTTP NIOAsyncChannel instead.
                    channel.close().map { UpgradeResult.notUpgraded }
                }
            )

            var pipelineConfig = NIOUpgradableHTTPClientPipelineConfiguration(
                upgradeConfiguration: clientUpgradeConfiguration
            )
            // Forward bytes arriving in the same read as the 101 response so
            // initial WebSocket frames are not dropped.
            pipelineConfig.leftOverBytesStrategy = .forwardBytes

            return try channel.pipeline.syncOperations.configureUpgradableHTTPClientPipeline(
                configuration: pipelineConfig
            )
        }
    }

    switch try await upgradeResult.get() {
    case .websocket(let websocketChannel):
        try await websocketChannel.executeThenClose { inbound, outbound in
            for try await frame in inbound {
                try await outbound.write(frame)
            }
        }
    case .notUpgraded:
        print("Upgrade declined")
    }
}
// snippet.end
