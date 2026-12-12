import Foundation
import os

/// 统一结构化系统日志中心（基于 os.Logger）
/// - 对外部 URL、本地文件路径、歌名、错误详情等敏感或用户相关信息统一使用 `privacy: .private` 脱敏。
nonisolated enum AppLogger {
    private static let subsystem = "com.golove.glMusic"

    static let playback = Logger(subsystem: subsystem, category: "playback")
    static let network  = Logger(subsystem: subsystem, category: "network")
    static let cache    = Logger(subsystem: subsystem, category: "cache")
    static let download = Logger(subsystem: subsystem, category: "download")
    static let updater  = Logger(subsystem: subsystem, category: "updater")
    static let storage  = Logger(subsystem: subsystem, category: "storage")
    static let audio    = Logger(subsystem: subsystem, category: "audio")
    static let ui       = Logger(subsystem: subsystem, category: "ui")
}
