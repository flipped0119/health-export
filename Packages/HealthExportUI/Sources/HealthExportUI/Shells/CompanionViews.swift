import SwiftUI

#if os(macOS)
    /// Mac 菜单栏：总状态、每个自动化一行、打开控制台。
    public struct MenuBarStatusView: View {
        @Bindable var store: PrototypeStore
        public init(store: PrototypeStore) { self.store = store }

        public var body: some View {
            VStack(alignment: .leading, spacing: HESpacing.m) {
                HStack { StatusBadge(store.overallStatus); Spacer() }
                Text(HEFormat.headline(
                    status: store.overallStatus,
                    lastSuccess: store.lastSuccess,
                    backlog: store.totalBacklog,
                    now: store.now
                ))
                .font(HEFont.title)
                Divider()
                ForEach(store.automations) { item in
                    HStack {
                        Image(systemName: item.status(now: store.now).symbol).foregroundStyle(item.status(now: store.now).color)
                        Text(item.name).lineLimit(1)
                        Spacer()
                        Text(HEFormat.relative(item.lastSuccess, now: store.now)).foregroundStyle(.secondary)
                    }
                    .font(HEFont.caption)
                    .accessibilityElement(children: .combine)
                }
                Divider()
                Text("Mac 不能读取健康数据：这里显示的是 iPhone 经 iCloud 同步来的状态。")
                    .font(HEFont.caption).foregroundStyle(.secondary)
            }
            .padding(HESpacing.l)
            .frame(width: 320)
        }
    }

    #Preview("菜单栏") { MenuBarStatusView(store: PrototypeStore(scenario: .failing)) }
#endif

/// watchOS：自动化状态列表 + 「立即同步」+ 离线队列条数；第二页是复杂功能画廊。
public struct WatchPrototypeView: View {
    @State private var store: PrototypeStore
    @State private var page: Int
    public init(options: PrototypeLaunchOptions = PrototypeLaunchOptions()) {
        _store = State(initialValue: PrototypeStore(scenario: options.scenario))
        _page = State(initialValue: options.screen == .complications ? 1 : 0)
    }

    public var body: some View {
        TabView(selection: $page) {
            WatchStatusList(store: store).tag(0)
            ComplicationGallery(store: store).tag(1)
        }
        #if os(watchOS)
        .tabViewStyle(.verticalPage)
        #endif
    }
}

struct WatchStatusList: View {
    @Bindable var store: PrototypeStore

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: HESpacing.xs) {
                        StatusBadge(store.overallStatus)
                        Text(HEFormat.relative(store.lastSuccess, now: store.now)).font(HEFont.metric)
                        Text("最近实际送达").font(HEFont.caption).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                if store.automations.isEmpty {
                    Text("在 iPhone 上新建自动化后，这里显示状态。").font(HEFont.caption).foregroundStyle(.secondary)
                }
                ForEach(store.automations) { item in
                    VStack(alignment: .leading, spacing: HESpacing.xxs) {
                        Text(item.name).font(HEFont.caption.weight(.semibold)).lineLimit(2)
                        Label(item.status(now: store.now).label, systemImage: item.status(now: store.now).symbol)
                            .font(HEFont.caption).foregroundStyle(item.status(now: store.now).color)
                    }
                    .accessibilityElement(children: .combine)
                }
                Button {
                    for item in store.automations where item.isEnabled { store.simulateSync(item.id) }
                } label: {
                    Label("立即同步", systemImage: "arrow.triangle.2.circlepath")
                }
                .tint(HEColor.accent)
                Text("离线队列 \(store.totalBacklog) 条").font(HEFont.caption).foregroundStyle(.secondary)
            }
            .navigationTitle("Health Export")
        }
    }
}

#Preview("手表") { WatchPrototypeView() }
#Preview("手表 · 复杂功能") { WatchPrototypeView(options: PrototypeLaunchOptions(screen: .complications, scenario: .failing)) }
