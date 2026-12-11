#if !os(watchOS)
    import SwiftUI

    /// 运行历史时间线：触发源、条数、字节、耗时、错误分类；失败行一键重试。
    public struct HistoryScreen: View {
        @Bindable var store: PrototypeStore
        @State private var filter: Filter = .all
        var onSelect: (RunRecordDisplay) -> Void

        enum Filter: String, CaseIterable { case all = "全部", failed = "失败", revised = "含修订" }

        public init(store: PrototypeStore, onSelect: @escaping (RunRecordDisplay) -> Void = { _ in }) {
            self.store = store
            self.onSelect = onSelect
        }

        private var runs: [RunRecordDisplay] {
            store.runs(for: nil).filter { run in
                switch filter {
                case .all: true
                case .failed: run.outcome == .failed
                case .revised: run.revisedBuckets > 0
                }
            }
        }

        public var body: some View {
            Group {
                if store.isLoading {
                    StatePlaceholder(.loading, title: "正在读取运行记录…", message: "")
                } else if store.runs.isEmpty {
                    StatePlaceholder(.empty, title: "还没有运行记录", message: "每次运行（包括失败和跳过）都会记录在这里，保留 30 天。")
                } else {
                    List {
                        Picker("筛选", selection: $filter) {
                            ForEach(Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .listRowBackground(Color.clear)
                        ForEach(runs) { run in
                            Button { onSelect(run) } label: {
                                RunRow(run: run, name: store.automationName(run.automationID), now: store.now)
                            }
                            .buttonStyle(.plain)
                            .swipeActions {
                                if run.outcome == .failed { Button("重试") { store.simulateSync(run.automationID) }.tint(HEColor.accent) }
                            }
                        }
                    }
                }
            }
            .navigationTitle("历史")
        }
    }

    struct RunRow: View {
        let run: RunRecordDisplay
        let name: String
        let now: Date

        var body: some View {
            HStack(alignment: .top, spacing: HESpacing.m) {
                Image(systemName: icon).foregroundStyle(color).font(.title3).frame(width: 24).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: HESpacing.xxs) {
                    HStack {
                        Text(name).font(HEFont.title).lineLimit(1)
                        Spacer()
                        Text(HEFormat.relative(run.startedAt, now: now)).font(HEFont.caption).foregroundStyle(.secondary)
                    }
                    Label(run.trigger.label, systemImage: run.trigger.symbol).font(HEFont.caption).foregroundStyle(.secondary)
                    Text(detail).font(HEFont.caption).foregroundStyle(run.outcome == .failed ? color : .secondary)
                }
            }
            .accessibilityElement(children: .combine)
        }

        private var icon: String {
            switch run.outcome {
            case .succeeded: "checkmark.circle.fill"
            case .skippedEmpty: "minus.circle"
            case .failed: "xmark.octagon.fill"
            }
        }

        private var color: Color {
            switch run.outcome {
            case .succeeded: HEColor.ok
            case .skippedEmpty: .secondary
            case .failed: HEColor.failure
            }
        }

        private var detail: String {
            switch run.outcome {
            case .succeeded:
                var text = "\(HEFormat.count(run.recordCount)) 条 · \(HEFormat.bytes(run.bytes)) · \(HEFormat.duration(run.duration))"
                if run.revisedBuckets > 0 { text += " · 修订 \(run.revisedBuckets) 个时间桶" }
                return text
            case .skippedEmpty: return "没有新数据，跳过"
            case .failed: return "\(run.error?.rawValue ?? "E_UNKNOWN") · \(run.error?.title ?? "")"
            }
        }
    }

    /// 单次运行详情：用于「排查失败」流程。
    public struct RunDetailScreen: View {
        let run: RunRecordDisplay
        @Bindable var store: PrototypeStore

        public init(run: RunRecordDisplay, store: PrototypeStore) {
            self.run = run
            self.store = store
        }

        public var body: some View {
            List {
                if let code = run.error {
                    Section { FixableErrorBanner(code: code, automationID: run.automationID, store: store).listRowInsets(EdgeInsets()) }
                }
                Section("运行") {
                    LabeledContent("自动化", value: store.automationName(run.automationID))
                    LabeledContent("触发源", value: run.trigger.label)
                    LabeledContent("开始", value: run.startedAt.formatted(date: .abbreviated, time: .standard))
                    LabeledContent("耗时", value: HEFormat.duration(run.duration))
                    LabeledContent("条数", value: HEFormat.count(run.recordCount))
                    LabeledContent("大小", value: HEFormat.bytes(run.bytes))
                    if run.revisedBuckets > 0 { LabeledContent("修订时间桶", value: "\(run.revisedBuckets)") }
                }
                Section("请求与响应（已脱敏）") {
                    Text("POST /v1/health\nAuthorization: Bearer ••••\nIdempotency-Key: 7f3c…e1")
                        .font(HEFont.code)
                    Text(run.httpStatus.map { "HTTP \($0)" } ?? (run.outcome == .failed ? "无响应" : "HTTP 200"))
                        .font(HEFont.code)
                }
                Section {
                    Text("游标未前进：失败的数据会保留，修复后自动补发，不会丢失。")
                        .font(HEFont.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("运行详情")
        }
    }

    #Preview("历史") { NavigationStack { HistoryScreen(store: PrototypeStore(scenario: .failing)) } }
    #Preview("运行详情") {
        let store = PrototypeStore(scenario: .failing)
        return NavigationStack {
            if let run = store.runs.first(where: { $0.outcome == .failed }) { RunDetailScreen(run: run, store: store) }
        }
    }
#endif
