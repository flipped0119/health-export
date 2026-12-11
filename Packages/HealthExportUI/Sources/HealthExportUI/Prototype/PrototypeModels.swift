import Foundation
import HealthExportCore

// 原型层展示模型。真实实现由 Core 的 `SyncHealth` / `ExportRunLog` 提供，这里只承载 UI 需要的字段。

public enum TriggerSourceDisplay: String, Sendable, CaseIterable {
    case backgroundDelivery, bgTask, manual, shortcut, watchWorkoutEnded, backfill

    public var label: String {
        switch self {
        case .backgroundDelivery: "后台投递"
        case .bgTask: "后台刷新"
        case .manual: "手动"
        case .shortcut: "快捷指令"
        case .watchWorkoutEnded: "手表训练结束"
        case .backfill: "历史回填"
        }
    }

    public var symbol: String {
        switch self {
        case .backgroundDelivery: "waveform.path.ecg"
        case .bgTask: "clock.arrow.circlepath"
        case .manual: "hand.tap"
        case .shortcut: "square.stack.3d.up"
        case .watchWorkoutEnded: "applewatch"
        case .backfill: "calendar.badge.clock"
        }
    }
}

/// 诚实状态的五种取值：只有最近一次**实际**送达在阈值内才是 `.ok`。
public enum SyncStatus: String, Sendable, CaseIterable {
    case ok, stale, failing, actionRequired, paused, neverRun

    public var label: String {
        switch self {
        case .ok: "正常"
        case .stale: "落后"
        case .failing: "重试中"
        case .actionRequired: "需要处理"
        case .paused: "已暂停"
        case .neverRun: "尚未运行"
        }
    }

    public var symbol: String {
        switch self {
        case .ok: "checkmark.circle.fill"
        case .stale: "clock.badge.exclamationmark.fill"
        case .failing: "arrow.triangle.2.circlepath.circle.fill"
        case .actionRequired: "exclamationmark.octagon.fill"
        case .paused: "pause.circle.fill"
        case .neverRun: "circle.dashed"
        }
    }

    /// 根据事实推导状态，规则见 docs/design/ui-ux-spec.md §5.1。
    public static func derive(
        isEnabled: Bool,
        lastSuccess: Date?,
        consecutiveFailures: Int,
        lastError: ExportErrorCodeDisplay?,
        now: Date,
        staleAfter: TimeInterval = 6 * 3600
    ) -> SyncStatus {
        guard isEnabled else { return .paused }
        if let lastError, !lastError.isRetryable { return .actionRequired }
        if consecutiveFailures > 0 { return .failing }
        guard let lastSuccess else { return .neverRun }
        return now.timeIntervalSince(lastSuccess) > staleAfter ? .stale : .ok
    }
}

public struct DestinationDisplay: Identifiable, Sendable, Hashable {
    public var id: UUID
    public var name: String
    public var kind: ExportDestinationKind
    public var endpoint: String
    public var lastCheck: Date?
    public var reachable: Bool?

    public init(
        id: UUID = UUID(),
        name: String,
        kind: ExportDestinationKind,
        endpoint: String,
        lastCheck: Date? = nil,
        reachable: Bool? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.endpoint = endpoint
        self.lastCheck = lastCheck
        self.reachable = reachable
    }
}

public extension ExportDestinationKind {
    var displayName: String {
        switch self {
        case .restAPI: "REST Webhook"
        case .homeAssistant: "Home Assistant"
        case .mqtt: "MQTT"
        case .localFile: "本地文件"
        case .iCloudDrive: "iCloud 云盘"
        }
    }

    var symbol: String {
        switch self {
        case .restAPI: "network"
        case .homeAssistant: "house"
        case .mqtt: "antenna.radiowaves.left.and.right"
        case .localFile: "doc"
        case .iCloudDrive: "icloud"
        }
    }
}

public struct AutomationDisplay: Identifiable, Sendable, Hashable {
    public var id: UUID
    public var name: String
    public var destinationID: UUID
    public var metrics: [String]
    public var format: ExportFormat
    public var aggregation: AggregationInterval
    public var isEnabled: Bool
    public var lastSuccess: Date?
    public var lastTrigger: TriggerSourceDisplay?
    public var backlogCount: Int
    public var consecutiveFailures: Int
    public var lastError: ExportErrorCodeDisplay?

    public init(
        id: UUID = UUID(), name: String, destinationID: UUID, metrics: [String],
        format: ExportFormat = .jsonV2, aggregation: AggregationInterval = .hour,
        isEnabled: Bool = true, lastSuccess: Date? = nil, lastTrigger: TriggerSourceDisplay? = nil,
        backlogCount: Int = 0, consecutiveFailures: Int = 0, lastError: ExportErrorCodeDisplay? = nil
    ) {
        self.id = id
        self.name = name
        self.destinationID = destinationID
        self.metrics = metrics
        self.format = format
        self.aggregation = aggregation
        self.isEnabled = isEnabled
        self.lastSuccess = lastSuccess
        self.lastTrigger = lastTrigger
        self.backlogCount = backlogCount
        self.consecutiveFailures = consecutiveFailures
        self.lastError = lastError
    }

    public func status(now: Date) -> SyncStatus {
        SyncStatus.derive(
            isEnabled: isEnabled, lastSuccess: lastSuccess,
            consecutiveFailures: consecutiveFailures, lastError: lastError, now: now
        )
    }
}

public struct RunRecordDisplay: Identifiable, Sendable, Hashable {
    public enum Outcome: String, Sendable { case succeeded, skippedEmpty, failed }

    public var id: UUID
    public var automationID: UUID
    public var startedAt: Date
    public var duration: TimeInterval
    public var trigger: TriggerSourceDisplay
    public var outcome: Outcome
    public var recordCount: Int
    public var bytes: Int
    public var revisedBuckets: Int
    public var error: ExportErrorCodeDisplay?
    public var httpStatus: Int?

    public init(
        id: UUID = UUID(), automationID: UUID, startedAt: Date, duration: TimeInterval,
        trigger: TriggerSourceDisplay, outcome: Outcome, recordCount: Int = 0, bytes: Int = 0,
        revisedBuckets: Int = 0, error: ExportErrorCodeDisplay? = nil, httpStatus: Int? = nil
    ) {
        self.id = id
        self.automationID = automationID
        self.startedAt = startedAt
        self.duration = duration
        self.trigger = trigger
        self.outcome = outcome
        self.recordCount = recordCount
        self.bytes = bytes
        self.revisedBuckets = revisedBuckets
        self.error = error
        self.httpStatus = httpStatus
    }
}
