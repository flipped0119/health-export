import SwiftUI

/// 设计 Token：颜色、间距、圆角、字体。各平台只做布局差异，视觉取值集中在这里。
/// 颜色优先使用系统语义色，自动适配浅色/深色与「增强对比度」。
public enum HEColor {
    /// 品牌主色（心率红偏粉），用于主要操作与选中态。
    public static let accent = Color(red: 0.94, green: 0.27, blue: 0.40)
    /// 状态色：成功 / 落后 / 失败 / 需用户处理 / 未运行。
    public static let ok = Color.green
    public static let stale = Color.orange
    public static let failure = Color.red
    public static let actionRequired = Color.purple
    public static let idle = Color.secondary

    public static let background = platformGroupedBackground
    public static let card = platformCardBackground
    public static let separator = Color.secondary.opacity(0.2)

    #if os(iOS)
        static let platformGroupedBackground = Color(uiColor: .systemGroupedBackground)
        static let platformCardBackground = Color(uiColor: .secondarySystemGroupedBackground)
    #elseif os(macOS)
        static let platformGroupedBackground = Color(nsColor: .windowBackgroundColor)
        static let platformCardBackground = Color(nsColor: .controlBackgroundColor)
    #else
        static let platformGroupedBackground = Color.black
        static let platformCardBackground = Color.gray.opacity(0.2)
    #endif
}

/// 4pt 网格间距。
public enum HESpacing {
    public static let xxs: CGFloat = 2
    public static let xs: CGFloat = 4
    public static let s: CGFloat = 8
    public static let m: CGFloat = 12
    public static let l: CGFloat = 16
    public static let xl: CGFloat = 24
    public static let xxl: CGFloat = 32
}

public enum HERadius {
    public static let badge: CGFloat = 6
    public static let control: CGFloat = 10
    public static let card: CGFloat = 14
}

/// 字体全部基于 Text Style，随动态字体缩放；数字使用等宽数字避免跳动。
public enum HEFont {
    public static let largeNumber = Font.system(.largeTitle, design: .rounded).weight(.semibold).monospacedDigit()
    public static let metric = Font.system(.title2, design: .rounded).weight(.semibold).monospacedDigit()
    public static let title = Font.headline
    public static let body = Font.body
    public static let caption = Font.caption
    public static let code = Font.system(.footnote, design: .monospaced)
}
