import Foundation

/// 文案格式化：纯函数，便于单测。时间一律说「多久前」并附绝对时间，不说「已同步」。
public enum HEFormat {
    public static func relative(_ date: Date?, now: Date) -> String {
        guard let date else { return "从未" }
        let seconds = max(0, now.timeIntervalSince(date))
        switch seconds {
        case ..<60: return "刚刚"
        case ..<3600: return "\(Int(seconds / 60)) 分钟前"
        case ..<86400: return "\(Int(seconds / 3600)) 小时前"
        default: return "\(Int(seconds / 86400)) 天前"
        }
    }

    public static func bytes(_ value: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(value), countStyle: .file)
    }

    public static func count(_ value: Int) -> String {
        value.formatted(.number)
    }

    public static func duration(_ seconds: TimeInterval) -> String {
        seconds < 10 ? String(format: "%.1f 秒", seconds) : "\(Int(seconds.rounded())) 秒"
    }

    /// 概览页一句话结论，诚实描述而不是笼统「已同步」。
    public static func headline(status: SyncStatus, lastSuccess: Date?, backlog: Int, now: Date) -> String {
        let last = relative(lastSuccess, now: now)
        switch status {
        case .ok: return "最近一次送达 \(last)"
        case .stale: return "已 \(last.replacingOccurrences(of: "前", with: "")) 未送达，\(count(backlog)) 条待发"
        case .failing: return "正在重试，\(count(backlog)) 条数据已保留"
        case .actionRequired: return "有自动化需要你处理，\(count(backlog)) 条数据已保留"
        case .paused: return "所有自动化已暂停"
        case .neverRun: return "还没有任何送达记录"
        }
    }
}
