import HealthExportCore
import HealthExportUI
import SwiftUI

@main
struct HealthExportWatchApp: App {
    private let launchArguments = ProcessInfo.processInfo.arguments

    var body: some Scene {
        WindowGroup {
            WatchPrototypeView(options: PrototypeLaunchOptions(arguments: launchArguments))
        }
    }
}
