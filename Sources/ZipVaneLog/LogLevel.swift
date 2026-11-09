//
//  LogLevel.swift
//  ZipVaneLog
//
//  日志级别定义
//

import Foundation

/// 日志级别枚举
public enum LogLevel: String, Comparable, CaseIterable, Sendable {
    /// 调试级别
    case debug = "DEBUG"
    /// 信息级别
    case info = "INFO"
    /// 警告级别
    case warning = "WARNING"
    /// 错误级别
    case error = "ERROR"

    /// 级别权重（用于过滤与比较）
    var severity: Int {
        switch self {
        case .debug: return 0
        case .info: return 1
        case .warning: return 2
        case .error: return 3
        }
    }

    /// 级别对应的控制台 emoji 标记
    public var emoji: String {
        switch self {
        case .debug: return "🟢"
        case .info: return "🔵"
        case .warning: return "🟡"
        case .error: return "🔴"
        }
    }

    public static func < (lhs: LogLevel, rhs: LogLevel) -> Bool {
        lhs.severity < rhs.severity
    }
}
