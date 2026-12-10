import SwiftUI
import HealthExportCore

@main
struct HealthExportIOSApp: App {
    var body: some Scene {
        WindowGroup {
            NavigationStack {
                ContentUnavailableView(
                    "Health Export",
                    systemImage: "heart.text.square",
                    description: Text("iOS & iPadOS HealthKit 采集与自动导出入口")
                )
            }
        }
    }
}
