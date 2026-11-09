//
//  LoggerTests.swift
//  ZipVaneLog
//

import XCTest
@testable import ZipVaneLog

final class LoggerTests: XCTestCase {
    private var tempDirectory: URL!
    private var logger: Logger!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ZipVaneLogTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        logger?.flush()
        if let tempDirectory {
            try? FileManager.default.removeItem(at: tempDirectory)
        }
        try super.tearDownWithError()
    }

    private func makeLogger(
        maxFileSize: UInt64 = 10 * 1024 * 1024,
        fileMinimumLevel: LogLevel = .debug
    ) -> Logger {
        Logger(configuration: LogConfiguration(
            directory: tempDirectory,
            fileName: "test.log",
            maxFileSize: maxFileSize,
            fileMinimumLevel: fileMinimumLevel
        ))
    }

    private func logURL() -> URL {
        tempDirectory.appendingPathComponent("test.log")
    }

    func testWritesMessageToFile() throws {
        logger = makeLogger()
        logger.log(.info, "hello world", file: "/tmp/Foo.swift", function: "bar()", line: 42)
        logger.flush()

        let content = try XCTUnwrap(logger.getAllLogs())
        XCTAssertTrue(content.contains("hello world"))
        XCTAssertTrue(content.contains("[INFO]"))
        XCTAssertTrue(content.contains("Foo.swift:42"))
        XCTAssertTrue(content.contains("bar - hello world"))
    }

    func testLevelFiltering() throws {
        logger = makeLogger(fileMinimumLevel: .warning)
        logger.log(.debug, "should not appear")
        logger.log(.info, "nor this")
        logger.log(.error, "error passes")
        logger.flush()

        let content = try XCTUnwrap(logger.getAllLogs())
        XCTAssertFalse(content.contains("should not appear"))
        XCTAssertFalse(content.contains("nor this"))
        XCTAssertTrue(content.contains("error passes"))
    }

    func testRotationKeepsOldBackup() throws {
        logger = makeLogger(maxFileSize: 64 * 1024)
        let chunk = String(repeating: "x", count: 1024)
        for _ in 0..<80 {
            logger.log(.info, chunk)
        }
        logger.flush()

        let oldURL = tempDirectory.appendingPathComponent("test.log.old")
        XCTAssertTrue(FileManager.default.fileExists(atPath: oldURL.path))
        let newSize = (try FileManager.default.attributesOfItem(atPath: logURL().path)[.size] as? UInt64) ?? 0
        // 轮转后新文件不应明显超限（最多一条日志的余量）
        XCTAssertLessThan(newSize, 64 * 1024 + 2048)
    }

    func testClearAllLogs() throws {
        logger = makeLogger()
        logger.log(.info, "to be cleared")
        logger.flush()
        logger.clearAllLogs()
        logger.flush()

        XCTAssertNil(logger.getAllLogs())
        XCTAssertFalse(FileManager.default.fileExists(atPath: logURL().path))
    }

    func testConcurrentWrites() throws {
        logger = makeLogger()
        let group = DispatchGroup()
        let queue = DispatchQueue(label: "test.spawn", attributes: .concurrent)
        for i in 0..<200 {
            group.enter()
            queue.async {
                self.logger.log(.info, "concurrent \(i)")
                group.leave()
            }
        }
        group.wait()
        logger.flush()

        let content = try XCTUnwrap(logger.getAllLogs())
        let lines = content.split(separator: "\n")
        XCTAssertEqual(lines.count, 200, "并发 200 条日志应全部落盘且逐行完整")
    }

    func testLogLevelComparable() {
        XCTAssertTrue(LogLevel.debug < .info)
        XCTAssertTrue(LogLevel.info < .warning)
        XCTAssertTrue(LogLevel.warning < .error)
    }

    func testEmojiMapping() {
        XCTAssertEqual(LogLevel.debug.emoji, "🟢")
        XCTAssertEqual(LogLevel.info.emoji, "🔵")
        XCTAssertEqual(LogLevel.warning.emoji, "🟡")
        XCTAssertEqual(LogLevel.error.emoji, "🔴")
    }
}
