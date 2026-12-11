import Foundation

enum PrototypeRoute: Hashable {
    case automation(UUID)
    case newAutomation
    case run(UUID)
    case backfill
}

/// 解析启动参数，供截图与 UI 测试直达某个页面：
/// `-HEPrototypeScreen history -HEPrototypeScenario failing`
public struct PrototypeLaunchOptions: Sendable, Equatable {
    public var screen: PrototypeScreen
    public var scenario: PrototypeScenario
    /// 折叠屏宽度模拟：`-HEPrototypeFold folded|unfolded`，可选 `-HEPrototypeFoldToggleAfter 秒` 自动切换一次。
    public var fold: String?
    public var foldToggleAfter: Double?

    public init(
        screen: PrototypeScreen = .overview,
        scenario: PrototypeScenario = .normal,
        fold: String? = nil,
        foldToggleAfter: Double? = nil
    ) {
        self.screen = screen
        self.scenario = scenario
        self.fold = fold
        self.foldToggleAfter = foldToggleAfter
    }

    public init(arguments: [String]) {
        func value(after flag: String) -> String? {
            guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
            return arguments[index + 1]
        }
        self.init(
            screen: value(after: "-HEPrototypeScreen").flatMap(PrototypeScreen.init(rawValue:)) ?? .overview,
            scenario: value(after: "-HEPrototypeScenario").flatMap(PrototypeScenario.init(rawValue:)) ?? .normal,
            fold: value(after: "-HEPrototypeFold").flatMap { ["folded", "unfolded"].contains($0) ? $0 : nil },
            foldToggleAfter: value(after: "-HEPrototypeFoldToggleAfter").flatMap(Double.init).flatMap { $0 >= 0 ? $0 : nil }
        )
    }

    /// 启动参数里是否显式要求原型界面。
    public static func requested(in arguments: [String]) -> Bool {
        arguments.contains("-HEPrototypeScreen") || arguments.contains("-HEPrototypeScenario") || arguments.contains("-HEPrototypeFold")
    }
}
