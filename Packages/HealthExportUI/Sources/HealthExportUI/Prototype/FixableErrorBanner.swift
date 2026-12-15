import Foundation
import SwiftUI

/// 系统设置的跳转地址；平台差异只在这里。
public enum SystemSettingsLink {
    public static var url: URL? {
        #if os(macOS)
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy")
        #else
            // 与 UIApplication.openSettingsURLString 相同，避免为一个常量引入 UIKit。
            URL(string: "app-settings:")
        #endif
    }
}

/// 按错误码执行对应动作的错误横幅：编辑目标 / 打开系统设置 / 立即重试 / 测试发送。
struct FixableErrorBanner: View {
    let code: ExportErrorCodeDisplay
    let automationID: UUID?
    let store: PrototypeStore
    @Environment(\.openURL) private var openURL

    var body: some View {
        ErrorFixBanner(code: code) {
            if store.performFix(code, automationID: automationID) == .openSystemSettings, let url = SystemSettingsLink.url {
                openURL(url)
            }
        }
    }
}
