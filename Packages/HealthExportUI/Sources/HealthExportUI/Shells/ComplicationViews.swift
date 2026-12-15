import SwiftUI

/// 复杂功能（表盘）视图原型。正式实现放进 WidgetKit 扩展（M3），这里的视图可直接复用为 widget 内容。
/// 三种家族：圆形（状态图标 + 积压）、矩形（结论 + 最近送达）、内联（一行文字）。
public struct ComplicationCircular: View {
    let status: SyncStatus
    let backlog: Int
    public init(status: SyncStatus, backlog: Int) {
        self.status = status
        self.backlog = backlog
    }

    public var body: some View {
        ZStack {
            Circle().fill(status.color.opacity(0.22))
            VStack(spacing: 0) {
                Image(systemName: status.symbol).font(.system(size: 18, weight: .semibold)).foregroundStyle(status.color)
                Text(backlog > 999 ? "999+" : "\(backlog)").font(.system(size: 11, weight: .semibold).monospacedDigit())
            }
        }
        .frame(width: 50, height: 50)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Health Export，\(status.label)，待发送 \(backlog) 条")
    }
}

public struct ComplicationRectangular: View {
    let status: SyncStatus
    let lastSuccess: Date?
    let backlog: Int
    let now: Date
    public init(status: SyncStatus, lastSuccess: Date?, backlog: Int, now: Date) {
        self.status = status
        self.lastSuccess = lastSuccess
        self.backlog = backlog
        self.now = now
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label("Health Export", systemImage: "heart.text.square").font(.system(size: 12, weight: .semibold))
                .foregroundStyle(HEColor.accent)
            Label(status.label, systemImage: status.symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(status.color)
            Text("\(HEFormat.relative(lastSuccess, now: now)) · \(HEFormat.count(backlog)) 待发").font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .padding(HESpacing.s)
        .frame(width: 170, alignment: .leading)
        .background(Color.gray.opacity(0.18), in: RoundedRectangle(cornerRadius: HERadius.control))
        .accessibilityElement(children: .combine)
    }
}

public struct ComplicationInline: View {
    let status: SyncStatus
    let lastSuccess: Date?
    let now: Date
    public init(status: SyncStatus, lastSuccess: Date?, now: Date) {
        self.status = status
        self.lastSuccess = lastSuccess
        self.now = now
    }

    public var body: some View {
        Label("\(status.label) · \(HEFormat.relative(lastSuccess, now: now))", systemImage: status.symbol)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(status.color)
    }
}

/// 复杂功能画廊：同一份 SyncHealth 在三种家族里的呈现。
public struct ComplicationGallery: View {
    @Bindable var store: PrototypeStore
    public init(store: PrototypeStore) { self.store = store }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HESpacing.m) {
                Text("复杂功能").font(HEFont.title)
                HStack(spacing: HESpacing.m) {
                    ComplicationCircular(status: store.overallStatus, backlog: store.totalBacklog)
                    ComplicationCircular(status: .ok, backlog: 0)
                }
                ComplicationRectangular(
                    status: store.overallStatus,
                    lastSuccess: store.lastSuccess,
                    backlog: store.totalBacklog,
                    now: store.now
                )
                ComplicationInline(status: store.overallStatus, lastSuccess: store.lastSuccess, now: store.now)
            }
            .padding(HESpacing.s)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

#Preview("复杂功能") { ComplicationGallery(store: PrototypeStore(scenario: .failing)) }
