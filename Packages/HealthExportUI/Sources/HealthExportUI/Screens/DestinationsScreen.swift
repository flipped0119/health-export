#if !os(watchOS)
    import SwiftUI

    /// 目标端（一级概念）：先配目标，再让自动化引用它。支持粘贴配对串 / 扫码导入。
    public struct DestinationsScreen: View {
        @Bindable var store: PrototypeStore
        public init(store: PrototypeStore) { self.store = store }

        public var body: some View {
            Group {
                if store.isLoading {
                    StatePlaceholder(.loading, title: "正在读取目标…", message: "")
                } else if store.destinations.isEmpty {
                    StatePlaceholder(
                        .empty, title: "还没有目标",
                        message: "目标是数据要送达的地方：Home Assistant、REST 接收端、MQTT 或 iCloud 云盘。可以粘贴接收端给出的配对串一步填好。",
                        actionTitle: "添加目标"
                    )
                } else {
                    List {
                        Section {
                            ForEach(store.destinations) { destination in
                                DestinationRow(destination: destination, now: store.now, usedBy: usage(of: destination))
                            }
                        } footer: {
                            Text("凭据只保存在本机钥匙串，配置同步到 Mac 时不包含密钥。")
                        }
                        Section("添加") {
                            Label("粘贴配对串", systemImage: "doc.on.clipboard")
                            Label("扫描接收端二维码", systemImage: "qrcode.viewfinder")
                            Label("手动填写", systemImage: "square.and.pencil")
                        }
                    }
                }
            }
            .navigationTitle("目标")
        }

        private func usage(of destination: DestinationDisplay) -> Int {
            store.automations.filter { $0.destinationID == destination.id }.count
        }
    }

    struct DestinationRow: View {
        let destination: DestinationDisplay
        let now: Date
        let usedBy: Int

        var body: some View {
            HStack(spacing: HESpacing.m) {
                Image(systemName: destination.kind.symbol).foregroundStyle(HEColor.accent).frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: HESpacing.xxs) {
                    Text(destination.name).font(HEFont.title)
                    Text("\(destination.kind.displayName) · \(destination.endpoint)")
                        .font(HEFont.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    Text("被 \(usedBy) 个自动化使用 · 连通性检查 \(HEFormat.relative(destination.lastCheck, now: now))")
                        .font(HEFont.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: HESpacing.s)
                reachability
            }
            .accessibilityElement(children: .combine)
        }

        @ViewBuilder private var reachability: some View {
            switch destination.reachable {
            case .some(true): Image(systemName: "checkmark.circle.fill").foregroundStyle(HEColor.ok).accessibilityLabel("可连通")
            case .some(false): Image(systemName: "xmark.octagon.fill").foregroundStyle(HEColor.failure).accessibilityLabel("连接失败")
            case .none: Image(systemName: "minus.circle").foregroundStyle(.secondary).accessibilityLabel("未检查")
            }
        }
    }

    #Preview("目标") { NavigationStack { DestinationsScreen(store: PrototypeStore()) } }
    #Preview("目标 · 空") { NavigationStack { DestinationsScreen(store: PrototypeStore(scenario: .empty)) } }
#endif
