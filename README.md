# ZipVaneLog

[![CI](https://github.com/Fyp111/ZipVaneLog/actions/workflows/ci.yml/badge.svg)](https://github.com/Fyp111/ZipVaneLog/actions/workflows/ci.yml)

零依赖的 Swift 日志库（SPM），基于 Logger.swift 参考实现整理，支持多级别记录、控制台输出、文件落盘与自动轮转。

## 定位（先看这里）

- **一句话**：ZipVane 的**日志底座**——一个零依赖、可直接摘出来单用的 Swift 日志器。
- **它解决什么**：提供分级日志（debug/info/warning/error）、控制台彩色输出、文件落盘、超大小自动轮转，便于排障和留存现场。
- **在体系中的位置**：最底层、**零依赖**，与语言/主题/归档互不牵扯；被 `ZipVaneKit` 使用，也可独立用于任何 Swift 工程。
- **什么时候用**：需要在 App 里打日志、把日志写到文件、导出或清理历史日志时。
- **什么时候不用**：只需要一次性 `print` 调试，无需分级与持久化。
- **体系全图**：见 [ZipVaneKit 的整套体系地图](https://github.com/Fyp111/ZipVaneKit#整套体系地图)。

## 引入

```swift
dependencies: [
    .package(url: "https://github.com/Fyp111/ZipVaneLog.git", from: "0.1.0")
],
targets: [
    .target(name: "MyTarget", dependencies: ["ZipVaneLog"])
]
```

## 使用

```swift
import ZipVaneLog

// 便捷全局函数（走 Logger.shared）
LogDebug("加载配置文件")
LogInfo("登录成功", file: #file, function: #function, line: #line)
LogWarning("磁盘空间不足 10%")
LogError("数据库打开失败")

// 或显式使用单例
Logger.shared.log(.info, "hello")

// 自定义配置（文件目录、大小上限、级别过滤等）
Logger.shared.updateConfiguration(LogConfiguration(
    directory: URL(fileURLWithPath: "/tmp/logs"),
    fileName: "app.log",
    maxFileSize: 5 * 1024 * 1024,
    consoleMinimumLevel: .debug,
    fileMinimumLevel: .debug
))

// 导出 / 清理
let all = Logger.shared.getAllLogs()
Logger.shared.clearAllLogs()
```

## 行为说明

| 特性 | 说明 |
| --- | --- |
| 级别 | `debug` / `info` / `warning` / `error`，支持 `Comparable` 过滤 |
| 控制台 | emoji 标记（🟢🔵🟡🔴），Release 下最低输出 `info` |
| 落盘 | 私有串行队列 + 复用 FileHandle，并发安全 |
| 轮转 | 启动时与运行时都检查大小，超限滚动为 `.log.old` 备份（保留上一份，不直接删除） |
| 线程安全 | DateFormatter 加锁访问；`updateConfiguration` / `clearAllLogs` 均线程安全 |
| 依赖 | 零第三方依赖，iOS 15+ / macOS 12+ |

## 测试

```bash
cd ZipVaneLog && swift test
```
