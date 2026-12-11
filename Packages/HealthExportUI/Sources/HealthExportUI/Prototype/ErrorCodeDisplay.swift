import Foundation

/// 错误码 → 用户文案 → 修复建议 → 一键操作。规范见 docs/design/ui-ux-spec.md §5.3。
/// 文案规则：标题说「发生了什么」，建议说「你可以做什么」，不出现「未知错误」「请稍后再试」这类空话。
public enum ExportErrorCodeDisplay: String, Sendable, CaseIterable, Hashable {
    case authFailed = "E_AUTH"
    case endpointNotFound = "E_NOT_FOUND"
    case payloadRejected = "E_PAYLOAD"
    case rateLimited = "E_RATE_LIMIT"
    case serverUnavailable = "E_SERVER"
    case networkOffline = "E_OFFLINE"
    case timeout = "E_TIMEOUT"
    case tlsFailed = "E_TLS"
    case credentialMissing = "E_CREDENTIAL"
    case healthPermissionDenied = "E_HEALTH_PERMISSION"
    case deviceLocked = "E_DEVICE_LOCKED"
    case backgroundRefreshOff = "E_BG_REFRESH_OFF"
    case lowPowerMode = "E_LOW_POWER"
    /// 1xx、3xx 或不在 100...599 的状态码：多半是 URL 写错（被重定向到登录页等），重试无用。
    case unexpectedResponse = "E_UNEXPECTED_STATUS"

    public enum FixAction: String, Sendable {
        case editDestination, openSettings, retryNow, testSend, none

        public var label: String {
            switch self {
            case .editDestination: "编辑目标"
            case .openSettings: "打开系统设置"
            case .retryNow: "立即重试"
            case .testSend: "测试发送"
            case .none: ""
            }
        }
    }

    /// 由 HTTP 状态码映射，nil 表示成功区间。只有 5xx（及 408/429）可重试；
    /// 1xx、3xx 与越界值不当作服务端故障，避免对错误 URL 无限重试。
    public static func from(httpStatus: Int) -> ExportErrorCodeDisplay? {
        switch httpStatus {
        case 200 ..< 300: nil
        case 401, 403: .authFailed
        case 404, 410: .endpointNotFound
        case 408: .timeout
        case 429: .rateLimited
        case 400 ..< 500: .payloadRejected
        case 500 ..< 600: .serverUnavailable
        default: .unexpectedResponse
        }
    }

    /// 可重试错误不打断用户（指数退避）；不可重试错误暂停该自动化并进入「需要处理」。
    public var isRetryable: Bool {
        switch self {
        case .rateLimited, .serverUnavailable, .networkOffline, .timeout, .deviceLocked, .lowPowerMode: true
        default: false
        }
    }

    public var title: String {
        switch self {
        case .authFailed: "接收端拒绝了凭据"
        case .endpointNotFound: "接收端地址不存在"
        case .payloadRejected: "接收端不接受数据格式"
        case .rateLimited: "接收端要求放慢发送"
        case .serverUnavailable: "接收端暂时不可用"
        case .networkOffline: "设备离线"
        case .timeout: "连接超时"
        case .tlsFailed: "无法建立安全连接"
        case .credentialMissing: "找不到已保存的凭据"
        case .healthPermissionDenied: "没有读取健康数据的权限"
        case .deviceLocked: "设备锁定，无法读取健康数据"
        case .backgroundRefreshOff: "后台 App 刷新已关闭"
        case .lowPowerMode: "低电量模式推迟了同步"
        case .unexpectedResponse: "接收端返回了意外的状态码"
        }
    }

    public var suggestion: String {
        switch self {
        case .authFailed: "检查 Token 是否过期或被撤销，重新粘贴后点「测试发送」。"
        case .endpointNotFound: "确认 URL 路径与接收端一致（注意末尾斜杠与 /api 前缀）。"
        case .payloadRejected: "接收端可能只认 HAE 兼容格式，在目标里切换编码后重试。"
        case .rateLimited: "已自动退避，无需操作；频繁出现可把聚合改为「小时」。"
        case .serverUnavailable: "数据已保留，接收端恢复后自动补发。"
        case .networkOffline: "数据已保留，联网后自动补发。"
        case .timeout: "数据已保留，将自动重试；持续超时请检查接收端负载或网络。"
        case .tlsFailed: "检查证书是否过期；自签名证书需在目标里导入信任。"
        case .credentialMissing: "可能是换机或恢复备份后钥匙串未同步，重新填写凭据。"
        case .healthPermissionDenied: "到「设置 › 健康 › 数据访问与设备 › Health Export」打开所需类别。"
        case .deviceLocked: "iOS 只在解锁后开放健康数据，解锁后会自动继续。"
        case .backgroundRefreshOff: "到「设置 › 通用 › 后台 App 刷新」打开，否则只能在打开 App 时同步。"
        case .lowPowerMode: "关闭低电量模式后恢复；也可以现在手动同步一次。"
        case .unexpectedResponse: "常见于 URL 被重定向（如跳到登录页）；检查地址是否写全、是否需要 https。"
        }
    }

    public var fixAction: FixAction {
        switch self {
        case .authFailed, .endpointNotFound, .payloadRejected, .tlsFailed, .credentialMissing, .unexpectedResponse: .editDestination
        case .healthPermissionDenied, .backgroundRefreshOff: .openSettings
        case .serverUnavailable, .networkOffline, .timeout, .lowPowerMode: .retryNow
        case .rateLimited, .deviceLocked: .none
        }
    }
}
