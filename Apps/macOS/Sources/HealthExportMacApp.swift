import HealthExportCore
import SwiftUI

@main
struct HealthExportMacApp: App {
    var body: some Scene {
        WindowGroup {
            NavigationStack {
                ContentUnavailableView(
                    "Health Export",
                    systemImage: "heart.text.square",
                    description: Text("macOS 同步控制台与本地导出伴侣")
                )
            }
            .frame(minWidth: 720, minHeight: 480)
        }
    }
}
