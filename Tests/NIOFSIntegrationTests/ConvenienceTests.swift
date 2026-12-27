//===----------------------------------------------------------------------===//
//
// This source file is part of the SwiftNIO open source project
//
// Copyright (c) 2023 Apple Inc. and the SwiftNIO project authors
// Licensed under Apache License v2.0
//
// See LICENSE.txt for license information
// See CONTRIBUTORS.txt for the list of SwiftNIO project authors
//
// SPDX-License-Identifier: Apache-2.0
//
//===----------------------------------------------------------------------===//

import NIOConcurrencyHelpers
import NIOCore
import NIOFS
import NIOPosix
import XCTest

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Android)
import Android
#endif

@available(macOS 10.15, iOS 13.0, watchOS 6.0, tvOS 13.0, *)
final class ConvenienceTests: XCTestCase {
    override func setUpWithError() throws {
        #if os(Windows)
        throw XCTSkip("The NIOFileSystem family is not yet functional on Windows")
        #endif
    }

    static let fs = FileSystem.shared

    func testWriteStringToFile() async throws {
        let path = try await Self.fs.temporaryFilePath()
        let bytesWritten = try await "some text".write(toFileAt: path)
        XCTAssertEqual(bytesWritten, 9)

        let bytes = try await ByteBuffer(contentsOf: path, maximumSizeAllowed: .bytes(1024))
        XCTAssertEqual(bytes, ByteBuffer(string: "some text"))
    }

    func testWriteSequenceToFile() async throws {
        let path = try await Self.fs.temporaryFilePath()
        let byteSequence = stride(from: UInt8(0), to: UInt8(64), by: 1)
        let bytesWritten = try await byteSequence.write(toFileAt: path)
        XCTAssertEqual(bytesWritten, 64)

        let bytes = try await ByteBuffer(contentsOf: path, maximumSizeAllowed: .bytes(1024))
        XCTAssertEqual(bytes, ByteBuffer(bytes: byteSequence))
    }

    func testWriteAsyncSequenceOfBytesToFile() async throws {
        let path = try await Self.fs.temporaryFilePath()
        let stream = AsyncStream(UInt8.self) { continuation in
            for byte in UInt8(0)..<64 {
                continuation.yield(byte)
            }
            continuation.finish()
        }

        let bytesWritten = try await stream.write(toFileAt: path)
        XCTAssertEqual(bytesWritten, 64)

        let bytes = try await ByteBuffer(contentsOf: path, maximumSizeAllowed: .bytes(1024))
        XCTAssertEqual(bytes, ByteBuffer(bytes: Array(0..<64)))
    }

    func testWriteAsyncSequenceOfChunksToFile() async throws {
        let path = try await Self.fs.temporaryFilePath()
        let stream = AsyncStream([UInt8].self) { continuation in
            for lowerByte in stride(from: UInt8(0), to: 64, by: 8) {
                continuation.yield(Array(lowerByte..<lowerByte + 8))
            }
            continuation.finish()
        }

        let bytesWritten = try await stream.write(toFileAt: path)
        XCTAssertEqual(bytesWritten, 64)

        let bytes = try await ByteBuffer(contentsOf: path, maximumSizeAllowed: .bytes(1024))
        XCTAssertEqual(bytes, ByteBuffer(bytes: Array(0..<64)))
    }

    // MARK: - String + FileSystem

    func testStringFromFullFile() async throws {
        let path = try await Self.fs.temporaryFilePath()
        try await "some text".write(toFileAt: path)

        let string = try await String(contentsOf: path, maximumSizeAllowed: .bytes(1024))
        XCTAssertEqual(string, "some text")
    }

    func testStringFromPartOfAFile() async throws {
        let path = try await Self.fs.temporaryFilePath()
        try await "some text".write(toFileAt: path)

        await XCTAssertThrowsFileSystemErrorAsync {
            try await String(contentsOf: path, maximumSizeAllowed: .bytes(4))
        }
    }

    // MARK: - Array + FileSystem
    func testArrayFromFullFile() async throws {
        let path = try await Self.fs.temporaryFilePath()
        try await Array("some text".utf8).write(toFileAt: path)
        let array = try await Array(contentsOf: path, maximumSizeAllowed: .bytes(1024))
        XCTAssertEqual(array, Array("some text".utf8))
    }

    // MARK: - Descriptor use

    #if !os(Windows)
    func testReadingFileDoesNotHoldDescriptorBetweenJobs() async throws {
        for contents in ["some text", ""] {
            let path = try await Self.fs.temporaryFilePath()
            try await contents.write(toFileAt: path)

            let observed = try await Self.countOpenDescriptorsBetweenJobs(path: path) { fileSystem in
                let buffer = try await ByteBuffer(
                    contentsOf: path,
                    maximumSizeAllowed: .bytes(1024),
                    fileSystem: fileSystem
                )
                XCTAssertEqual(buffer, ByteBuffer(string: contents))
            }
            XCTAssertEqual(observed, 0, "contents: '\(contents)'")
        }
    }

    func testWritingFileDoesNotHoldDescriptorBetweenJobs() async throws {
        let path = try await Self.fs.temporaryFilePath()
        try await "some text".write(toFileAt: path)

        let observed = try await Self.countOpenDescriptorsBetweenJobs(path: path) { fileSystem in
            try await "more".write(
                toFileAt: path,
                options: .modifyFile(createIfNecessary: false),
                fileSystem: fileSystem
            )
        }
        XCTAssertEqual(observed, 0)

        let string = try await String(contentsOf: path, maximumSizeAllowed: .bytes(1024))
        XCTAssertEqual(string, "more text")
    }

    func testReadingLargeFileIsSplitIntoSeveralJobs() async throws {
        let path = try await Self.fs.temporaryFilePath()
        let size = Int64(64 * 1024 * 1024 + 1)
        _ = try await Self.fs.withFileHandle(forWritingAt: path) { handle in
            try await handle.write(contentsOf: [1], toAbsoluteOffset: size - 1)
        }

        let observed = try await Self.countOpenDescriptorsBetweenJobs(path: path) { fileSystem in
            let bytes = try await ByteBuffer(contentsOf: path, maximumSizeAllowed: .unlimited, fileSystem: fileSystem)
            XCTAssertEqual(bytes.readableBytes, Int(size))
            XCTAssertEqual(bytes.getInteger(at: Int(size) - 1), UInt8(1))
        }
        XCTAssertEqual(observed, 1)
    }

    /// Runs `body` with a file system which has a single thread and returns the most descriptors open for the
    /// file at `path` between any two of the jobs run by the file system.
    private static func countOpenDescriptorsBetweenJobs(
        path: NIOFilePath,
        body: (FileSystem) async throws -> Void
    ) async throws -> Int {
        var file = stat()
        XCTAssertEqual(stat(path.description, &file), 0)
        let (device, inode) = (file.st_dev, file.st_ino)

        let threadPool = NIOThreadPool(numberOfThreads: 1)
        threadPool.start()

        let state = NIOLockedValueBox((mostOpen: 0, isDone: false))

        // There's always one of these in the queue so it runs before any job submitted after another finishes.
        @Sendable func check(_: NIOThreadPool.WorkItemState) {
            // New descriptors use the lowest available value, so there's no need to look at all of them.
            let open = (Int32(0)..<1024).count {
                var info = stat()
                return fstat($0, &info) == 0 && info.st_dev == device && info.st_ino == inode
            }
            let isDone = state.withLockedValue {
                $0.mostOpen = max($0.mostOpen, open)
                return $0.isDone
            }
            if !isDone {
                threadPool.submit(check)
            }
        }
        threadPool.submit(check)

        let result: Result<Void, Error>
        do {
            result = .success(try await body(FileSystem(threadPool: threadPool)))
        } catch {
            result = .failure(error)
        }

        state.withLockedValue { $0.isDone = true }
        try await threadPool.shutdownGracefully()
        try result.get()
        return state.withLockedValue { $0.mostOpen }
    }
    #endif

    // MARK: - Reading whole files

    func testReadFileLargerThanMaximumSizeAllowed() async throws {
        let path = try await Self.fs.temporaryFilePath()
        try await "some text".write(toFileAt: path)

        // More than a 'ByteBuffer' can hold is never allowed, no matter how small the file is.
        for maximumSizeAllowed in [ByteCount.bytes(8), .bytes(0), .gibibytes(8)] {
            await XCTAssertThrowsFileSystemErrorAsync {
                try await ByteBuffer(contentsOf: path, maximumSizeAllowed: maximumSizeAllowed)
            } onError: { error in
                XCTAssertEqual(error.code, .resourceExhausted)
            }
        }

        for maximumSizeAllowed in [ByteCount.bytes(9), .unlimited] {
            let bytes = try await ByteBuffer(contentsOf: path, maximumSizeAllowed: maximumSizeAllowed)
            XCTAssertEqual(bytes, ByteBuffer(string: "some text"))
        }
    }

    #if os(Linux) || os(Android)
    func testReadFileWithContentsButNoSize() async throws {
        // The stack is close to the end of the file, which is too long for a single read.
        let string = try await String(contentsOf: "/proc/self/maps", maximumSizeAllowed: .mebibytes(16))
        XCTAssertTrue(string.contains("[stack]"))
    }
    #endif

    #if !os(Windows)
    func testReadPipeUntilEndOfFile() async throws {
        // This is more than a pipe can hold, so a single read never returns all of it.
        let contents = ByteBuffer(repeating: 1, count: 1024 * 1024)

        try await withPipePeer(peerEnd: .write) { peer, fd in
            try peer.writeAll(fd, contents)
        } test: { _, path in
            let bytes = try await ByteBuffer(contentsOf: NIOFilePath(path), maximumSizeAllowed: .mebibytes(1))
            XCTAssertEqual(bytes, contents)
        }
    }
    #endif

    func testFailedWriteDoesNotCreateFile() async throws {
        let path = try await Self.fs.temporaryFilePath()

        await XCTAssertThrowsFileSystemErrorAsync {
            // The offset is invalid.
            try await "some text".write(toFileAt: path, absoluteOffset: -1)
        }

        let info = try await Self.fs.info(forFileAt: path)
        XCTAssertNil(info)
    }
}
