import HealthExportCore
import HealthExportUI
import SwiftUI

@main
struct HealthExportMacApp: App {
    @State private var menuStore = PrototypeStore()
    private let launchArguments = ProcessInfo.processInfo.arguments

    var body: some Scene {
        WindowGroup {
            PrototypeRootView(options: PrototypeLaunchOptions(arguments: launchArguments))
                .frame(minWidth: 900, minHeight: 560)
            #if DEBUG
                .task { WindowSnapshot.scheduleIfRequested(arguments: launchArguments) }
            #endif
        }
        MenuBarExtra("Health Export", systemImage: "heart.text.square") {
            MenuBarStatusView(store: menuStore)
        }
        .menuBarExtraStyle(.window)
    }
}
