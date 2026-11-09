//
//  Log.swift
//  ZipVaneLog
//
//  便捷日志函数：直接使用 Logger.shared
//

import Foundation

/// 记录调试级别日志（走 Logger.shared）
public func LogDebug(_ message: String, file: String = #file, function: String = #function, line: Int = #line) {
    Logger.shared.log(.debug, message, file: file, function: function, line: line)
}

/// 记录信息级别日志（走 Logger.shared）
public func LogInfo(_ message: String, file: String = #file, function: String = #function, line: Int = #line) {
    Logger.shared.log(.info, message, file: file, function: function, line: line)
}

/// 记录警告级别日志（走 Logger.shared）
public func LogWarning(_ message: String, file: String = #file, function: String = #function, line: Int = #line) {
    Logger.shared.log(.warning, message, file: file, function: function, line: line)
}

/// 记录错误级别日志（走 Logger.shared）
public func LogError(_ message: String, file: String = #file, function: String = #function, line: Int = #line) {
    Logger.shared.log(.error, message, file: file, function: function, line: line)
}
