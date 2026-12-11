import HealthExportCore
import HealthExportUI
import SwiftUI

@main
struct HealthExportIOSApp: App {
    private let launchArguments = ProcessInfo.processInfo.arguments

    var body: some Scene {
        WindowGroup {
            if PrototypeLaunchOptions.requested(in: launchArguments) {
                let options = PrototypeLaunchOptions(arguments: launchArguments)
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
}

/// M1 之前的占位首页；「UI 原型」入口使用内存假数据，不读取 HealthKit。
private struct PlaceholderHome: View {
    @State private var showPrototype = false

    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label("Health Export", systemImage: "heart.text.square")
            } description: {
                Text("iOS & iPadOS HealthKit 采集与自动导出入口")
            } actions: {
                Button("打开 UI 原型") { showPrototype = true }
                    .buttonStyle(.borderedProminent)
            }
        }
        .fullScreenCover(isPresented: $showPrototype) {
            PrototypeRootView()
                .overlay(alignment: .topTrailing) {
                    Button("关闭原型", systemImage: "xmark.circle.fill") { showPrototype = false }
                        .labelStyle(.iconOnly).font(.title2).padding()
                }
        }
    }
}
