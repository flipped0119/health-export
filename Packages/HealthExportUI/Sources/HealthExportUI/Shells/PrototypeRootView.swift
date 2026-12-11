#if !os(watchOS)
    import SwiftUI

    /// 原型入口：按水平 size class 选外壳，不判断设备型号。紧凑宽度（iPhone、折叠屏折叠态）用 TabView，
    /// 常规宽度（iPad、折叠屏展开态、Mac）用 NavigationSplitView；两者共用 store.navigation，切换不丢页面。
    public struct PrototypeRootView: View {
        @State private var store: PrototypeStore
        let options: PrototypeLaunchOptions
        public init(options: PrototypeLaunchOptions = PrototypeLaunchOptions()) {
            self.init(store: PrototypeStore(options: options), options: options)
        }

        /// 由调用方持有 store（Mac 主窗口与菜单栏共用同一份状态）。
        public init(store: PrototypeStore, options: PrototypeLaunchOptions = PrototypeLaunchOptions()) {
            self.options = options
            _store = State(initialValue: store)
        }

        public var body: some View {
            if options.screen == .onboarding {
                OnboardingScreen(denied: options.scenario == .permissionDenied)
            } else if options.screen == .complications {
                ComplicationGallery(store: store)
            } else if options.screen == .menubar {
                #if os(macOS)
                    MenuBarStatusView(store: store).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                #else
                    ComplicationGallery(store: store)
                #endif
            } else {
                PrototypeShell(store: store)
            }
        }
    }

    /// 按水平 size class 选外壳；导航与草稿都在 store 里，外壳替换不丢状态。
    struct PrototypeShell: View {
        let store: PrototypeStore
        #if os(iOS)
            @Environment(\.horizontalSizeClass) private var sizeClass
        #endif

        var body: some View {
            #if os(iOS)
                if sizeClass == .compact { PhoneShell(store: store) } else { SplitShell(store: store) }
            #else
                SplitShell(store: store)
            #endif
        }
    }

    extension PrototypeScreen {
        var tab: PrototypeTab {
            switch self {
            case .overview, .backfill, .onboarding, .menubar, .complications: .overview
            case .destinations: .destinations
            case .automations, .editor: .automations
            case .history, .runDetail: .history
            }
        }

        @MainActor
        func initialRoute(store: PrototypeStore) -> PrototypeRoute? {
            switch self {
            case .editor: store.editorFocus.map { .automation($0.id) } ?? .newAutomation
            case .runDetail: (store.runs.first { $0.outcome == .failed } ?? store.runs.first).map { .run($0.id) }
            case .backfill: .backfill
            default: nil
            }
        }

        @MainActor
        func initialNavigation(store: PrototypeStore) -> AdaptiveNavigation {
            var nav = AdaptiveNavigation(tab: tab)
            if let route = initialRoute(store: store) { nav.setPath([route], for: tab) }
            return nav
        }
    }

    /// 路由 → 页面，两种外壳共用。
    struct RouteDestination: View {
        let route: PrototypeRoute
        let store: PrototypeStore

        var body: some View {
            switch route {
            case let .automation(id):
                AutomationEditorScreen(store: store, automation: store.automations.first { $0.id == id })
            case .newAutomation:
                AutomationEditorScreen(store: store, automation: nil)
            case let .run(id):
                if let run = store.runs.first(where: { $0.id == id }) {
                    RunDetailScreen(run: run, store: store)
                } else {
                    StatePlaceholder(.empty, title: "运行记录已过期", message: "运行记录保留 30 天。")
                }
            case .backfill:
                BackfillScreen(store: store)
            }
        }
    }

    struct PhoneShell: View {
        @Bindable var store: PrototypeStore

        private func path(_ tab: PrototypeTab) -> Binding<[PrototypeRoute]> {
            Binding(get: { store.navigation.path(for: tab) }, set: { store.navigation.setPath($0, for: tab) })
        }

        var body: some View {
            TabView(selection: $store.navigation.tab) {
                Tab("概览", systemImage: "heart.text.square", value: PrototypeTab.overview) {
                    NavigationStack(path: path(.overview)) {
                        OverviewScreen(
                            store: store,
                            onOpenAutomation: { store.navigation.paths[.overview, default: []].append(.automation($0.id)) },
                            onNewAutomation: { store.navigation.paths[.overview, default: []].append(.newAutomation) },
                            onBackfill: { store.navigation.paths[.overview, default: []].append(.backfill) }
                        )
                        .navigationDestination(for: PrototypeRoute.self) { RouteDestination(route: $0, store: store) }
                    }
                }
                .badge(store.overallStatus == .actionRequired ? 1 : 0)
                Tab("目标", systemImage: "point.3.connected.trianglepath.dotted", value: PrototypeTab.destinations) {
                    NavigationStack { DestinationsScreen(store: store) }
                }
                Tab("自动化", systemImage: "bolt.horizontal", value: PrototypeTab.automations) {
                    NavigationStack(path: path(.automations)) {
                        AutomationsScreen(
                            store: store,
                            onSelect: { store.navigation.paths[.automations, default: []].append(.automation($0.id)) },
                            onNew: { store.navigation.paths[.automations, default: []].append(.newAutomation) }
                        )
                        .navigationDestination(for: PrototypeRoute.self) { RouteDestination(route: $0, store: store) }
                    }
                }
                Tab("历史", systemImage: "list.bullet.rectangle", value: PrototypeTab.history) {
                    NavigationStack(path: path(.history)) {
                        HistoryScreen(store: store, onSelect: { store.navigation.paths[.history, default: []].append(.run($0.id)) })
                            .navigationDestination(for: PrototypeRoute.self) { RouteDestination(route: $0, store: store) }
                    }
                }
            }
            .tint(HEColor.accent)
        }
    }

    /// iPad / Mac：侧栏 → 内容 → 详情；自动化详情带检查器（最近运行）。
    struct SplitShell: View {
        @Bindable var store: PrototypeStore

        private var selection: Binding<SidebarItem?> {
            Binding(get: { store.navigation.sidebarSelection }, set: { store.navigation.select($0 ?? .overview) })
        }

        private var path: Binding<[PrototypeRoute]> {
            Binding(get: { store.navigation.detailPath }, set: { store.navigation.setDetailPath($0) })
        }

        var body: some View {
            NavigationSplitView {
                List(selection: selection) {
                    Label("概览", systemImage: "heart.text.square").tag(SidebarItem.overview)
                    Label("目标", systemImage: "point.3.connected.trianglepath.dotted").tag(SidebarItem.destinations)
                    Label("历史", systemImage: "list.bullet.rectangle").tag(SidebarItem.history)
                    Section("自动化") {
                        ForEach(store.automations) { item in
                            HStack {
                                Text(item.name).lineLimit(1)
                                Spacer()
                                Image(systemName: item.status(now: store.now).symbol)
                                    .foregroundStyle(item.status(now: store.now).color)
                                    .accessibilityLabel(item.status(now: store.now).label)
                            }
                            .tag(SidebarItem.automation(item.id))
                        }
                    }
                }
                .navigationTitle("Health Export")
                .navigationSplitViewColumnWidth(min: 220, ideal: 260)
            } detail: {
                NavigationStack(path: path) {
                    detail
                        .navigationDestination(for: PrototypeRoute.self) { RouteDestination(route: $0, store: store) }
                }
            }
            .tint(HEColor.accent)
        }

        @ViewBuilder private var detail: some View {
            switch store.navigation.sidebarSelection {
            case .destinations: DestinationsScreen(store: store)
            case .history: HistoryScreen(
                    store: store,
                    onSelect: { store.navigation.setDetailPath(store.navigation.detailPath + [.run($0.id)]) }
                )
            case let .automation(id):
                AutomationEditorScreen(store: store, automation: store.automations.first { $0.id == id })
                    .id(id)
                    .inspector(isPresented: .constant(true)) {
                        List(store.runs(for: id).prefix(8)) { run in
                            RunRow(run: run, name: run.trigger.label, now: store.now)
                        }
                        .navigationTitle("最近运行")
                        .inspectorColumnWidth(min: 240, ideal: 300)
                    }
            case .overview:
                OverviewScreen(
                    store: store,
                    onOpenAutomation: { store.navigation.select(.automation($0.id)) },
                    onNewAutomation: { store.navigation.setDetailPath(store.navigation.detailPath + [.newAutomation]) },
                    onBackfill: { store.navigation.setDetailPath(store.navigation.detailPath + [.backfill]) }
                )
            }
        }
    }

    #Preview("iPhone 原型") { PrototypeRootView() }
    #Preview("失败场景") { PrototypeRootView(options: PrototypeLaunchOptions(scenario: .failing)) }
#endif
