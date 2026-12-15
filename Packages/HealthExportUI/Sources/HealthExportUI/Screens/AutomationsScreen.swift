#if !os(watchOS)
    import HealthExportCore
    import SwiftUI

    /// 自动化列表：每行可直接启停；点进详情/编辑。
    public struct AutomationsScreen: View {
        @Bindable var store: PrototypeStore
        var onSelect: (AutomationDisplay) -> Void
        var onNew: () -> Void

        public init(store: PrototypeStore, onSelect: @escaping (AutomationDisplay) -> Void = { _ in }, onNew: @escaping () -> Void = {}) {
            self.store = store
            self.onSelect = onSelect
            self.onNew = onNew
        }

        public var body: some View {
            Group {
                if store.isLoading {
                    StatePlaceholder(.loading, title: "正在读取自动化…", message: "")
                } else if store.automations.isEmpty {
                    StatePlaceholder(
                        .empty, title: "还没有自动化",
                        message: "自动化 = 目标 + 数据 + 格式 + 触发。推荐从模板开始。",
                        actionTitle: "新建自动化", action: onNew
                    )
                } else {
                    List {
                        ForEach(store.automations) { item in
                            Button { onSelect(item) } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: HESpacing.xs) {
                                        Text(item.name).font(HEFont.title)
                                        Text(item.metrics.joined(separator: "、")).font(HEFont.caption).foregroundStyle(.secondary)
                                            .lineLimit(1)
                                        TriggerCaption(trigger: item.lastTrigger, date: item.lastSuccess, now: store.now)
                                    }
                                    Spacer()
                                    StatusBadge(item.status(now: store.now))
                                }
                            }
                            .buttonStyle(.plain)
                            .swipeActions { Button(item.isEnabled ? "暂停" : "启用") { store.toggle(item.id) } }
                        }
                    }
                }
            }
            .navigationTitle("自动化")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button(action: onNew) { Label("新建", systemImage: "plus") }
                }
            }
        }
    }

    /// 编辑器四段：目标 → 数据 → 格式与聚合 → 触发；顶部固定「测试发送」。每段折叠时显示一行摘要。
    public struct AutomationEditorScreen: View {
        @Bindable var store: PrototypeStore
        let route: PrototypeRoute

        enum Section: String, CaseIterable { case destination, data, format, trigger }

        public init(store: PrototypeStore, automation: AutomationDisplay?) {
            self.store = store
            self.route = automation.map { .automation($0.id) } ?? .newAutomation
        }

        /// 草稿存在 store：折叠屏展开/折叠时编辑器会被重建，输入不能丢。
        private var state: Binding<EditorDraft> {
            Binding(get: { store.draft(for: route) }, set: { store.editorDrafts[route] = $0 })
        }

        private var draft: Binding<AutomationDisplay> { state.automation }
        private var expanded: Section? {
            get { state.wrappedValue.expandedStep.flatMap(Section.init(rawValue:)) }
            nonmutating set { state.wrappedValue.expandedStep = newValue?.rawValue }
        }

        private var testResult: TestSendResult? { state.wrappedValue.testResult }

        public var body: some View {
            Form {
                SwiftUI.Section {
                    HStack {
                        Button { state.wrappedValue.testResult = store.testSend(draft.wrappedValue) } label: {
                            Label("测试发送", systemImage: "paperplane")
                        }
                        .buttonStyle(.borderedProminent).tint(HEColor.accent)
                        Spacer()
                        StatusBadge(draft.wrappedValue.status(now: store.now))
                    }
                    if let testResult {
                        Label(testResult.summary, systemImage: testResult.succeeded ? "checkmark.seal.fill" : "xmark.octagon.fill")
                            .font(HEFont.code).foregroundStyle(testResult.succeeded ? HEColor.ok : HEColor.actionRequired)
                    }
                    if let code = draft.wrappedValue.lastError {
                        FixableErrorBanner(code: code, automationID: draft.wrappedValue.id, store: store).listRowInsets(EdgeInsets())
                    }
                }
                step(.destination, title: "1 目标", summary: store.destination(for: draft.wrappedValue)?.name ?? "未选择") {
                    Picker("目标", selection: draft.destinationID) {
                        ForEach(store.destinations) { Text($0.name).tag($0.id) }
                    }
                }
                step(.data, title: "2 数据", summary: draft.wrappedValue.metrics.joined(separator: "、")) {
                    ForEach(PrototypeMetricCatalog.all, id: \.self) { metric in
                        Toggle(metric, isOn: binding(for: metric))
                    }
                }
                step(
                    .format,
                    title: "3 格式与聚合",
                    summary: "\(draft.wrappedValue.format.rawValue) · \(draft.wrappedValue.aggregation.rawValue)"
                ) {
                    Picker("格式", selection: draft.format) {
                        ForEach(ExportFormat.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    Picker("聚合", selection: draft.aggregation) {
                        ForEach(AggregationInterval.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    Text("回填的历史数据会让已发送的时间桶重新计算并带 revision 重发。").font(HEFont.caption).foregroundStyle(.secondary)
                }
                step(.trigger, title: "4 触发", summary: "新数据到达时 · 仅 Wi-Fi 关") {
                    Label("新数据到达时（后台投递）", systemImage: "waveform.path.ecg")
                    Label("训练结束时（Apple Watch）", systemImage: "applewatch")
                    Text("iOS 决定后台运行时机，可能延迟数小时；超过 6 小时未送达会提醒你。").font(HEFont.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle(draft.wrappedValue.name)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("放弃", role: .destructive) { store.discardDraft(route) }
                        .disabled(!store.hasUnsavedChanges(route))
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { store.saveDraft(route) }
                        .disabled(!store.hasUnsavedChanges(route) || draft.wrappedValue.metrics.isEmpty)
                }
            }
        }

        private func binding(for metric: String) -> Binding<Bool> {
            Binding(
                get: { draft.wrappedValue.metrics.contains(metric) },
                set: { draft.wrappedValue = draft.wrappedValue.settingMetric(metric, enabled: $0) }
            )
        }

        @ViewBuilder
        private func step(_ section: Section, title: String, summary: String, @ViewBuilder body: () -> some View) -> some View {
            let content = body()
            SwiftUI.Section {
                DisclosureGroup(isExpanded: Binding(get: { expanded == section }, set: { expanded = $0 ? section : nil })) {
                    content
                } label: {
                    VStack(alignment: .leading, spacing: HESpacing.xxs) {
                        Text(title).font(HEFont.title)
                        Text(summary).font(HEFont.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    #Preview("自动化") { NavigationStack { AutomationsScreen(store: PrototypeStore()) } }
    #Preview("编辑器 · 失败") {
        let store = PrototypeStore(scenario: .failing)
        return NavigationStack { AutomationEditorScreen(store: store, automation: store.automations.last) }
    }
#endif
