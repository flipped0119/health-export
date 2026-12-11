#if !os(watchOS)
    import SwiftUI

    /// 概览：一句话诚实结论 + 关键数字 + 需要处理的问题 + 各自动化状态 + 快捷操作。
    public struct OverviewScreen: View {
        @Bindable var store: PrototypeStore
        var onOpenAutomation: (AutomationDisplay) -> Void
        var onNewAutomation: () -> Void
        var onBackfill: () -> Void

        public init(
            store: PrototypeStore,
            onOpenAutomation: @escaping (AutomationDisplay) -> Void = { _ in },
            onNewAutomation: @escaping () -> Void = {},
            onBackfill: @escaping () -> Void = {}
        ) {
            self.store = store
            self.onOpenAutomation = onOpenAutomation
            self.onNewAutomation = onNewAutomation
            self.onBackfill = onBackfill
        }

        public var body: some View {
            Group {
                if store.isLoading {
                    StatePlaceholder(.loading, title: "正在读取同步状态…", message: "")
                } else if store.healthPermissionDenied {
                    StatePlaceholder(
                        .permissionDenied, title: "未获得健康数据权限",
                        message: ExportErrorCodeDisplay.healthPermissionDenied.suggestion,
                        actionTitle: "打开系统设置"
                    )
                } else if store.automations.isEmpty {
                    StatePlaceholder(
                        .empty, title: "还没有自动化",
                        message: "先添加一个接收端，再选择要发送的数据。第一次送达后这里会显示真实状态。",
                        actionTitle: "新建第一个自动化", action: onNewAutomation
                    )
                } else {
                    content
                }
            }
            .background(HEColor.background)
            .navigationTitle("概览")
        }

        private var content: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: HESpacing.l) {
                    summaryCard
                    ForEach(store.automations.filter { $0.status(now: store.now) == .actionRequired }) { item in
                        if let code = item.lastError {
                            VStack(alignment: .leading, spacing: HESpacing.xs) {
                                Text(item.name).font(HEFont.caption).foregroundStyle(.secondary)
                                FixableErrorBanner(code: code, automationID: item.id, store: store)
                            }
                        }
                    }
                    Text("自动化").font(HEFont.title).accessibilityAddTraits(.isHeader)
                    ForEach(store.automations) { item in
                        Button { onOpenAutomation(item) } label: { AutomationRow(item: item, store: store) }
                            .buttonStyle(.plain)
                    }
                    quickActions
                    Text("后台运行时机由系统决定，可能晚于设定频率；这里显示的始终是实际送达时间。")
                        .font(HEFont.caption).foregroundStyle(.secondary)
                }
                .padding(HESpacing.l)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
        }

        private var summaryCard: some View {
            HECard {
                HStack {
                    StatusBadge(store.overallStatus)
                    Spacer()
                    if store.isSyncing { ProgressView().controlSize(.small) }
                }
                Text(HEFormat.headline(
                    status: store.overallStatus, lastSuccess: store.lastSuccess,
                    backlog: store.totalBacklog, now: store.now
                ))
                .font(.title3.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: HESpacing.m) {
                    MetricTile(value: HEFormat.relative(store.lastSuccess, now: store.now), caption: "最近实际送达")
                    MetricTile(value: HEFormat.count(store.totalBacklog), caption: "待发送条数")
                    MetricTile(value: "\(store.automations.filter(\.isEnabled).count)", caption: "启用中")
                }
            }
        }

        private var quickActions: some View {
            HECard {
                Text("快捷操作").font(HEFont.title).accessibilityAddTraits(.isHeader)
                Button {
                    for item in store.automations where item.isEnabled { store.simulateSync(item.id) }
                } label: {
                    Label("立即同步全部", systemImage: "arrow.triangle.2.circlepath").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(HEColor.accent)
                HStack {
                    Button(action: onBackfill) {
                        Label("回填历史", systemImage: "calendar.badge.clock").frame(maxWidth: .infinity)
                    }
                    Button(action: {}) {
                        Label("导出文件", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.bordered)
            }
        }
    }

    /// 自动化行：名称、目标、状态、上次实际送达与触发源、积压。
    struct AutomationRow: View {
        let item: AutomationDisplay
        let store: PrototypeStore

        var body: some View {
            let status = item.status(now: store.now)
            HStack(alignment: .top, spacing: HESpacing.m) {
                Image(systemName: store.destination(for: item)?.kind.symbol ?? "questionmark")
                    .font(.title3).foregroundStyle(HEColor.accent).frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: HESpacing.xs) {
                    HStack {
                        Text(item.name).font(HEFont.title)
                        Spacer(minLength: HESpacing.s)
                        StatusBadge(status)
                    }
                    TriggerCaption(trigger: item.lastTrigger, date: item.lastSuccess, now: store.now)
                    if item.backlogCount > 0 {
                        Text("\(HEFormat.count(item.backlogCount)) 条待发送").font(HEFont.caption).foregroundStyle(status.color)
                    }
                }
            }
            .padding(HESpacing.m)
            .background(HEColor.card, in: RoundedRectangle(cornerRadius: HERadius.card))
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
            .accessibilityHint("打开自动化详情")
        }
    }

    #Preview("概览 · 正常") { NavigationStack { OverviewScreen(store: PrototypeStore(scenario: .normal)) } }
    #Preview("概览 · 失败") { NavigationStack { OverviewScreen(store: PrototypeStore(scenario: .failing)) } }
    #Preview("概览 · 空") { NavigationStack { OverviewScreen(store: PrototypeStore(scenario: .empty)) } }
    #Preview("概览 · 权限被拒") { NavigationStack { OverviewScreen(store: PrototypeStore(scenario: .permissionDenied)) } }
#endif
