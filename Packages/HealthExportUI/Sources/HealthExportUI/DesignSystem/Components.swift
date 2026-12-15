import SwiftUI

public extension SyncStatus {
    var color: Color {
        switch self {
        case .ok: HEColor.ok
        case .stale: HEColor.stale
        case .failing: HEColor.failure
        case .actionRequired: HEColor.actionRequired
        case .paused, .neverRun: HEColor.idle
        }
    }
}

/// 状态徽标：图标 + 文字双编码，色盲与 VoiceOver 都不依赖颜色。
public struct StatusBadge: View {
    let status: SyncStatus
    public init(_ status: SyncStatus) { self.status = status }

    public var body: some View {
        Label(status.label, systemImage: status.symbol)
            .font(HEFont.caption.weight(.semibold))
            .foregroundStyle(status.color)
            .padding(.horizontal, HESpacing.s)
            .padding(.vertical, HESpacing.xxs)
            .background(status.color.opacity(0.14), in: RoundedRectangle(cornerRadius: HERadius.badge))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("状态：\(status.label)")
    }
}

/// 卡片容器。
public struct HECard<Content: View>: View {
    let content: Content
    public init(@ViewBuilder content: () -> Content) { self.content = content() }

    public var body: some View {
        VStack(alignment: .leading, spacing: HESpacing.m) { content }
            .padding(HESpacing.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(HEColor.card, in: RoundedRectangle(cornerRadius: HERadius.card))
    }
}

/// 指标块：大数字 + 说明，VoiceOver 合并朗读。
public struct MetricTile: View {
    let value: String
    let caption: String
    public init(value: String, caption: String) {
        self.value = value
        self.caption = caption
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: HESpacing.xxs) {
            Text(value).font(HEFont.metric).lineLimit(1).minimumScaleFactor(0.6)
            Text(caption).font(HEFont.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// 错误横幅：错误码 + 标题 + 修复建议 + 一键操作。
public struct ErrorFixBanner: View {
    let code: ExportErrorCodeDisplay
    let onAction: () -> Void
    public init(code: ExportErrorCodeDisplay, onAction: @escaping () -> Void = {}) {
        self.code = code
        self.onAction = onAction
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: HESpacing.s) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: code.isRetryable ? "arrow.clockwise.circle.fill" : "exclamationmark.octagon.fill")
                    .foregroundStyle(code.isRetryable ? HEColor.stale : HEColor.actionRequired)
                Text(code.title).font(HEFont.title)
                Spacer(minLength: HESpacing.s)
                Text(code.rawValue).font(HEFont.code).foregroundStyle(.secondary)
            }
            Text(code.suggestion).font(HEFont.body).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if code.fixAction != .none {
                Button(code.fixAction.label, action: onAction)
                    .buttonStyle(.borderedProminent)
                    .tint(HEColor.accent)
            }
        }
        .padding(HESpacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HEColor.actionRequired.opacity(0.08), in: RoundedRectangle(cornerRadius: HERadius.card))
        .overlay(RoundedRectangle(cornerRadius: HERadius.card).strokeBorder(HEColor.actionRequired.opacity(0.25)))
    }
}

/// 空 / 加载 / 权限被拒 三种通用占位，统一语气与布局。
public struct StatePlaceholder: View {
    public enum Kind: Sendable { case empty, loading, permissionDenied }
    let kind: Kind
    let title: String
    let message: String
    let actionTitle: String?
    let action: () -> Void

    public init(_ kind: Kind, title: String, message: String, actionTitle: String? = nil, action: @escaping () -> Void = {}) {
        self.kind = kind
        self.title = title
        self.message = message
        self.actionTitle = actionTitle
        self.action = action
    }

    public var body: some View {
        switch kind {
        case .loading:
            VStack(spacing: HESpacing.m) {
                ProgressView()
                Text(title).font(HEFont.body).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .combine)
        case .empty, .permissionDenied:
            ContentUnavailableView {
                Label(title, systemImage: kind == .empty ? "tray" : "lock.shield")
            } description: {
                Text(message)
            } actions: {
                if let actionTitle {
                    Button(actionTitle, action: action).buttonStyle(.borderedProminent).tint(HEColor.accent)
                }
            }
        }
    }
}

/// 触发源 + 时间的单行说明。
public struct TriggerCaption: View {
    let trigger: TriggerSourceDisplay?
    let date: Date?
    let now: Date
    public init(trigger: TriggerSourceDisplay?, date: Date?, now: Date) {
        self.trigger = trigger
        self.date = date
        self.now = now
    }

    public var body: some View {
        HStack(spacing: HESpacing.xs) {
            if let trigger { Image(systemName: trigger.symbol) }
            Text(HEFormat.relative(date, now: now))
            if let trigger { Text("· \(trigger.label)") }
        }
        .font(HEFont.caption)
        .foregroundStyle(.secondary)
    }
}
