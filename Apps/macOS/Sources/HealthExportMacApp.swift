import HealthExportCore
import SwiftUI
#if DEBUG
    import HealthExportUI
#endif

@main
struct HealthExportMacApp: App {
    #if DEBUG
        private let launchOptions = PrototypeLaunchOptions(arguments: ProcessInfo.processInfo.arguments)
        /// 主窗口与菜单栏共用同一个 store，两边状态一致。
        @State private var store = PrototypeStore(options: PrototypeLaunchOptions(arguments: ProcessInfo.processInfo.arguments))
    #endif

    var body: some Scene {
        WindowGroup {
            #if DEBUG
                PrototypeRootView(store: store, options: launchOptions)
                    .frame(minWidth: 900, minHeight: 560)
                    .task { WindowSnapshot.scheduleIfRequested(arguments: ProcessInfo.processInfo.arguments) }
            #else
                ContentUnavailableView(
                    "Health Export",
                    systemImage: "heart.text.square",
                    description: Text("macOS 配置中心与同步伴侣")
                )
                .frame(minWidth: 480, minHeight: 320)
            #endif
        }
        #if DEBUG
            MenuBarExtra("Health Export", systemImage: "heart.text.square") {
                MenuBarStatusView(store: store)
            }
            .menuBarExtraStyle(.window)
        #endif
    }
}
