#if !os(watchOS)
    import SwiftUI

    /// 首次授权：先讲清「读什么、发到哪、不做什么」，再请求系统权限。拒绝后不反复弹窗，给出去设置的路径。
    public struct OnboardingScreen: View {
        @State private var step = 0
        var denied: Bool
        var onFinish: () -> Void

        public init(denied: Bool = false, onFinish: @escaping () -> Void = {}) {
            self.denied = denied
            self.onFinish = onFinish
        }

        @Environment(\.openURL) private var openURL

        public var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: HESpacing.xl) {
                    Image(systemName: "heart.text.square.fill")
                        .font(.system(size: 56)).foregroundStyle(HEColor.accent).accessibilityHidden(true)
                    Text("把健康数据送到你自己的服务器").font(.largeTitle.bold())
                    VStack(alignment: .leading, spacing: HESpacing.l) {
                        promise("lock.shield", "只读不写", "Health Export 只读取你勾选的类别，从不修改健康数据。")
                        promise("server.rack", "只发给你配置的目标", "没有我们的服务器，没有统计上报，没有账号。")
                        promise("clock.badge.checkmark", "诚实的状态", "后台时机由 iOS 决定；App 始终显示真实的最近送达时间。")
                    }
                    if denied {
                        ErrorFixBanner(code: .healthPermissionDenied) {
                            if let url = SystemSettingsLink.url { openURL(url) }
                        }
                    } else {
                        Text("下一步会出现系统的健康权限弹窗。你可以只打开需要的类别，之后随时在设置里修改。")
                            .font(HEFont.caption).foregroundStyle(.secondary)
                    }
                    Button(action: onFinish) {
                        Text(denied ? "暂不授权，先看看" : "继续并授权").frame(maxWidth: .infinity).padding(.vertical, HESpacing.xs)
                    }
                    .buttonStyle(.borderedProminent).tint(HEColor.accent)
                }
                .padding(HESpacing.xl)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
        }

        private func promise(_ symbol: String, _ title: String, _ text: String) -> some View {
            HStack(alignment: .top, spacing: HESpacing.m) {
                Image(systemName: symbol).font(.title2).foregroundStyle(HEColor.accent).frame(width: 32).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: HESpacing.xxs) {
                    Text(title).font(HEFont.title)
                    Text(text).font(HEFont.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    /// 回填历史：选自动化 + 时间范围，先预估再执行；按天分片、可中断续传、幂等重发。
    public struct BackfillScreen: View {
        @Bindable var store: PrototypeStore
        @State private var automationID: UUID?
        @State private var days = 90.0
        @State private var progress: Double?

        public init(store: PrototypeStore) {
            self.store = store
            _automationID = State(initialValue: store.automations.first?.id)
        }

        private var estimate: Int { Int(days) * 96 }

        @Environment(\.openURL) private var openURL

        public var body: some View {
            Form {
                Section("范围") {
                    Picker("自动化", selection: $automationID) {
                        ForEach(store.automations) { Text($0.name).tag(Optional($0.id)) }
                    }
                    VStack(alignment: .leading) {
                        Text("过去 \(Int(days)) 天")
                        Slider(value: $days, in: 1 ... 730, step: 1) { Text("天数") }
                    }
                }
                Section("预估") {
                    LabeledContent("约", value: "\(HEFormat.count(estimate)) 条 / \(HEFormat.bytes(estimate * 180))")
                    LabeledContent("分片", value: "\(Int(days)) 片（每天一片）")
                    Text("已发送过的时间桶会带相同幂等键重发，接收端去重后不会出现重复。")
                        .font(HEFont.caption).foregroundStyle(.secondary)
                }
                Section {
                    if let progress {
                        ProgressView(value: progress) { Text("已完成 \(Int(progress * days)) / \(Int(days)) 天") }
                        Text("可以离开此页面；中断后会从下一片继续。").font(HEFont.caption).foregroundStyle(.secondary)
                    } else {
                        Button("开始回填") { progress = 0.42 }.buttonStyle(.borderedProminent).tint(HEColor.accent)
                    }
                }
            }
            .navigationTitle("回填历史")
        }
    }

    #Preview("首次授权") { OnboardingScreen() }
    #Preview("首次授权 · 被拒") { OnboardingScreen(denied: true) }
    #Preview("回填") { NavigationStack { BackfillScreen(store: PrototypeStore()) } }
#endif
