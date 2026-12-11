import HealthExportCore
import SwiftUI
#if DEBUG
    import HealthExportUI
#endif

@main
struct HealthExportIOSApp: App {
    var body: some Scene {
        WindowGroup {
            #if DEBUG
                DebugPrototypeEntry(arguments: ProcessInfo.processInfo.arguments)
            #else
                PlaceholderHome()
            #endif
        }
    }
}

/// M1 之前的占位首页。
private struct PlaceholderHome: View {
    #if DEBUG
        @State private var showPrototype = false
    #endif

    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label("Health Export", systemImage: "heart.text.square")
            } description: {
                Text("iOS & iPadOS HealthKit 采集与自动导出入口")
            } actions: {
                #if DEBUG
                    Button("打开 UI 原型") { showPrototype = true }
                        .buttonStyle(.borderedProminent)
                #endif
            }
        }
        #if DEBUG
        .fullScreenCover(isPresented: $showPrototype) {
            PrototypeRootView()
                .overlay(alignment: .topTrailing) {
                    Button("关闭原型", systemImage: "xmark.circle.fill") { showPrototype = false }
                        .labelStyle(.iconOnly).font(.title2).padding()
                }
        }
        #endif
    }
}

#if DEBUG
    /// 仅 Debug：`-HEPrototype*` 启动参数直达原型页面（截图、UI 测试用）；Release 不含原型代码路径。
    private struct DebugPrototypeEntry: View {
        let arguments: [String]

        var body: some View {
            if PrototypeLaunchOptions.requested(in: arguments) {
                let options = PrototypeLaunchOptions(arguments: arguments)
                if let fold = options.fold.flatMap(FoldPosture.init(rawValue:)) {
                    FoldSimulatorView(options: options, posture: fold, toggleAfter: options.foldToggleAfter)
                } else {
                    PrototypeRootView(options: options)
                }
            } else {
                PlaceholderHome()
            }
        }
    }
#endif
