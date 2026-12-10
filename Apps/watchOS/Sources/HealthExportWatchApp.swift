import SwiftUI
import HealthExportCore

@main
struct HealthExportWatchApp: App {
    var body: some Scene {
        WindowGroup {
            VStack(spacing: 8) {
                Image(systemName: "heart.text.square")
                    .font(.title2)
                Text("Health Export")
                    .font(.headline)
            }
        }
    }
}
