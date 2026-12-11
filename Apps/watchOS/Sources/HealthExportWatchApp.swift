import HealthExportCore
import SwiftUI
#if DEBUG
    import HealthExportUI
#endif

@main
struct HealthExportWatchApp: App {
    var body: some Scene {
        WindowGroup {
            #if DEBUG
                WatchPrototypeView(options: PrototypeLaunchOptions(arguments: ProcessInfo.processInfo.arguments))
            #else
                ContentUnavailableView("Health Export", systemImage: "heart.text.square", description: Text("Apple Watch 采集与上报"))
            #endif
        }
    }
}
