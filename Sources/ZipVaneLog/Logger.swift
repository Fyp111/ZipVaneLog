//
//  Logger.swift
//  ZipVaneLog
//
//  日志管理类：多级别记录、控制台输出、文件落盘、自动轮转
//

import Foundation

/// 日志配置
public struct LogConfiguration: Sendable {
    /// 日志文件所在目录，nil 时使用默认目录（Application Support/Logs，
    /// 对用户不可见——Documents 里的日志文件会出现在用户文件列表里）
    public var directory: URL?
    /// 日志文件名
    public var fileName: String
    /// 单个日志文件最大字节数，超过后滚动到 `.old` 备份
    public var maxFileSize: UInt64
    /// 控制台输出的最低级别
    public var consoleMinimumLevel: LogLevel
    /// 文件落盘的最低级别（Release 下 debug 最低为 .info）
    public var fileMinimumLevel: LogLevel
    /// 是否在控制台打印（Xcode 控制台 / stdout）
    public var printToConsole: Bool

    public init(
        directory: URL? = nil,
        fileName: String = "zipvane.log",
        maxFileSize: UInt64 = 10 * 1024 * 1024,
        consoleMinimumLevel: LogLevel = .debug,
        fileMinimumLevel: LogLevel = .debug,
        printToConsole: Bool = true
    ) {
        self.directory = directory
        self.fileName = fileName
        self.maxFileSize = max(maxFileSize, 64 * 1024)
        self.consoleMinimumLevel = consoleMinimumLevel
        self.fileMinimumLevel = fileMinimumLevel
        self.printToConsole = printToConsole
    }

    /// 默认日志目录（各平台统一用 Application Support/Logs，用户不可见）
    static func defaultDirectory() -> URL? {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        return base?.appendingPathComponent("Logs", isDirectory: true)
    }
}

/// 日志管理类
///
/// 线程安全：所有文件写入都在私有串行队列上执行，句柄复用避免每条日志 open/close。
public final class Logger: @unchecked Sendable {
    /// 默认单例
    public static let shared = Logger()

    // MARK: - 私有状态

    private let fileManager = FileManager.default
    /// 日志写入串行队列
    private let queue = DispatchQueue(label: "com.zipvane.log")
    /// 日期格式化器（DateFormatter 非线程安全，访问需加锁）
    private let dateFormatter: DateFormatter
    private let formatterLock = NSLock()
    /// 复用的文件句柄
    private var fileHandle: FileHandle?
    /// 配置的读写锁（queue 之外也可能被读，如 logFileURL）
    private var _configuration: LogConfiguration
    private let configLock = NSLock()

    /// 当前配置的快照
    public var configuration: LogConfiguration {
        configLock.lock()
        defer { configLock.unlock() }
        return _configuration
    }

    // MARK: - 初始化

    /// 创建日志器
    /// - Parameter configuration: 日志配置，nil 时使用默认配置
    public init(configuration: LogConfiguration = LogConfiguration()) {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        self.dateFormatter = formatter
        self._configuration = configuration
        rotateOnLaunchIfNeeded()
    }

    deinit {
        if let handle = fileHandle {
            try? handle.close()
        }
    }

    // MARK: - 公开 API

    /// 更新配置（立即生效，句柄会重建）
    public func updateConfiguration(_ newConfiguration: LogConfiguration) {
        configLock.lock()
        _configuration = newConfiguration
        configLock.unlock()
        queue.async { [weak self] in
            self?.closeFileHandle()
        }
    }

    /// 记录日志
    ///
    /// - Parameters:
    ///   - level: 日志级别
    ///   - message: 日志消息
    ///   - file: 调用文件（默认 `#file`）
    ///   - function: 调用函数（默认 `#function`）
    ///   - line: 调用行号（默认 `#line`）
    public func log(
        _ level: LogLevel,
        _ message: String,
        file: String = #file,
        function: String = #function,
        line: Int = #line
    ) {
        let config = configuration

        // Release 包不落盘/不打印 debug 级别日志，避免无谓的 IO
        #if !DEBUG
        let effectiveConsoleLevel: LogLevel = max(config.consoleMinimumLevel, .info)
        let effectiveFileLevel: LogLevel = max(config.fileMinimumLevel, .info)
        #else
        let effectiveConsoleLevel = config.consoleMinimumLevel
        let effectiveFileLevel = config.fileMinimumLevel
        #endif

        let fileName = (file as NSString).lastPathComponent
        let timestamp = timestamp()
        let functionOnly = functionName(function)

        if config.printToConsole, level >= effectiveConsoleLevel {
            let consoleMessage = """
            \(level.emoji) [\(level.rawValue)] \(timestamp) [\(fileName):\(line)] \(functionOnly) - \(message)
            """
            print(consoleMessage)
        }

        guard level >= effectiveFileLevel else { return }

        let fileMessage = "\(timestamp) [\(level.rawValue)] [\(fileName):\(line)] \(functionOnly) - \(message)\n"
        queue.async { [weak self] in
            self?.writeToDisk(fileMessage, config: config)
        }
    }

    /// 读取全部日志内容
    ///
    /// - Returns: 日志全文；文件不存在或不可读时返回 nil
    public func getAllLogs() -> String? {
        let url = logFileURL()
        guard let data = try? Data(contentsOf: url) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// 清除全部日志（同时关闭并重建句柄）
    public func clearAllLogs() {
        let url = logFileURL()
        queue.async { [weak self] in
            guard let self else { return }
            self.closeFileHandle()
            try? self.fileManager.removeItem(at: url)
            try? self.fileManager.removeItem(at: url.deletingPathExtension().appendingPathExtension("log.old"))
        }
    }

    /// 同步等待队列中未写完的日志落盘（用于导出日志前调用）
    public func flush() {
        queue.sync { }
    }

    // MARK: - 内部实现

    /// 线程安全地格式化当前时间
    private func timestamp() -> String {
        formatterLock.lock()
        defer { formatterLock.unlock() }
        return dateFormatter.string(from: Date())
    }

    /// 剥掉 Swift 闭包里 `#function` 带的括号尾巴
    private func functionName(_ function: String) -> String {
        if let idx = function.firstIndex(of: "(") {
            return String(function[function.startIndex..<idx])
        }
        return function
    }

    /// 日志文件 URL（计算属性形式，读配置时加锁）
    private func logFileURL() -> URL {
        let config = configuration
        let directory = config.directory ?? LogConfiguration.defaultDirectory() ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return directory.appendingPathComponent(config.fileName)
    }

    /// 首次启动时检查旧文件大小，超限则滚动
    private func rotateOnLaunchIfNeeded() {
        let url = logFileURL()
        guard let attributes = try? fileManager.attributesOfItem(atPath: url.path),
              let fileSize = attributes[.size] as? UInt64,
              fileSize > configuration.maxFileSize else {
            return
        }
        performRotation(at: url)
    }

    /// 把当前日志滚动为 `.old` 备份（保留上一份，不直接丢日志）
    private func performRotation(at url: URL) {
        let oldURL = url.deletingPathExtension().appendingPathExtension("log.old")
        // 滚动前把上上份 .old 删掉
        try? fileManager.removeItem(at: oldURL)
        if fileManager.fileExists(atPath: url.path) {
            try? fileManager.moveItem(at: url, to: oldURL)
        }
    }

    /// 串行队列内执行：写一条日志到磁盘
    private func writeToDisk(_ message: String, config: LogConfiguration) {
        let url = logFileURL()
        guard let data = message.data(using: .utf8) else { return }

        // 复用句柄：仅在首次或文件被轮转/清理后重新打开
        if fileHandle == nil {
            openFileHandle(at: url)
        }
        guard let handle = fileHandle else { return }

        // 运行期滚动：超限时滚动到 .old，再继续写新文件
        if handle.offsetInFile > config.maxFileSize {
            try? handle.close()
            fileHandle = nil
            performRotation(at: url)
            openFileHandle(at: url)
            guard let reopened = fileHandle else { return }
            do {
                try reopened.write(contentsOf: data)
            } catch {
                try? reopened.close()
                fileHandle = nil
            }
            return
        }

        do {
            try handle.write(contentsOf: data)
        } catch {
            // 写入失败（磁盘满 / 句柄失效）时关闭句柄，下次调用重建
            try? handle.close()
            fileHandle = nil
        }
    }

    private func openFileHandle(at url: URL) {
        let directory = url.deletingLastPathComponent()
        if !fileManager.fileExists(atPath: directory.path) {
            try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        if !fileManager.fileExists(atPath: url.path) {
            fileManager.createFile(atPath: url.path, contents: nil)
        }
        fileHandle = try? FileHandle(forWritingTo: url)
        fileHandle?.seekToEndOfFile()
    }

    private func closeFileHandle() {
        if let handle = fileHandle {
            try? handle.close()
        }
        fileHandle = nil
    }
}
